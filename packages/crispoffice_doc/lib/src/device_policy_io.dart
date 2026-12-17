import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

const _key = 'DisableAiAndMcp';
const _domain = 'com.crispstrobe.crispoffice';

bool aiAndMcpRestricted() {
  try {
    if (Platform.isWindows) return _windows();
    if (Platform.isMacOS) return _macos();
    if (Platform.isLinux) {
      final file = File('/etc/crispoffice/policy.json');
      try {
        if (file.lengthSync() > 4096) return true;
        final policy = jsonDecode(file.readAsStringSync());
        return policy is! Map<String, dynamic> ||
            (policy.containsKey(_key) && policy[_key] != false);
      } on FileSystemException catch (error) {
        return error.osError?.errorCode != 2; // ENOENT means unmanaged.
      }
    }
    return false;
  } on Object {
    // An unreadable policy must never lift an administrator's restriction.
    return true;
  }
}

bool _windows() {
  final registry = DynamicLibrary.open('advapi32.dll');
  final read = registry
      .lookupFunction<
        Int32 Function(
          IntPtr,
          Pointer<Utf16>,
          Pointer<Utf16>,
          Uint32,
          Pointer<Uint32>,
          Pointer<Void>,
          Pointer<Uint32>,
        ),
        int Function(
          int,
          Pointer<Utf16>,
          Pointer<Utf16>,
          int,
          Pointer<Uint32>,
          Pointer<Void>,
          Pointer<Uint32>,
        )
      >('RegGetValueW');
  return using((arena) {
    final path = r'SOFTWARE\Policies\CrispStrobe\CrispOffice'.toNativeUtf16(
      allocator: arena,
    );
    final key = _key.toNativeUtf16(allocator: arena);
    final bytes = arena<Uint32>()..value = sizeOf<Uint32>();
    final value = arena<Uint32>();
    const hklm = -2147483646;
    const dword64 = 0x00010010;
    final result = read(hklm, path, key, dword64, nullptr, value.cast(), bytes);
    if (result == 2 || result == 3) return false;
    return result != 0 || bytes.value != sizeOf<Uint32>() || value.value != 0;
  });
}

bool _macos() {
  final cf = DynamicLibrary.open(
    '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation',
  );
  final string = cf
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, Uint32),
        Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, int)
      >('CFStringCreateWithCString');
  final forced = cf
      .lookupFunction<
        Uint8 Function(Pointer<Void>, Pointer<Void>),
        int Function(Pointer<Void>, Pointer<Void>)
      >('CFPreferencesAppValueIsForced');
  final read = cf
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>, Pointer<Void>)
      >('CFPreferencesCopyAppValue');
  final type = cf
      .lookupFunction<
        UintPtr Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('CFGetTypeID');
  final booleanType = cf.lookupFunction<UintPtr Function(), int Function()>(
    'CFBooleanGetTypeID',
  );
  final boolean = cf
      .lookupFunction<
        Uint8 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('CFBooleanGetValue');
  final release = cf
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('CFRelease');
  return using((arena) {
    const utf8Encoding = 0x08000100;
    final key = string(
      nullptr,
      _key.toNativeUtf8(allocator: arena),
      utf8Encoding,
    );
    final domain = string(
      nullptr,
      _domain.toNativeUtf8(allocator: arena),
      utf8Encoding,
    );
    try {
      if (key == nullptr || domain == nullptr) return true;
      if (forced(key, domain) == 0) return false;
      final value = read(key, domain);
      if (value == nullptr) return true;
      try {
        return type(value) != booleanType() || boolean(value) != 0;
      } finally {
        release(value);
      }
    } finally {
      if (key != nullptr) release(key);
      if (domain != nullptr) release(domain);
    }
  });
}
