import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:quds_mail_core/quds_mail_core.dart';

import 'errors.dart';

// Darwin's renameat replaces one directory entry in a single system call.
// The caller holds the profile owner lock and supplies fixed basenames.
final _libc = DynamicLibrary.process();
final _opendir = _libc
    .lookupFunction<
      Pointer<Void> Function(Pointer<Utf8>),
      Pointer<Void> Function(Pointer<Utf8>)
    >('opendir');
final _dirfd = _libc
    .lookupFunction<Int Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'dirfd',
    );
final _closedir = _libc
    .lookupFunction<Int Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'closedir',
    );
final _renameat = _libc
    .lookupFunction<
      Int Function(Int, Pointer<Utf8>, Int, Pointer<Utf8>),
      int Function(int, Pointer<Utf8>, int, Pointer<Utf8>)
    >('renameat');
final _fsync = _libc.lookupFunction<Int Function(Int), int Function(int)>(
  'fsync',
);

void syncNativeMailProfileDirectory(String path) => _withDirectory(path, _sync);

void replaceNativeMailDatabase(
  String directory, {
  required String candidate,
  required String current,
  required void Function() afterRename,
}) => _withDirectory(directory, (fd) {
  using((arena) {
    final oldPath = candidate.toNativeUtf8(allocator: arena);
    final newPath = current.toNativeUtf8(allocator: arena);
    if (_renameat(fd, oldPath, fd, newPath) != 0) _failed();
  });
  afterRename();
  _sync(fd);
});

void _withDirectory(String path, void Function(int) use) {
  final dir = using((arena) => _opendir(path.toNativeUtf8(allocator: arena)));
  if (dir == nullptr) _failed();
  try {
    final fd = _dirfd(dir);
    if (fd < 0) _failed();
    use(fd);
  } finally {
    _closedir(dir);
  }
}

void _sync(int fd) {
  if (_fsync(fd) != 0) _failed();
}

Never _failed() =>
    throw const MailStoreStorageException(MailProblemCode.storageFailure);
