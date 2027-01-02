import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

// ReplaceFile preserves the existing Windows file's ACL. On POSIX, carry
// forward the access bits, never executable privilege bits such as setuid.
void replaceStudioFile(File staged, File destination, int? mode) {
  if (mode != null && Platform.isWindows) {
    final replace = DynamicLibrary.open('kernel32.dll')
        .lookupFunction<
          Int32 Function(
            Pointer<Utf16>,
            Pointer<Utf16>,
            Pointer<Utf16>,
            Uint32,
            Pointer<Void>,
            Pointer<Void>,
          ),
          int Function(
            Pointer<Utf16>,
            Pointer<Utf16>,
            Pointer<Utf16>,
            int,
            Pointer<Void>,
            Pointer<Void>,
          )
        >('ReplaceFileW');
    using((arena) {
      final result = replace(
        destination.path.toNativeUtf16(allocator: arena),
        staged.path.toNativeUtf16(allocator: arena),
        nullptr,
        0,
        nullptr,
        nullptr,
      );
      if (result == 0) {
        throw FileSystemException('Cannot replace file', destination.path);
      }
    });
    return;
  }
  if (!Platform.isWindows) {
    final chmod = DynamicLibrary.process()
        .lookupFunction<
          Int32 Function(Pointer<Utf8>, Uint32),
          int Function(Pointer<Utf8>, int)
        >('chmod');
    using((arena) {
      if (chmod(
            staged.path.toNativeUtf8(allocator: arena),
            (mode ?? 0x180) & 0x1ff,
          ) !=
          0) {
        throw FileSystemException(
          'Cannot set file permissions',
          destination.path,
        );
      }
    });
  }
  staged.renameSync(destination.path);
}
