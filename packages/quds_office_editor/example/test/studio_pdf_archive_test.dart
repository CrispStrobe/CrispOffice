import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_files.dart';
import 'package:quds_office_studio/studio_pdf_archive.dart';

class _ArchivePicker extends FilePicker {
  _ArchivePicker(this.images, this.destination);

  final List<PlatformFile>? images;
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
    expect(withData, isFalse);
    expect(withReadStream, isTrue);
    expect(allowMultiple, isTrue);
    return images == null ? null : FilePickerResult(images!);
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
  const examples = [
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
  ];
  for (final (name, encoded, rgb) in examples) {
    testWidgets('archives a single $name through the file pickers', (
      tester,
    ) async {
      final directory = Directory.systemTemp.createTempSync('office-archive-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final bytes = base64Decode(encoded);
      final picker = _ArchivePicker([
        PlatformFile(name: name, size: bytes.length, bytes: bytes),
      ], '${directory.path}/archive');
      final previous = FilePicker.platform;
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = previous);
      final stages = <Object>[];
      final saved = await tester.runAsync(
        () => studioExportImageArchive(
          isActive: () => true,
          confirmOrder: (_) => fail('A single image opened the order dialog'),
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

  for (final cancel in [false, true]) {
    final description = cancel
        ? 'cancels the page order before reading images'
        : 'archives a mixed selection in the confirmed page order';
    testWidgets(description, (tester) async {
      final directory = Directory.systemTemp.createTempSync('office-archive-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final (firstName, firstContent, firstRgb) = examples.last;
      final (secondName, secondContent, secondRgb) = examples.first;
      final firstBytes = base64Decode(firstContent);
      final secondBytes = base64Decode(secondContent);
      final secondFile = File('${directory.path}/$secondName')
        ..writeAsBytesSync(secondBytes);
      var startedReading = false;
      Stream<List<int>> firstStream() async* {
        startedReading = true;
        yield firstBytes;
      }

      final picker = _ArchivePicker([
        PlatformFile(
          name: firstName,
          size: firstBytes.length,
          readStream: firstStream(),
        ),
        PlatformFile(
          name: secondName,
          size: secondBytes.length,
          path: secondFile.path,
        ),
      ], '${directory.path}/archive');
      final previous = FilePicker.platform;
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = previous);
      final saved = await tester.runAsync(
        () => studioExportImageArchive(
          isActive: () => true,
          onConvert: () => expect(cancel, isFalse),
          onSaveStage: (_) {},
          confirmOrder: (images) async {
            expect(startedReading, isFalse);
            expect(images.map((image) => image.name), [firstName, secondName]);
            return cancel ? null : images.reversed.toList();
          },
        ),
      );
      expect(saved, !cancel);
      expect(startedReading, !cancel);
      if (cancel) {
        expect(picker.proposedName, isNull);
        return;
      }
      expect(picker.proposedName, 'Rötlich-PDF-A.pdf');
      final result = PdfFile.open(
        File('${directory.path}/archive.pdf').readAsBytesSync(),
      );
      expect(result.pdfAProfile, 'PDF/A-2B');
      expect(result.info.title, 'Rötlich');
      expect(result.pageCount, 2);
      for (final (index, rgb) in [secondRgb, firstRgb].indexed) {
        final page = result.displayList(index);
        expect(page.failed, isFalse);
        expect(page.ops.whereType<PdfDrawImage>().single.bytes.take(3), rgb);
      }
    });
  }

  testWidgets('page order dialog can reorder and cancel', (tester) async {
    final files = [
      PlatformFile(name: 'page-1.png', size: 0),
      PlatformFile(name: 'page-2.jpg', size: 0),
    ];
    List<PlatformFile>? order;
    var closeCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                order = await showStudioImageArchiveOrder(
                  context,
                  files,
                  (en, de, ar) => en,
                );
                closeCount++;
              },
              child: const Text('Open order'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open order'));
    await tester.pumpAndSettle();
    expect(find.text('Page order'), findsOneWidget);
    await tester.tap(find.byTooltip('Move up page-2.jpg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(order?.map((file) => file.name), ['page-2.jpg', 'page-1.png']);
    expect(files.map((file) => file.name), ['page-1.png', 'page-2.jpg']);
    expect(closeCount, 1);

    await tester.tap(find.text('Open order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(order, isNull);
    expect(closeCount, 2);

    await tester.tap(find.text('Open order'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(order?.map((file) => file.name), ['page-1.png', 'page-2.jpg']);
    expect(closeCount, 3);
  });

  testWidgets('an invalid later image prevents the archive save', (
    tester,
  ) async {
    final (name, content, _) = examples.first;
    final bytes = base64Decode(content);
    final picker = _ArchivePicker([
      PlatformFile(name: name, size: bytes.length, bytes: bytes),
      PlatformFile(name: 'empty.png', size: 0, bytes: Uint8List(0)),
    ], '');
    final previous = FilePicker.platform;
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = previous);
    await tester.runAsync(() async {
      await expectLater(
        studioExportImageArchive(
          isActive: () => true,
          onConvert: () {},
          onSaveStage: (_) => fail('Save started after an invalid image'),
        ),
        throwsFormatException,
      );
    });
    expect(picker.proposedName, isNull);
  });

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
