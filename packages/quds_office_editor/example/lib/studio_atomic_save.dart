import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as paths;

import 'studio_replace_stub.dart'
    if (dart.library.ffi) 'studio_replace_native.dart';

/// Publish only a complete, flushed file. Keep the staging area on the same
/// filesystem and follow an existing symlink without replacing the link itself.
Future<void> saveStudioBytes(String path, Uint8List bytes) =>
    Isolate.run(() => saveStudioBytesSync(path, bytes));

void saveStudioBytesSync(
  String path,
  Uint8List bytes, {
  void Function(RandomAccessFile output, Uint8List data)? write,
  void Function(File staged, File destination, int? mode)? replace,
}) {
  final link = File(path).absolute;
  final destination = FileSystemEntity.isLinkSync(link.path)
      ? File(link.resolveSymbolicLinksSync())
      : link;
  final stat = destination.statSync();
  if (stat.type != FileSystemEntityType.file &&
      stat.type != FileSystemEntityType.notFound) {
    throw FileSystemException('Expected a regular file', path);
  }
  final existing = stat.type == FileSystemEntityType.file;
  if (existing && !Platform.isWindows && (stat.mode & 0x92) == 0) {
    throw FileSystemException('Read-only destination', path);
  }
  final staging = destination.parent.createTempSync('.crispoffice-');
  try {
    final staged = File(paths.join(staging.path, 'document'));
    final output = staged.openSync(mode: FileMode.writeOnly);
    try {
      if (write == null) {
        output.writeFromSync(bytes);
      } else {
        write(output, bytes);
      }
      output.flushSync();
      if (output.lengthSync() != bytes.length) {
        throw FileSystemException('Incomplete write', path);
      }
    } finally {
      output.closeSync();
    }
    (replace ?? replaceStudioFile)(
      staged,
      destination,
      existing ? stat.mode : null,
    );
  } finally {
    try {
      staging.deleteSync(recursive: true);
    } on FileSystemException {
      // A cleanup error must not turn a committed save into a reported failure.
    }
  }
}
