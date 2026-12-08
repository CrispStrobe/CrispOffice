import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/main.dart';
import 'package:quds_office_studio/studio_chrome.dart';
import 'package:quds_office_studio/studio_pdf_reading_pane.dart';
import 'package:quds_office_studio/studio_pdf_surface.dart';

Uint8List _taggedPdf({String language = 'en-US'}) {
  String stream(String value) =>
      '<</Length ${value.length}>>\nstream\n$value\nendstream';
  const page =
      '/Type/Page /Parent 2 0 R /MediaBox[0 0 300 400] '
      '/Resources<</Font<</F1 5 0 R>>>>';
  const metadata =
      '<x:xmpmeta xmlns:x="adobe:ns:meta/">'
      '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
      '<rdf:Description rdf:about="" xmlns:pdfuaid="http://www.aiim.org/pdfua/ns/id/" pdfuaid:part="1"/>'
      '</rdf:RDF></x:xmpmeta>';
  final objects = [
    '<</Type/Catalog /Pages 2 0 R /PageLabels<</Nums[0<</P(front)>>1<</P(detail)>>]>> /StructTreeRoot 8 0 R /MarkInfo<</Marked true>> /Lang($language) /Metadata 10 0 R>>',
    '<</Type/Pages /Kids [3 0 R 4 0 R] /Count 2>>',
    '<<$page /Contents 6 0 R /StructParents 0>>',
    '<<$page /Contents 7 0 R /StructParents 1>>',
    '<</Type/Font /Subtype/Type1 /BaseFont/Helvetica>>',
    stream(
      '/P<</MCID 0>>BDC BT /F1 12 Tf 25 340 Td (Body on page one) Tj ET EMC\n'
      'BT /F1 12 Tf 25 310 Td (Extra page text) Tj ET\n'
      '/Artifact BMC BT /F1 12 Tf 25 280 Td (Footer artifact) Tj ET EMC',
    ),
    stream(
      '/Heading<</MCID 0>>BDC BT /F1 15 Tf 25 340 Td (Heading on page two) Tj ET EMC\n'
      '/Span<</MCID 1>>BDC BT /F1 12 Tf 25 300 Td (Printed symbol) Tj ET EMC',
    ),
    '<</Type/StructTreeRoot /K 9 0 R /RoleMap<</Heading/H1>> /ParentTree 15 0 R /ParentTreeNextKey 2>>',
    '<</Type/StructElem /S/Document /P 8 0 R /K[11 0 R 12 0 R 13 0 R 14 0 R]>>',
    '<</Type/Metadata /Subtype/XML /Length ${metadata.length}>>\nstream\n$metadata\nendstream',
    '<</Type/StructElem /S/Heading /P 9 0 R /Pg 4 0 R /K 0>>',
    '<</Type/StructElem /S/P /P 9 0 R /Pg 3 0 R /K 0>>',
    '<</Type/StructElem /S/Span /P 9 0 R /Pg 4 0 R /ActualText(Spoken symbol) /K 1>>',
    '<</Type/StructElem /S/Figure /P 9 0 R /Pg 4 0 R /Alt(Figure description)>>',
    '<</Nums[0 [12 0 R] 1 [11 0 R 13 0 R]]>>',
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
    'trailer\n<</Size ${offsets.length} /Root 1 0 R>>\nstartxref\n$xref\n%%EOF\n',
  );
  return Uint8List.fromList(ascii.encode(writer.toString()));
}

class _SavePicker extends FilePicker {
  _SavePicker(this.target);

