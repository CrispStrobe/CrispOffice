import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_files.dart';
import 'package:quds_office_studio/studio_pdf_archive.dart';

class _ArchivePicker extends FilePicker {
  _ArchivePicker(this.image, this.destination);

  final PlatformFile? image;
  final String destination;
  String? proposedName;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    expect(type, FileType.custom);
    expect(allowedExtensions, ['png', 'jpg', 'jpeg']);
    expect(withData, isTrue);
    expect(allowMultiple, isFalse);
    return image == null ? null : FilePickerResult([image!]);
  }

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    proposedName = fileName;
    expect(allowedExtensions, ['pdf']);
    return destination;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => FilePicker.platform = FilePickerIO());
  for (final (name, encoded, rgb) in [
    (
      'Rötlich.png',
      'iVBORw0KGgoAAAANSUhEUgAAABAAAAAMCAYAAABr5z2BAAAAGklEQVR4nGP8z8DQwEAB'
          'YKJE86gBowYMHgMAs80Blz3eb60AAAAASUVORK5CYII=',
      [255, 127, 127],
    ),
    (
      'Scan.jpg',
      '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8U'
          'HRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/wAALCAAMABABAREA'
          '/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAA'
          'F9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0'
          'NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl'
          '5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8'
          'vP09fb3+Pn6/9oACAEBAAA/AK9FFFf/2Q==',
      [120, 120, 120],
    ),
  ]) {
    testWidgets('archives a single $name through the file pickers', (
      tester,
    ) async {
      final directory = Directory.systemTemp.createTempSync('office-archive-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final bytes = base64Decode(encoded);
      final picker = _ArchivePicker(
        PlatformFile(name: name, size: bytes.length, bytes: bytes),
        '${directory.path}/archive',
      );
      final previous = FilePicker.platform;
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = previous);
      final stages = <Object>[];
      final saved = await tester.runAsync(
        () => studioExportImageArchive(
          isActive: () => true,
          onConvert: () => stages.add('convert'),
          onSaveStage: stages.add,
        ),
      );
      expect(saved, isTrue);
      expect(stages, [
        'convert',
        StudioSaveStage.picking,
        StudioSaveStage.writing,
      ]);
      final stem = name.split('.').first;
      expect(picker.proposedName, '$stem-PDF-A.pdf');
      final result = PdfFile.open(
        File('${directory.path}/archive.pdf').readAsBytesSync(),
      );
      expect(result.pdfAProfile, 'PDF/A-2B');
      expect(result.info.title, stem);
      expect(result.pageCount, 1);
      expect(result.pageAt(0).width, closeTo(7.68, .001));
      expect(result.pageAt(0).height, closeTo(5.76, .001));
      final page = result.displayList(0);
      expect(page.failed, isFalse);
      final image = page.ops.whereType<PdfDrawImage>().single;
      expect(image.pixelWidth, 16);
      expect(image.pixelHeight, 12);
      expect(image.hasAlpha, isFalse);
      expect(image.bytes.take(3), rgb);
    });
  }

  test('cancelling the image picker skips conversion and save', () async {
    final picker = _ArchivePicker(null, '');
    final previous = FilePicker.platform;
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = previous);
    expect(
      await studioExportImageArchive(
        isActive: () => true,
        onConvert: () => fail('Conversion started after cancellation'),
        onSaveStage: (_) => fail('Save started after cancellation'),
      ),
      isFalse,
    );
    expect(picker.proposedName, isNull);
  });
}
