import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/main.dart';
import 'package:quds_office_studio/studio_pdf_redaction_dialog.dart';
import 'package:quds_office_studio/studio_pdf_redaction_marks.dart';
import 'package:quds_office_studio/studio_pdf_surface.dart';

const _renderChannel = MethodChannel('com.crispoffice/pdf_archive');

Uint8List _sourcePdf() {
  const page =
      '/Type/Page /Parent 2 0 R /MediaBox[0 0 300 400] '
      '/CropBox[15 20 285 380] /Resources<</Font<</F1 6 0 R>>>>';
  const content =
      '.8 .9 1 rg 0 0 300 400 re f\n'
      '0 g BT /F1 16 Tf 30 330 Td (SENSITIVE SAMPLE) Tj ET\n'
      '0 g BT /F1 16 Tf 35 210 Td (Public reference) Tj ET\n';
  const filePayload = 'Sensitive embedded payload';
  final objects = [
    '<</Type/Catalog /Pages 2 0 R /Names<</EmbeddedFiles<</Names[(private.txt) 9 0 R]>>>> '
        '/PageLabels<</Nums[0<</P(Confidential source label)>>]>>>>',
    '<</Type/Pages /Kids [3 0 R 4 0 R] /Count 2>>',
    '<<$page /Contents 5 0 R /Annots [7 0 R]>>',
    '<<$page /Contents 5 0 R /Rotate 90>>',
    '<</Length ${content.length}>>\nstream\n${content}endstream',
    '<</Type/Font /Subtype/Type1 /BaseFont/Helvetica>>',
    '<</Type/Annot /Subtype/Redact /Rect[26 270 120 292] '
        '/QuadPoints[26 292 46 292 26 270 46 270 90 292 120 292 90 270 120 270] '
        '/Contents(Private note) /F 2>>',
    '<</Title(Confidential source title) /Author(Private author) /Subject(Private subject)>>',
    '<</Type/Filespec /F(private.txt) /EF<</F 10 0 R>>>>',
    '<</Type/EmbeddedFile /Length ${filePayload.length}>>\nstream\n$filePayload\nendstream',
  ];
  final writer = StringBuffer('%PDF-1.7\n');
  final offsets = <int>[0];
  for (final (index, object) in objects.indexed) {
    offsets.add(writer.length);
    writer.write('${index + 1} 0 obj\n$object\nendobj\n');
  }
  final xref = writer.length;
  writer.write('xref\n0 ${offsets.length}\n0000000000 65535 f \n');
  for (final offset in offsets.skip(1)) {
    writer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  writer.write(
    'trailer\n<</Size ${offsets.length} /Root 1 0 R /Info 8 0 R>>\nstartxref\n$xref\n%%EOF\n',
  );
  return Uint8List.fromList(ascii.encode(writer.toString()));
}

class _Picker extends FilePicker {
  _Picker(this.source);

  final File source;
  String? destination;
  final names = <String?>[];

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
  }) async => FilePickerResult([
    PlatformFile(
      name: 'source.pdf',
      size: source.lengthSync(),
      path: source.path,
    ),
  ]);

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
    names.add(fileName);
    return destination;
  }
}

Future<Map<String, Object?>> _renderFallback(Map<Object?, Object?> args) async {
  final index = args['pageIndex'] as int;
  final rotation = index == 0 ? 0 : 90;
  final width = index == 0 ? 270.0 : 360.0;
  final height = index == 0 ? 360.0 : 270.0;
  final regions = (args['regions'] as List<Object?>)
      .cast<Map<Object?, Object?>>();
  final scale = (args['dpi'] as num) / 72;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawColor(const Color(0xFFCCE6FF), BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    (width * scale).round(),
    (height * scale).round(),
  );
  picture.dispose();
  try {
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return {
      'png': png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      'width': width,
      'height': height,
      'pageCount': 2,
      'maskCount': regions.length + (index == 0 ? 1 : 0),
      'geometry': {
        'cropX': 15.0,
        'cropY': 20.0,
        'cropWidth': 270.0,
        'cropHeight': 360.0,
        'rotation': rotation,
      },
    };
  } finally {
    image.dispose();
  }
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Future<void> _until(WidgetTester tester, bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 25));
  do {
    await Future<void>.delayed(const Duration(milliseconds: 12));
    await tester.pump(const Duration(milliseconds: 24));
    if (condition()) return;
  } while (DateTime.now().isBefore(deadline));
  fail('Timed out waiting for redacted-copy workflow');
}