  final File target;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async => target.path;
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Future<void> _until(WidgetTester tester, bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 12));
  do {
    await Future<void>.delayed(const Duration(milliseconds: 12));
    await tester.pump(const Duration(milliseconds: 24));
    if (condition()) return;
  } while (DateTime.now().isBefore(deadline));
  fail('Timed out waiting for tagged PDF workflow');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => FilePicker.platform = FilePickerIO());

  testWidgets(
    'tagged reader navigates, scopes text, and reports standards separately',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.menu,
        (_) async => null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.menu, null),
      );
      final clipboard = OfficeClipboard.instance;
      final useSystem = clipboard.useSystem;
      clipboard.useSystem = false;
      addTearDown(() {
        clipboard.clear();
        clipboard.useSystem = useSystem;
      });
      final directory = Directory.systemTemp.createTempSync(
        'studio-tagged-reading-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final target = File('${directory.path}/saved.pdf');
      final previous = FilePicker.platform;
      FilePicker.platform = _SavePicker(target);
      addTearDown(() => FilePicker.platform = previous);
      await tester.binding.setSurfaceSize(const Size(1440, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const QudsOfficeStudioApp());
      await _pump(tester);
      final pdf = find.byWidgetPredicate(
        (widget) => widget is StudioAppSwitcher && widget.label == 'PDF',
      );
      await tester.ensureVisible(pdf);
      await tester.tap(pdf);
      await _pump(tester);
      final surface = find.byType(StudioPdfSurface);
      final controller = tester.widget<StudioPdfSurface>(surface).controller;
      final source = _taggedPdf();
      await tester.runAsync(() => controller.loadBytesAsync(source));
      await _pump(tester);
      expect(controller.pageIndex, 0);
      final firstRead = controller.readingBlocksAsync();
      expect(controller.readingBlocksAsync(), same(firstRead));

      final pane = find.byType(StudioPdfReadingPane);
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Reading order').hitTestable().first);
        await _until(
          tester,
          () => find.text('Heading on page two').evaluate().isNotEmpty,
        );
      });
      await _pump(tester);
      expect(pane, findsOneWidget);
      expect(find.text('Tagged order with page text'), findsOneWidget);
      final heading = find.text('Heading on page two');
      final body = find.text('Body on page one');
      expect(
        tester.getTopLeft(heading).dy,
        lessThan(tester.getTopLeft(body).dy),
      );
      final headingTile = find.ancestor(
        of: heading,
        matching: find.byType(ListTile),
      );
      final actions = find.descendant(
        of: headingTile,
        matching: find.byTooltip('Reading block actions'),
      );
      expect(tester.widget<EditableText>(heading).readOnly, isTrue);
      await tester.tap(actions);
      await _pump(tester);
      await tester.tap(find.text('Go to text'));
      await _pump(tester);
      expect(controller.pageIndex, 1);
      expect(controller.canGoBack, isTrue);
      expect(controller.readingBlocksAsync(), same(firstRead));

      await tester.tap(find.byTooltip('Copy reading text'));
      await _pump(tester);
      final logical = clipboard.local!.plain;
      expect(logical, startsWith('Heading on page two\nBody on page one'));
      expect(logical, contains('Spoken symbol'));
      expect(logical, contains('Figure description'));
      expect(logical, contains('Extra page text'));
      expect(logical, isNot(contains('Footer artifact')));
      expect(find.byTooltip('Copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.byTooltip('Copy reading text'), findsOneWidget);
      await tester.tap(actions);
      await _pump(tester);
      await tester.tap(find.text('Copy block'));
      await _pump(tester);
      expect(clipboard.local!.plain, 'Heading on page two');

      clipboard.useSystem = true;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          throw PlatformException(code: 'clipboard-unavailable');
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.tap(find.byTooltip('Copied'));
      await _pump(tester);
      expect(find.byTooltip('Copy failed'), findsOneWidget);
      clipboard.useSystem = false;

      final search = find.byKey(const ValueKey('pdf-reading-search'));
      await tester.enterText(search, 'body   on page');
      await _pump(tester);
      expect(body, findsOneWidget);
      expect(heading, findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _pump(tester);
      expect(controller.pageIndex, 0);

      await tester.enterText(search, 'detail');
      await _pump(tester);
      expect(heading, findsOneWidget);
      expect(body, findsNothing);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await _pump(tester);
      expect(controller.pageIndex, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _pump(tester);
      expect(find.byTooltip('Clear search'), findsNothing);
      expect(body, findsOneWidget);

      await tester.tap(find.byTooltip('Reading scope'));
      await _pump(tester);
      await tester.tap(find.text('Current page'));
      await _pump(tester);
      expect(body, findsNothing);
      expect(heading, findsOneWidget);
      expect(find.text('Spoken symbol'), findsOneWidget);

      await tester.enterText(search, 'symbol');
      await _pump(tester);
      expect(heading, findsNothing);
      expect(find.text('Spoken symbol'), findsOneWidget);

      await tester.tap(find.byTooltip('Accessibility and standards…'));
      await _pump(tester);
      expect(find.text('Declared accessibility profile'), findsOneWidget);
      expect(find.text('PDF/UA-1'), findsOneWidget);
      expect(
        find.textContaining('Conformance requires separate validation'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await _pump(tester);

      clipboard.clear();
      controller.selectAll();
      expect(controller.copySelection(), startsWith('Body on page one'));
      await tester.tapAt(
        tester.getCenter(find.byType(PdfCanvasView)),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await _pump(tester);
      final copyOrder = find.text('Copy in reading order');
      expect(copyOrder, findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(copyOrder);
        await _until(
          tester,
          () =>
              clipboard.local?.plain.startsWith(
                'Heading on page two\nBody on page one',
              ) ==
              true,
        );
      });
      expect(clipboard.local!.plain, isNot(contains('Figure description')));
      expect(clipboard.local!.plain, isNot(contains('Footer artifact')));

      expect(
        controller.replaceDocumentInfo(
          const PdfDocInfo(title: 'Reading fixture'),
        ),
        isTrue,
      );
      await _pump(tester);
      await tester.tap(find.byKey(const ValueKey('ribbon-tab-file')));
      await _pump(tester);
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Save').hitTestable().first);
        await _until(
          tester,
          () => find
              .textContaining('declared standard needs validation')
              .evaluate()
              .isNotEmpty,
        );
      });
      final saved = target.readAsBytesSync();
      expect(saved.sublist(0, source.length), source);
      final reopened = PdfFile.open(saved);
      expect(PdfExtract.readingOrder(reopened), logical);
      expect(
        PdfConformanceInspection.inspect(reopened).pdfUa?.label,
        'PDF/UA-1',
      );
      expect(reopened.info.title, 'Reading fixture');

      final output = Platform.environment['CRISP_PDF_READING_OUTPUT'];
      if (output != null) {
        File('$output/source.pdf').writeAsBytesSync(source);
        target.copySync('$output/saved.pdf');
        File('$output/reading.txt').writeAsStringSync(logical);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets('localized role search and source script survive RTL UI', (
    tester,
  ) async {
    final controller = PdfViewerController.fromBytes(
      _taggedPdf(language: 'en-Arab'),
    );
    addTearDown(controller.dispose);
    final heading = find.text('Heading on page two');
    final body = find.text('Body on page one');
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: StudioPdfReadingPane(
                controller: controller,
                t: (_, de, _) => de,
                onOpenStandards: () {},
              ),
            ),
          ),
        ),
      );
      await _until(tester, () => heading.evaluate().isNotEmpty);
    });
    final search = find.byKey(const ValueKey('pdf-reading-search'));
    await tester.enterText(search, 'überschrift');
    await _pump(tester);
    expect(heading, findsOneWidget);
    expect(
      tester.widget<EditableText>(heading).textDirection,
      TextDirection.rtl,
    );
    expect(body, findsNothing);
    await tester.tap(find.byTooltip('Suche löschen'));
    await _pump(tester);
    expect(body, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a compact RTL reader respects PDF copying permissions', (
    tester,
  ) async {
    final bytes = File(
      '../../quds_office_engine/test/fixtures/pdf_security/r6-empty.pdf',
    ).readAsBytesSync();
    final controller = PdfViewerController.fromBytes(bytes);
    addTearDown(controller.dispose);
    final clipboard = OfficeClipboard.instance;
    final useSystem = clipboard.useSystem;
    clipboard.useSystem = false;
    addTearDown(() {
      clipboard.clear();
      clipboard.useSystem = useSystem;
    });
    await clipboard.write(
      OfficeClipboardPayload.fromPlain('Existing clipboard'),
    );
    await tester.binding.setSurfaceSize(const Size(280, 440));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: StudioPdfReadingPane(
                controller: controller,
                t: (_, _, ar) => ar,
                onOpenStandards: () {},
              ),
            ),
          ),
        ),
      );
      await _until(
        tester,
        () => find.text('Protected PDF fixture').evaluate().isNotEmpty,
      );
      controller.selectAll();
      await controller.copySelectionInReadingOrder();
    });
    await _pump(tester);
    final copy = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'نسخ نص القراءة',
    );
    expect(tester.widget<IconButton>(copy).onPressed, isNull);
    expect(clipboard.local!.plain, 'Existing clipboard');
    final protected = tester.widget<Text>(find.text('Protected PDF fixture'));
    expect(protected.textDirection, TextDirection.ltr);
    expect(find.text('ترتيب محتوى الصفحة'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(tester);
  });
}
