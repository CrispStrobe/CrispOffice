import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_files.dart';
import 'package:quds_office_studio/studio_pdf_archive.dart';
import 'package:quds_office_studio/studio_pdf_archive_dialog.dart';

class _ArchivePicker extends FilePicker {
  _ArchivePicker(this.images, this.destination);

  final List<PlatformFile>? images;
  String? destination;
  VoidCallback? onSave;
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
    onSave?.call();
    return destination;
  }
}

Future<void> _openArchive(
  WidgetTester tester, {
  required StudioPdfArchiveDialog dialog,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () =>
                showDialog<void>(context: context, builder: (_) => dialog),
            child: const Text('Open export'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open export'));
  await tester.pumpAndSettle();
}

Future<void> _exportUntil(WidgetTester tester, Finder result) async {
  await tester.runAsync(() async {
    await tester.tap(find.text('Export'));
    final deadline = DateTime.now().add(const Duration(seconds: 45));
    while (result.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
      await tester.pump();
    }
  });
  await tester.pumpAndSettle();
  expect(result, findsOneWidget);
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

  testWidgets('image review reorders duplicate names by identity', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(340, 500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final files = [
      PlatformFile(name: 'scan.png', size: 1),
      PlatformFile(name: 'scan.png', size: 2),
      PlatformFile(name: 'last.jpg', size: 3),
    ];
    List<PlatformFile>? reviewed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                reviewed = await showStudioImageArchiveOrder(
                  context,
                  files,
                  (en, de, ar) => en,
                );
              },
              child: const Text('Open image review'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open image review'));
    await tester.pumpAndSettle();
    Finder row(int index) => find.byKey(ValueKey('image-archive-page-$index'));
    Finder inRow(int index, String tooltip) =>
        find.descendant(of: row(index), matching: find.byTooltip(tooltip));
    void expectOrder(List<int> ids) {
      final positions = ids.map((id) => tester.getTopLeft(row(id)).dy).toList();
      expect(positions, [...positions]..sort());
    }

    expect(find.text('Pages · 3'), findsOneWidget);
    final start = tester.getCenter(inRow(0, 'Drag to reorder'));
    final drag = await tester.startGesture(start);
    await drag.moveBy(const Offset(0, 98));
    await tester.pump(const Duration(milliseconds: 350));
    await drag.up();
    await tester.pumpAndSettle();
    expectOrder([1, 0, 2]);

    await tester.tap(inRow(0, 'Remove scan.png'));
    await tester.pumpAndSettle();
    expect(row(0), findsNothing);
    expect(find.text('Pages · 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Restore removed page'));
    await tester.pumpAndSettle();
    expectOrder([1, 0, 2]);

    Future<void> action(String text) async {
      await tester.tap(find.byTooltip('Page order actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    await action('Reverse order');
    expectOrder([2, 0, 1]);
    await action('Reset page list');
    expectOrder([0, 1, 2]);
    await tester.tap(inRow(1, 'Remove scan.png'));
    await tester.pumpAndSettle();
    await tester.tap(inRow(2, 'Remove last.jpg'));
    await tester.pumpAndSettle();
    expect(find.text('Pages · 1'), findsOneWidget);
    final remaining = find.ancestor(
      of: inRow(0, 'Remove scan.png'),
      matching: find.byType(IconButton),
    );
    expect(tester.widget<IconButton>(remaining).onPressed, isNull);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(reviewed, hasLength(1));
    expect(reviewed!.single, same(files.first));
    expect(tester.takeException(), isNull);
  });

  test(
    'review cannot inject a new file or duplicate an existing file',
    () async {
      final files = [
        PlatformFile(name: 'first.png', size: 0),
        PlatformFile(name: 'second.png', size: 0),
      ];
      final previous = FilePicker.platform;
      FilePicker.platform = _ArchivePicker(files, null);
      addTearDown(() => FilePicker.platform = previous);
      final foreign = PlatformFile(name: 'first.png', size: 0);
      for (final returned in [
        [foreign],
        [files.first, files.first],
      ]) {
        await expectLater(
          studioExportImageArchive(
            isActive: () => true,
            onConvert: () => fail('Invalid review started conversion'),
            onSaveStage: (_) => fail('Invalid review opened the save picker'),
            confirmOrder: (_) async => returned,
          ),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'cancellation at conversion start leaves image streams unread',
    () async {
      var active = true;
      Stream<List<int>> unread() async* {
        fail('A cancelled conversion opened an image');
      }

      final previous = FilePicker.platform;
      FilePicker.platform = _ArchivePicker([
        PlatformFile(name: 'first.png', size: 0, readStream: unread()),
      ], null);
      addTearDown(() => FilePicker.platform = previous);
      expect(
        await studioExportImageArchive(
          isActive: () => active,
          onConvert: () => active = false,
          onSaveStage: (_) => fail('A cancelled conversion opened the picker'),
        ),
        isFalse,
      );
    },
  );

  testWidgets('omitted image paths stay protected and survivors export', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'image-review-export-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final content = base64Decode(examples.first.$2);
    final omitted = File('${directory.path}/omitted.pdf')
      ..writeAsBytesSync(content);
    Stream<List<int>> unread() async* {
      fail('An omitted image was read');
    }

    final picker = _ArchivePicker([
      PlatformFile(
        name: 'omitted.png',
        path: omitted.path,
        size: content.length,
        readStream: unread(),
      ),
      PlatformFile(name: 'included.png', size: content.length, bytes: content),
    ], omitted.path);
    final previous = FilePicker.platform;
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = previous);
    Future<bool> export() => studioExportImageArchive(
      isActive: () => true,
      onConvert: () {},
      onSaveStage: (_) {},
      confirmOrder: (images) async => [images.last],
    );
    await tester.runAsync(() async {
      await expectLater(export(), throwsA(isA<StudioExportSourceCollision>()));
      expect(omitted.readAsBytesSync(), content);
      final destination = File('${directory.path}/included.pdf');
      picker.destination = destination.path;
      expect(await export(), isTrue);
      final bytes = destination.readAsBytesSync();
      final file = PdfFile.open(bytes);
      expect(file.pageCount, 1);
      expect(file.info.title, 'included');
      expect(file.pdfAProfile, 'PDF/A-2B');
      final output = Platform.environment['CRISP_PDF_ARCHIVE_OUTPUT'];
      if (output != null) {
        File('$output/reviewed-images.pdf').writeAsBytesSync(bytes);
      }
    });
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
        throwsA(
          isA<StudioImageArchivePageError>().having(
            (error) => error.name,
            'name',
            'empty.png',
          ),
        ),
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

  const channel = MethodChannel('com.crispoffice/pdf_archive');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final snapshot = PdfDocument(title: 'Snapshot').save();
  final png = base64Decode(examples.first.$2);
  const outlinePayload = [
    {
      'title': 'Kapitel Zürich',
      'isOpen': false,
      'children': [
        {'title': 'القسم 東京', 'pageIndex': 1, 'targetX': 25.2, 'targetY': 95.1},
      ],
    },
  ];

  testWidgets('image export rejects input size before consuming the stream', (
    tester,
  ) async {
    Stream<List<int>> unread() async* {
      fail('Oversized image stream was opened');
    }

    final previous = FilePicker.platform;
    FilePicker.platform = _ArchivePicker([
      PlatformFile(
        name: 'large.png',
        size: PdfFile.maxSourceBytes + 1,
        readStream: unread(),
      ),
    ], null);
    addTearDown(() => FilePicker.platform = previous);
    await expectLater(
      studioExportImageArchive(
        isActive: () => true,
        onConvert: () {},
        onSaveStage: (_) => fail('The save picker opened'),
      ),
      throwsFormatException,
    );
  });

  test('cancelled image read stops consuming the stream', () async {
    var active = true;
    Stream<List<int>> chunks() async* {
      active = false;
      yield png;
      fail('Read continued after cancellation');
    }

    final previous = FilePicker.platform;
    FilePicker.platform = _ArchivePicker([
      PlatformFile(name: 'stop.png', size: png.length, readStream: chunks()),
    ], null);
    addTearDown(() => FilePicker.platform = previous);
    expect(
      await studioExportImageArchive(
        isActive: () => active,
        onConvert: () {},
        onSaveStage: (_) => fail('The save picker opened'),
      ),
      isFalse,
    );
  });

  testWidgets('preflights declared PNG dimensions before decoding', (
    tester,
  ) async {
    final oversized = Uint8List.fromList(png);
    ByteData.sublistView(oversized).setUint32(16, 30000);
    ByteData.sublistView(oversized).setUint32(20, 20000);
    final previous = FilePicker.platform;
    FilePicker.platform = _ArchivePicker([
      PlatformFile(name: 'large.png', size: oversized.length, bytes: oversized),
    ], null);
    addTearDown(() => FilePicker.platform = previous);
    await expectLater(
      studioExportImageArchive(
        isActive: () => true,
        onConvert: () {},
        onSaveStage: (_) => fail('The save picker opened'),
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('raster size limit'),
        ),
      ),
    );
  });

  for (final collision in [false, true]) {
    testWidgets(
      collision
          ? 'protects all selected image source paths'
          : 'skips writing after save picker cancellation',
      (tester) async {
        final directory = Directory.systemTemp.createTempSync(
          'image-archive-save-',
        );
        addTearDown(() => directory.deleteSync(recursive: true));
        final source = File('${directory.path}/second.pdf')
          ..writeAsBytesSync(png);
        final target = collision
            ? source
            : File('${directory.path}/output.pdf');
        var active = true;
        final picker = _ArchivePicker([
          PlatformFile(name: 'first.png', size: png.length, bytes: png),
          PlatformFile(
            name: 'second.pdf',
            path: source.path,
            size: png.length,
            bytes: Uint8List(0),
          ),
        ], target.path);
        if (!collision) picker.onSave = () => active = false;
        final previous = FilePicker.platform;
        FilePicker.platform = picker;
        addTearDown(() => FilePicker.platform = previous);
        final stages = <StudioSaveStage>[];
        await tester.runAsync(() async {
          final result = studioExportImageArchive(
            isActive: () => active,
            onConvert: () {},
            onSaveStage: stages.add,
          );
          if (collision) {
            await expectLater(
              result,
              throwsA(isA<StudioExportSourceCollision>()),
            );
          } else {
            expect(await result, isFalse);
            expect(stages, [StudioSaveStage.picking]);
            expect(target.existsSync(), isFalse);
          }
        });
        expect(picker.proposedName, 'first-PDF-A.pdf');
        expect(source.readAsBytesSync(), png);
      },
    );
  }

  test(
    'rejects invalid page counts and empty snapshots before rendering',
    () async {
      for (final pageCount in [0, PdfFile.maxPageCount + 1, 1]) {
        await expectLater(
          studioBuildPdfArchive(
            readBytes: () async {
              expect(pageCount, 1);
              return Uint8List(0);
            },
            pageCount: pageCount,
            title: 'Snapshot',
            shouldContinue: () => true,
            onPage: (_) => fail('Unexpected page'),
          ),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'cancellation during snapshot read takes precedence over validation',
    () async {
      var active = true;
      final result = await studioBuildPdfArchive(
        readBytes: () async {
          active = false;
          return Uint8List(0);
        },
        pageCount: 1,
        title: 'Snapshot',
        shouldContinue: () => active,
        onPage: (_) => fail('Unexpected page'),
      );
      expect(result, isNull);
    },
  );

  testWidgets('rejects invalid physical page sizes before image decoding', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {
        'png': Uint8List(0),
        'width': double.infinity,
        'height': 400,
        'pageCount': 1,
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.runAsync(
      () => expectLater(
        studioBuildPdfArchive(
          readBytes: () async => snapshot,
          pageCount: 1,
          title: 'Snapshot',
          shouldContinue: () => true,
          onPage: (_) => fail('Unexpected page'),
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('page dimensions'),
          ),
        ),
      ),
    );
  });

  testWidgets('renders the staged PDF in order and preserves page boxes', (
    tester,
  ) async {
    final requests = <int>[];
    final progress = <int>[];
    String? stagedPath;
    var outlineReads = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map<dynamic, dynamic>;
      final path = args['path'] as String;
      stagedPath ??= path;
      expect(path, stagedPath);
      expect(await File(path).readAsBytes(), snapshot);
      if (call.method == 'readOutline') {
        outlineReads++;
        return [
          ...outlinePayload,
          {
            'title': 'Malformed coordinates',
            'pageIndex': 0,
            'targetX': 'bad',
            'targetY': double.nan,
            'children': true,
          },
        ];
      }
      expect(call.method, 'renderPage');
      final index = args['pageIndex'] as int;
      expect(args['dpi'], 150);
      expect(args['includeText'], isTrue);
      expect(args['includeLinks'], isTrue);
      requests.add(index);
      return {
        'png': png,
        'width': index == 0 ? 595.28 : 260.0,
        'height': index == 0 ? 841.89 : 400.0,
        'pageCount': 2,
        'label': index == 0 ? 'iv' : 'ملحق 章',
        if (index == 1) 'links': 'invalid',
        if (index == 0)
          'links': [
            {
              'x': double.nan,
              'y': 35,
              'width': 80,
              'height': 16,
              'pageIndex': 1,
            },
            {
              'x': 20,
              'y': 35,
              'width': 80,
              'height': 16,
              'uri': 'https://example.test/scan',
            },
            {
              'x': 110,
              'y': 35,
              'width': 60,
              'height': 16,
              'pageIndex': 1,
              'targetX': 25.2,
              'targetY': 95.1,
            },
            {
              'x': 180,
              'y': 35,
              'width': 40,
              'height': 16,
              'uri': 'file:///tmp/other.pdf',
            },
          ],
        'textLines': [
          'malformed row',
          {'text': 'missing geometry'},
          {
            'text': index == 0 ? 'Zürich 東京 𐐷' : 'مرحبا 2026',
            'x': 30.0,
            'y': 200.0,
            'dx': index == 0 ? 150.0 : 0.0,
            'dy': index == 0 ? 0.0 : -150.0,
            'height': 14.0,
            if (index == 0)
              'words': [
                {'start': 0.0, 'end': 0.3},
                {'start': 0.5, 'end': 0.7},
                {'start': 0.81, 'end': 1.0},
              ]
            else
              'words': [
                {'start': 'malformed', 'end': 0.5},
              ],
          },
        ],
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final bytes = await tester.runAsync(
      () => studioBuildPdfArchive(
        readBytes: () async => snapshot,
        pageCount: 2,
        title: 'Snapshot',
        properties: const PdfDocInfo(
          title: 'Archive & 東京',
          author: 'Müller',
          subject: 'Line one\r\nLine two',
          keywords: 'PDF; アーカイブ',
          creator: 'Sample generator',
          language: 'ja-JP',
          producer: 'Source producer',
          xmp: '<foreign-private-property/>',
        ),
        shouldContinue: () => true,
        onPage: progress.add,
      ),
    );
    expect(requests, [0, 1]);
    expect(progress, [1, 2]);
    expect(outlineReads, 1);
    expect(File(stagedPath!).parent.existsSync(), isFalse);
    final archive = PdfFile.open(bytes!);
    expect(archive.pdfAProfile, 'PDF/A-2B');
    expect(archive.info.title, 'Archive & 東京');
    expect(archive.info.author, 'Müller');
    expect(archive.info.subject, 'Line one\nLine two');
    expect(archive.info.keywords, 'PDF; アーカイブ');
    expect(archive.info.creator, 'Sample generator');
    expect(archive.info.language, 'ja-JP');
    expect(archive.info.producer, 'CrispOffice Engine');
    expect(archive.info.xmp, contains('Archive &amp; 東京'));
    expect(archive.info.xmp, isNot(contains('foreign-private-property')));
    expect(archive.pageCount, 2);
    expect(
      (archive.pageAt(0).width, archive.pageAt(0).height),
      (595.28, 841.89),
    );
    expect((archive.pageAt(1).width, archive.pageAt(1).height), (260.0, 400.0));
    expect(
      [archive.pageAt(0).label, archive.pageAt(1).label],
      ['iv', 'ملحق 章'],
    );
    expect(archive.displayList(0).plainText, 'Zürich 東京 𐐷');
    final japanese = archive
        .displayList(0)
        .runs
        .singleWhere((run) => run.text == '東京');
    expect(japanese.x, closeTo(105.0, .001));
    final second = archive.displayList(1);
    expect(second.plainText, 'مرحبا 2026');
    expect(second.runs.single.width, closeTo(14.0, .001));
    expect(second.runs.single.height, closeTo(150.0, .001));
    final links = archive.annotsOn(0);
    expect(links, hasLength(2));
    expect(links.first.uri, 'https://example.test/scan');
    expect(links.last.goToPage, 1);
    expect(links.last.goToY, closeTo(304.9, .001));
    final bookmarks = archive.outline!.children;
    expect(bookmarks.last.title, 'Malformed coordinates');
    expect(bookmarks.last.pageIndex, 0);
    final chapter = bookmarks.first;
    expect(chapter.title, 'Kapitel Zürich');
    expect(chapter.pageIndex, isNull);
    final bookmark = chapter.children.single;
    expect(bookmark.title, 'القسم 東京');
    expect(bookmark.pageIndex, 1);
    expect(bookmark.destY, closeTo(304.9, .001));
  });

  testWidgets('keeps bookmarks when selectable text is disabled', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'readOutline') return outlinePayload;
      expect(call.method, 'renderPage');
      expect((call.arguments as Map)['includeText'], isFalse);
      return {
        'png': png,
        'width': 300.0,
        'height': 400.0,
        'pageCount': 2,
        'label': '',
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final bytes = await tester.runAsync(
      () => studioBuildPdfArchive(
        readBytes: () async => snapshot,
        pageCount: 2,
        title: 'Snapshot',
        keepText: false,
        shouldContinue: () => true,
        onPage: (_) {},
      ),
    );
    final archive = PdfFile.open(bytes!);
    expect(archive.outline!.children.single.children.single.pageIndex, 1);
    expect(archive.displayList(0).plainText, isEmpty);
    expect(archive.pageAt(0).label, isEmpty);
    final catalog = archive.store.asDict(PdfCosRef(archive.catalogObjectId))!;
    expect(archive.store.asDict(catalog['PageLabels']), isNotNull);
  });

  for (final stopped in [true, false]) {
    testWidgets(
      stopped
          ? 'stops between pages and deletes the snapshot'
          : 'rejects a mismatched snapshot page count',
      (tester) async {
        var running = true;
        String? stagedPath;
        messenger.setMockMethodCallHandler(channel, (call) async {
          final args = call.arguments as Map<dynamic, dynamic>;
          expect(args['pageIndex'], 0);
          stagedPath = args['path'] as String;
          return {
            'png': png,
            'width': 300.0,
            'height': 400.0,
            'pageCount': stopped ? 2 : 3,
          };
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        await tester.runAsync(() async {
          final conversion = studioBuildPdfArchive(
            readBytes: () async => snapshot,
            pageCount: 2,
            title: 'Snapshot',
            shouldContinue: () => running,
            onPage: (_) => running = false,
          );
          if (stopped) {
            expect(await conversion, isNull);
          } else {
            await expectLater(conversion, throwsFormatException);
          }
        });
        expect(File(stagedPath!).parent.existsSync(), isFalse);
      },
    );
  }

  test('invalid archive selections fail before snapshot capture', () async {
    for (final pages in [
      <int>[],
      [0, 0],
      [-1],
      [2],
    ]) {
      await expectLater(
        studioBuildPdfArchive(
          readBytes: () async => fail('Invalid selection read the source'),
          pageCount: 2,
          pageIndices: pages,
          title: 'Snapshot',
          shouldContinue: () => true,
          onPage: (_) => fail('Invalid selection rendered a page'),
        ),
        throwsFormatException,
      );
    }
  });

  testWidgets('selected pages remap text, links and surviving bookmarks', (
    tester,
  ) async {
    final requests = <int>[];
    final progress = <int>[];
    final selection = [2, 0];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'readOutline') {
        return [
          {'title': 'Excluded leaf', 'pageIndex': 1},
          {
            'title': 'Surviving section',
            'pageIndex': 1,
            'isOpen': false,
            'children': [
              {'title': 'First original', 'pageIndex': 0},
            ],
          },
          {'title': 'Third original', 'pageIndex': 2},
        ];
      }
      final page = (call.arguments as Map)['pageIndex'] as int;
      requests.add(page);
      return {
        'png': png,
        'width': 300.0,
        'height': 400.0,
        'pageCount': 3,
        'label': ['one', 'two', 'three'][page],
        'links': [
          {
            'x': 10,
            'y': 10,
            'width': 20,
            'height': 20,
            'pageIndex': 0,
            'targetX': 25.2,
            'targetY': 95.1,
          },
          {'x': 50, 'y': 10, 'width': 20, 'height': 20, 'pageIndex': 1},
          {
            'x': 90,
            'y': 10,
            'width': 20,
            'height': 20,
            'uri': 'https://example.test/scan',
          },
        ],
        'textLines': [
          {
            'text': 'Original $page',
            'x': 30.0,
            'y': 200.0,
            'dx': 120.0,
            'dy': 0.0,
            'height': 14.0,
          },
        ],
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final bytes = await tester.runAsync(
      () => studioBuildPdfArchive(
        readBytes: () async {
          selection.clear();
          return snapshot;
        },
        pageCount: 3,
        pageIndices: selection,
        title: 'Subset',
        shouldContinue: () => true,
        onPage: progress.add,
      ),
    );
    final archive = PdfFile.open(bytes!);
    expect(archive.pageCount, 2);
    expect(archive.pdfAProfile, 'PDF/A-2B');
    expect(requests, [2, 0]);
    expect(progress, [1, 2]);
    expect(archive.pageAt(0).label, 'three');
    expect(archive.pageAt(1).label, 'one');
    expect(archive.displayList(0).plainText, 'Original 2');
    expect(archive.displayList(1).plainText, 'Original 0');
    final links = archive.annotsOn(0);
    expect(links, hasLength(2));
    expect(links.first.goToPage, 1);
    expect(links.first.goToY, closeTo(304.9, .001));
    expect(links.last.uri, 'https://example.test/scan');
    final bookmarks = archive.outline!.children;
    expect(bookmarks.map((item) => item.title), [
      'Surviving section',
      'Third original',
    ]);
    expect(bookmarks.first.pageIndex, isNull);
    expect(bookmarks.first.children.single.pageIndex, 1);
    expect(bookmarks.last.pageIndex, 0);
    final output = Platform.environment['CRISP_PDF_ARCHIVE_OUTPUT'];
    if (output != null) File('$output/subset.pdf').writeAsBytesSync(bytes);
  });

  testWidgets('current page and custom ranges invalidate a prepared export', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('pdf-archive-scope-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final destination = File('${directory.path}/archive.pdf');
    final previous = FilePicker.platform;
    final picker = _ArchivePicker(null, null);
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = previous);
    final requests = <int>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'readOutline') return const <Object?>[];
      final page = (call.arguments as Map)['pageIndex'] as int;
      requests.add(page);
      return {'png': png, 'width': 300.0, 'height': 400.0, 'pageCount': 4};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _openArchive(
      tester,
      dialog: StudioPdfArchiveDialog(
        name: 'Source.pdf',
        pageCount: 4,
        initialPage: 2,
        readBytes: () async => snapshot,
        t: (en, de, ar) => en,
      ),
    );
    Future<void> choose(String selected, String next) async {
      await tester.tap(find.text(selected));
      await tester.pumpAndSettle();
      await tester.tap(find.text(next).last);
      await tester.pumpAndSettle();
    }

    await choose('All pages', 'Current page (3)');
    await _exportUntil(
      tester,
      find.text('Archive ready. Choose a destination to save it.'),
    );
    expect(requests, [2]);
    await choose('Current page (3)', 'Page ranges');
    final field = find.byType(TextField);
    await tester.enterText(field, '5');
    await tester.pumpAndSettle();
    expect(find.text('Enter pages from 1 to 4.'), findsOneWidget);
    final export = find.widgetWithText(FilledButton, 'Export');
    expect(tester.widget<FilledButton>(export).onPressed, isNull);
    await tester.enterText(field, '٤،١–٢،٢');
    await tester.pumpAndSettle();
    expect(find.text('3 selected'), findsOneWidget);
    expect(tester.widget<FilledButton>(export).onPressed, isNotNull);
    picker.destination = destination.path;
    await tester.runAsync(() async {
      await tester.tap(export);
      final deadline = DateTime.now().add(const Duration(seconds: 45));
      while (find.byType(StudioPdfArchiveDialog).evaluate().isNotEmpty &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
        await tester.pump(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();
    expect(requests, [2, 0, 1, 3]);
    expect(PdfFile.open(destination.readAsBytesSync()).pageCount, 3);
    expect(find.byType(StudioPdfArchiveDialog), findsNothing);
  });

  testWidgets('retiring the source during destination selection skips writing', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('pdf-archive-stale-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final target = File('${directory.path}/archive.pdf');
    var current = true;
    final previous = FilePicker.platform;
    var renderCalls = 0;
    FilePicker.platform = _ArchivePicker(null, target.path)
      ..onSave = () => current = false;
    addTearDown(() => FilePicker.platform = previous);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'readOutline') return const <Object?>[];
      renderCalls++;
      return {'png': png, 'width': 300.0, 'height': 400.0, 'pageCount': 1};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _openArchive(
      tester,
      dialog: StudioPdfArchiveDialog(
        name: 'Source.pdf',
        pageCount: 1,
        readBytes: () async => snapshot,
        t: (en, de, ar) => en,
        isSourceCurrent: () => current,
      ),
    );
    final stale = find.text(
      'The source PDF changed. Reopen PDF/A export to use the current document.',
    );
    await _exportUntil(tester, stale);
    expect(target.existsSync(), isFalse);
    await _exportUntil(tester, stale);
    expect(renderCalls, 1);
    expect(target.existsSync(), isFalse);
  });

  testWidgets('Stop shows cancellation even when snapshot loading fails', (
    tester,
  ) async {
    final snapshot = Completer<Uint8List>();
    await _openArchive(
      tester,
      dialog: StudioPdfArchiveDialog(
        name: 'Source.pdf',
        pageCount: 1,
        readBytes: () => snapshot.future,
        t: (en, de, ar) => en,
      ),
    );
    await tester.tap(find.text('Export'));
    await tester.pump();
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(find.text('Stopping…'), findsOneWidget);
    snapshot.completeError(const FormatException('PDF closed'));
    await tester.pumpAndSettle();
    expect(find.text('Export stopped.'), findsOneWidget);
    expect(find.byType(StudioPdfArchiveDialog), findsOneWidget);
  });

  testWidgets(
    'PDF archive dialog protects the source and reuses rendered pages when retrying',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'pdf-archive-dialog-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final source = File('${directory.path}/source.pdf')
        ..writeAsBytesSync(snapshot);
      final previous = FilePicker.platform;
      final picker = _ArchivePicker(null, source.path);
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = previous);
      var renders = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        renders++;
        expect(call.method, 'renderPage');
        expect(
          (call.arguments as Map<dynamic, dynamic>)['includeText'],
          isFalse,
        );
        expect(
          (call.arguments as Map<dynamic, dynamic>)['includeLinks'],
          isFalse,
        );
        return {
          'png': png,
          'width': 300.0,
          'height': 400.0,
          'pageCount': 1,
          'label': 42,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => StudioPdfArchiveDialog(
                    name: 'Source.pdf',
                    pageCount: 1,
                    readBytes: source.readAsBytes,
                    sourcePath: source.path,
                    t: (en, de, ar) => en,
                  ),
                ),
                child: const Text('Open export'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open export'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep selectable text'));
      await tester.tap(find.text('Keep links and bookmarks'));
      await tester.pump();
      await tester.runAsync(() async {
        await tester.tap(find.text('Export'));
        final deadline = DateTime.now().add(const Duration(seconds: 45));
        while (find
                .text(
                  'Choose a different destination to keep the original PDF.',
                )
                .evaluate()
                .isEmpty &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      expect(
        find.text('Choose a different destination to keep the original PDF.'),
        findsOneWidget,
      );
      expect(picker.proposedName, 'Source-PDF-A.pdf');
      expect(source.readAsBytesSync(), snapshot);
      expect(renders, 1);

      final destination = File('${directory.path}/output.pdf');
      picker.destination = destination.path;
      await tester.runAsync(() async {
        await tester.tap(find.text('Export'));
        final deadline = DateTime.now().add(const Duration(seconds: 45));
        while (find.byType(StudioPdfArchiveDialog).evaluate().isNotEmpty &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump(const Duration(milliseconds: 20));
        }
      });
      expect(find.byType(StudioPdfArchiveDialog), findsNothing);
      expect(renders, 1);
      expect(PdfFile.open(destination.readAsBytesSync()).pageAt(0).label, '');
    },
  );

  testWidgets('PDF archive dialog can omit source document properties', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'pdf-archive-privacy-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final destination = File('${directory.path}/archive.pdf');
    final previous = FilePicker.platform;
    FilePicker.platform = _ArchivePicker(null, destination.path);
    addTearDown(() => FilePicker.platform = previous);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'readOutline') return const <Object?>[];
      return {'png': png, 'width': 300.0, 'height': 400.0, 'pageCount': 1};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => StudioPdfArchiveDialog(
                  name: 'Public.pdf',
                  pageCount: 1,
                  readBytes: () async => snapshot,
                  properties: const PdfDocInfo(
                    title: 'Private title',
                    author: 'Private author',
                    language: 'ja-JP',
                  ),
                  t: (en, de, ar) => en,
                ),
              ),
              child: const Text('Open export'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open export'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep document properties'));
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('Export'));
      final deadline = DateTime.now().add(const Duration(seconds: 45));
      while (DateTime.now().isBefore(deadline)) {
        if (destination.existsSync() &&
            destination.lengthSync() > 0 &&
            find.byType(StudioPdfArchiveDialog).evaluate().isEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump(const Duration(milliseconds: 25));
      }
    });
    await tester.pumpAndSettle();
    expect(find.byType(StudioPdfArchiveDialog), findsNothing);
    expect(destination.existsSync(), isTrue);
    final pdf = PdfFile.open(destination.readAsBytesSync());
    expect(pdf.info.title, 'Public');
    expect(pdf.info.author, isEmpty);
    expect(pdf.info.language, isEmpty);
    expect(pdf.info.xmp, isNot(contains('Private')));
  });
}