Future<void> _command(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => FilePicker.platform = FilePickerIO());

  test(
    'redaction suggestions clip to crop space and deduplicate matching runs',
    () {
      final pages = [PdfFile.open(_sourcePdf()).pageAt(0)];
      final output = studioPdfRedactionMarks(pages, [
        (page: 0, rect: const Rect.fromLTWH(-2, 1, 8, 10)),
        (page: 0, rect: const Rect.fromLTWH(-2, 1, 8, 10)),
        (page: 0, rect: const Rect.fromLTWH(300, 20, 2, 2)),
        (page: 2, rect: const Rect.fromLTWH(1, 1, 2, 2)),
        (page: 0, rect: const Rect.fromLTWH(double.nan, 1, 2, 2)),
      ], padding: 1);
      expect(output, hasLength(1));
      expect(
        (
          output.single.rect.x,
          output.single.rect.y,
          output.single.rect.width,
          output.single.rect.height,
        ),
        (0, 0, 7, 12),
      );
    },
  );

  testWidgets(
    'selection review, search marks, source protection and clean copy',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'studio-redaction-test-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final original = _sourcePdf();
      final source = File('${directory.path}/source.pdf')
        ..writeAsBytesSync(original);
      final target = File('${directory.path}/redacted.pdf');
      final picker = _Picker(source);
      final oldPicker = FilePicker.platform;
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = oldPicker);
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.menu,
        (_) async => null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.menu, null),
      );
      final calls = <Map<Object?, Object?>>[];
      final helper = Platform.environment['CRISP_PDF_REDACTION_NATIVE_HELPER'];
      messenger.setMockMethodCallHandler(_renderChannel, (call) async {
        expect(call.method, 'renderRedactedPage');
        final args = call.arguments as Map<Object?, Object?>;
        calls.add(args);
        if (helper == null) return _renderFallback(args);
        final output = await Process.run(helper, [jsonEncode(args)]);
        expect(output.exitCode, 0, reason: '${output.stderr}');
        final decoded =
            jsonDecode(output.stdout as String) as Map<String, Object?>;
        decoded['png'] = base64Decode(decoded['png']! as String);
        return decoded;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(_renderChannel, null),
      );

      await tester.binding.setSurfaceSize(const Size(1440, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const QudsOfficeStudioApp());
      await _pump(tester);
      final surface = find.byType(StudioPdfSurface);
      await tester.runAsync(() async {
        await _command(tester, LogicalKeyboardKey.keyO);
        await _until(tester, () {
          final widget =
              surface.evaluate().firstOrNull?.widget as StudioPdfSurface?;
          return widget?.controller.pageCount == 2;
        });
      });
      await _pump(tester);
      final controller = tester.widget<StudioPdfSurface>(surface).controller;
      final file = controller.file!;
      expect(file.info.title, 'Confidential source title');
      expect(
        controller.replaceDocumentInfo(
          file.info.copyWith(title: 'Pending private title'),
        ),
        isTrue,
      );
      controller.goToPage(0);
      controller.selectPage(0);
      await _pump(tester);

      final dialog = find.byType(StudioPdfRedactionDialog);
      await tester.tapAt(
        tester.getCenter(find.byType(PdfCanvasView)),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await _pump(tester);
      final selectionCommand = find.text('Redact selected text…');
      expect(selectionCommand, findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(selectionCommand);
        await _until(tester, () => dialog.evaluate().isNotEmpty);
      });
      expect(
        tester.widget<StudioPdfRedactionDialog>(dialog).initialMarks,
        isNotEmpty,
      );
      await tester.tap(find.text('Cancel').hitTestable().first);
      await _pump(tester);
      expect(dialog, findsNothing);
      expect(file.redactions, isEmpty);

      await _command(tester, LogicalKeyboardKey.keyF);
      await _pump(tester);
      final search = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.hintText == 'Find in PDF',
      );
      await tester.enterText(search, 'SENSITIVE SAMPLE');
      await _pump(tester);
      expect(controller.findMarks, hasLength(2));
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Redact search matches…'));
        await _until(
          tester,
          () =>
              dialog.evaluate().isNotEmpty &&
              find
                  .descendant(of: dialog, matching: find.byType(RawImage))
                  .evaluate()
                  .isNotEmpty,
        );
      });
      await _pump(tester);
      final review = tester.widget<StudioPdfRedactionDialog>(dialog);
      expect(review.initialMarks.map((mark) => mark.pageIndex), [0, 1]);
      expect(review.initialMarks.every((mark) => mark.rect.width > 40), isTrue);
      expect(review.existingMarks, hasLength(1));
      final paintedMasks = find.descendant(
        of: find.byKey(const ValueKey('pdf-redaction-preview')),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color == Colors.black,
        ),
      );
      // The editable mask is the only overlay. A source rectangle would
      // conceal the visible gap between its quads in the native preview.
      expect(paintedMasks, findsOneWidget);

      final export = find.byKey(const ValueKey('pdf-redaction-export'));
      final confirm = find.byKey(const ValueKey('pdf-redaction-confirm'));
      Future<void> startExport(bool Function() finished) async {
        await tester.tap(export);
        await _pump(tester);
        await tester.runAsync(() async {
          await tester.tap(confirm);
          await _until(tester, finished);
        });
        await _pump(tester);
      }

      picker.destination = source.path;
      await startExport(
        () => find
            .text('Choose a destination different from the source PDF.')
            .evaluate()
            .isNotEmpty,
      );
      expect(source.readAsBytesSync(), original);
      expect(dialog, findsOneWidget);
      picker.destination = target.path;
      await startExport(() => target.existsSync() && dialog.evaluate().isEmpty);
      expect(picker.names, ['Redacted.pdf', 'Redacted.pdf']);
      expect(source.readAsBytesSync(), original);
      expect(controller.file, same(file));
      expect(controller.isDirty, isTrue);
      expect(controller.file!.info.title, 'Pending private title');

      final result = target.readAsBytesSync();
      final redacted = PdfFile.open(result);
      expect(redacted.pageCount, 2);
      expect(redacted.pageAt(0).width, closeTo(270, .001));
      expect(redacted.pageAt(1).width, closeTo(360, .001));
      expect(redacted.pageAt(1).height, closeTo(270, .001));
      expect(redacted.pageAt(1).rotate, 0);
      expect(PdfExtract.documentText(redacted), '');
      expect(redacted.embeddedFiles, isEmpty);
      expect(redacted.pageLabelRanges, isEmpty);
      expect(redacted.annotsOn(0), isEmpty);
      expect(redacted.info.title, 'Redacted document');
      expect(redacted.info.author, isEmpty);
      expect(redacted.pdfAProfile, isNull);
      final raw = latin1.decode(result);
      for (final word in [
        'Confidential',
        'SENSITIVE SAMPLE',
        'Private note',
        'Pending private title',
        'private.txt',
      ]) {
        expect(raw, isNot(contains(word)));
      }
      expect(
        calls.where((call) => (call['regions'] as List).isNotEmpty),
        hasLength(4),
      );
      for (final call in calls) {
        expect(File(call['path']! as String).existsSync(), isFalse);
      }
      final output = Platform.environment['CRISP_PDF_REDACTION_OUTPUT'];
      if (output != null) {
        source.copySync('$output/source.pdf');
        target.copySync('$output/redacted.pdf');
        File('$output/render-plan.json').writeAsStringSync(
          jsonEncode([
            for (final call
                in calls
                    .where((call) => (call['regions'] as List).isNotEmpty)
                    .take(2))
              {'pageIndex': call['pageIndex'], 'regions': call['regions']},
          ]),
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );
}
