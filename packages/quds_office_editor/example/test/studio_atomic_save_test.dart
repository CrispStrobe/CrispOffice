import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_studio/studio_atomic_save.dart';

void main() {
  late Directory root;
  late File target;
  final data = Uint8List.fromList([1, 2, 3, 4]);
  setUp(() {
    root = Directory.systemTemp.createTempSync('studio-atomic-');
    target = File('${root.path}/original.docx')..writeAsStringSync('original');
  });
  tearDown(() => root.deleteSync(recursive: true));

  for (final failure in ['disk full', 'short write', 'rename']) {
    test('preserves the original after $failure', () {
      expect(
        () => saveStudioBytesSync(
          target.path,
          data,
          write: failure == 'rename'
              ? null
              : (file, bytes) {
                  file.writeByteSync(bytes.first);
                  if (failure == 'disk full') {
                    throw const FileSystemException('disk full');
                  }
                },
          replace: failure == 'rename'
              ? (_, _, _) => throw const FileSystemException('interrupted')
              : null,
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(target.readAsStringSync(), 'original');
      expect(root.listSync(), hasLength(1));
    });
  }
  test('publishes the new data and preserves the symlink and mode', () async {
    final path = Platform.isWindows
        ? target.path
        : (Link('${root.path}/link.docx')..createSync(target.path)).path;
    final mode = target.statSync().mode;
    await saveStudioBytes(path, data);
    expect(target.readAsBytesSync(), data);
    if (!Platform.isWindows) {
      expect(FileSystemEntity.isLinkSync(path), isTrue);
      expect(target.statSync().mode, mode);
    }
  });
  test('refuses a read-only destination without replacing its contents', () {
    expect(Process.runSync('chmod', ['400', target.path]).exitCode, 0);
    expect(
      () => saveStudioBytesSync(target.path, data),
      throwsA(isA<FileSystemException>()),
    );
    expect(target.readAsStringSync(), 'original');
  }, skip: Platform.isWindows);

  test('creates a new file without leaving a staging directory', () {
    target.deleteSync();
    saveStudioBytesSync(target.path, data);
    expect(target.readAsBytesSync(), data);
    expect(root.listSync(), hasLength(1));
  });
}
