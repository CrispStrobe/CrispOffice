import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:meta/meta.dart';

typedef _OpenNative = Int32 Function(Pointer<Utf8>, Int32);
typedef _OpenDart = int Function(Pointer<Utf8>, int);
typedef _IntPairNative = Int32 Function(Int32, Int32);
typedef _IntPairDart = int Function(int, int);
typedef _ChmodNative = Int32 Function(Int32, Uint32);
typedef _ChmodDart = int Function(int, int);
typedef _FdNative = Int32 Function(Int32);
typedef _FdDart = int Function(int);

/// POSIX file operations for the native vault. Acquire once per transaction.
final class PosixVaultLock {
  PosixVaultLock._(this._fd);
  final int _fd;

  @visibleForTesting
  int get descriptor => _fd;

  static final _libc = DynamicLibrary.process();
  // open is called without O_CREAT, so its optional mode argument is absent.
  static final _open = _libc.lookupFunction<_OpenNative, _OpenDart>('open');
  static final _flock = _libc.lookupFunction<_IntPairNative, _IntPairDart>(
    'flock',
  );
  static final _fchmod = _libc.lookupFunction<_ChmodNative, _ChmodDart>(
    'fchmod',
  );
  static final _close = _libc.lookupFunction<_FdNative, _FdDart>('close');
  static final _fsync = _libc.lookupFunction<_FdNative, _FdDart>('fsync');
  static bool get _darwin => Platform.isMacOS || Platform.isIOS;
  static int get _noFollow => _darwin ? 0x100 : 0x20000;
  static int get _closeOnExec => _darwin ? 0x1000000 : 0x80000;

  static PosixVaultLock acquire(String path) {
    final nativePath = path.toNativeUtf8();
    int fd;
    try {
      fd = _open(nativePath, 2 /* O_RDWR */ | _noFollow | _closeOnExec);
    } finally {
      malloc.free(nativePath);
    }
    if (fd < 0) {
      throw FileSystemException('Could not safely open vault lock', path);
    }
    if (_fchmod(fd, 0x180 /* 0600 */) != 0 ||
        _flock(fd, 2 /* LOCK_EX */ | 4 /* LOCK_NB */) != 0) {
      _close(fd);
      throw StateError(
        'Credential vault is in use or could not be locked; retry',
      );
    }
    return PosixVaultLock._(fd);
  }

  static void syncDirectory(String path) {
    final nativePath = path.toNativeUtf8();
    int fd;
    try {
      fd = _open(nativePath, _noFollow | _closeOnExec /* O_RDONLY */);
    } finally {
      malloc.free(nativePath);
    }
    if (fd < 0) {
      throw FileSystemException(
        'Vault replaced, but its directory could not be synced',
        path,
      );
    }
    try {
      if (_fsync(fd) != 0) {
        throw FileSystemException(
          'Vault replaced, but its directory could not be synced',
          path,
        );
      }
    } finally {
      _close(fd);
    }
  }

  void close() {
    // A concurrent process launch can inherit the open file description
    // until exec. Closing only our descriptor would leave the lock held
    // during that interval and could block the very next transaction.
    _flock(_fd, 8 /* LOCK_UN */);
    _close(_fd);
  }
}
