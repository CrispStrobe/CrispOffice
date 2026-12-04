import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_print_dialog.dart';

PdfFile _openFixture(String name, {String? password}) {
  final bytes = File(
    '../../quds_office_engine/test/fixtures/pdf_security/$name.pdf',
  ).readAsBytesSync();
  return PdfFile.open(bytes, password: password);
}

Finder _action(String label) => find.widgetWithText(FilledButton, label);

Future<void> _openDialog(
  WidgetTester tester,
  PdfFile file, {
  bool printing = true,
  StudioPrepareRestrictedPrint? prepareRestrictedPrint,
  ValueChanged<StudioPrintResult?>? onClose,
}) async {
  await tester.binding.setSurfaceSize(const Size(1240, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final result = await showDialog<StudioPrintResult>(
                context: context,
                builder: (_) => StudioPrintDialog(
                  source: StudioPrintSource(
                    document: file.originalBytes,
                    fonts: const OfficeFontSet(),
                    title: 'Print fixture',
                    openPdf: file,
                  ),
                  printing: printing,
                  t: (en, _, _) => en,
                  prepareRestrictedPrint: prepareRestrictedPrint,
                ),
              );
              onClose?.call(result);
            },
            child: const Text('Open print dialog'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open print dialog'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _until(WidgetTester tester, bool Function() condition) async {
  await tester.runAsync(() async {
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (!condition() && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await tester.pump();
    }
  });
  expect(condition(), isTrue);
}

bool _printEnabled(WidgetTester tester) => tester
    .widgetList<FilledButton>(_action('Print'))
    .any((button) => button.onPressed != null);

void main() {
  testWidgets('Word print shows concrete document default values', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1240, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final document = WmlDocument(
      sections: [
        WmlSection(
          pageSize: WmlPageSize.letter().landscape,
          margins: WmlPageMargins.narrow,
          blocks: [
            WmlParagraph(inlines: [WmlRun(text: 'Word print settings')]),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: StudioPrintDialog(
          source: StudioPrintSource(
            document: document,
            fonts: const OfficeFontSet(),
            title: 'Word fixture',
          ),
          printing: true,
          t: (en, _, _) => en,
        ),
      ),
    );
    await _until(tester, () => _printEnabled(tester));
    expect(find.text('US Letter · 279.4 × 215.9 mm'), findsOneWidget);
    expect(find.text('Landscape'), findsOneWidget);
    expect(find.text('12.7 mm on each side'), findsOneWidget);
    expect(find.text('Actual size (100%)'), findsOneWidget);
    expect(find.text('Document settings'), findsNothing);
  });

  testWidgets('Word prints all pages even with the preview on page two', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1240, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final document = WmlDocument(
      sections: [
        WmlSection(
          blocks: [
            for (var index = 1; index <= 3; index++)
              WmlParagraph(
                inlines: [WmlRun(text: 'Word page $index')],
                properties: WmlParagraphProps(pageBreakBefore: index > 1),
              ),
          ],
        ),
      ],
    );
    StudioPrintResult? delivered;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                delivered = await showDialog<StudioPrintResult>(
                  context: context,
                  builder: (_) => StudioPrintDialog(
                    source: StudioPrintSource(
                      document: document,
                      fonts: const OfficeFontSet(),
                      title: 'Three pages',
                    ),
                    printing: true,
                    t: (en, _, _) => en,
                  ),
                );
              },
              child: const Text('Open Word print'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Word print'));
    await _until(tester, () => _printEnabled(tester));
    await tester.pumpAndSettle();
    expect(find.text('Page 1 of 3'), findsOneWidget);
    await tester.tap(find.byTooltip('Next page'));
    await tester.pump();
    await _until(
      tester,
      () =>
          _printEnabled(tester) &&
          find.text('Page 2 of 3').evaluate().isNotEmpty,
    );
    await tester.tap(_action('Print'));
    await _until(tester, () => delivered != null);
    final output = PdfFile.open(delivered!.bytes);
    expect(output.pageCount, 3);
    for (var index = 1; index <= 3; index++) {
      expect(PdfExtract.documentText(output), contains('Word page $index'));
    }
  });

  testWidgets(
    'restricted print validates the range, lets a job stop, and retries',
    (tester) async {
      final file = _openFixture('r6-low-geometry');
      expect(file.printQuality, PdfPrintQuality.lowResolution);
      final output = StudioPrintResult(Uint8List(3), 240, 160);
      final pending = Completer<StudioPrintResult?>();
      bool Function()? canContinue;
      StudioPrintResult? delivered;
      var requests = 0;
      var closes = 0;

      await _openDialog(
        tester,
        file,
        prepareRestrictedPrint:
            ({
              required file,
              required indices,
              required shouldContinue,
              required onPage,
            }) async {
              expect(file.printQuality, PdfPrintQuality.lowResolution);
              expect(indices, [1]);
              expect(shouldContinue(), isTrue);
              canContinue = shouldContinue;
              requests++;
              onPage(1);
              if (requests == 1) return pending.future;
              if (requests == 2) throw StateError('Test preparation failure');
              return output;
            },
        onClose: (result) {
          closes++;
          delivered = result;
        },
      );
      await _until(tester, () => _printEnabled(tester));
      expect(find.byType(PdfPageThumb), findsOneWidget);
      expect(
        find.textContaining('image-only printing at up to 150 DPI'),
        findsOneWidget,
      );
      expect(find.text('Paper size'), findsNothing);
      expect(find.text('Reset'), findsNothing);

      await tester.tap(find.text('All pages'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Page range').last);
      await tester.pumpAndSettle();
      final from = find.widgetWithText(TextField, 'From');
      await tester.enterText(from, '3');
      await tester.pump();
      expect(find.text('Enter a range from 1 to 2.'), findsOneWidget);
      expect(_printEnabled(tester), isFalse);
      await tester.enterText(from, '2');
      await _until(tester, () => _printEnabled(tester));
      expect(
        tester.widget<PdfPageThumb>(find.byType(PdfPageThumb)).list.page.index,
        1,
      );
      expect(tester.widget<TextField>(from).enabled, isTrue);

      await tester.tap(_action('Print'));
      await tester.pump();
      expect(requests, 1);
      expect(closes, 0);
      expect(find.text('Preparing pages 1 / 1'), findsOneWidget);
      expect(tester.widget<TextField>(from).enabled, isFalse);
      await tester.tap(find.widgetWithText(TextButton, 'Stop'));
      await tester.pump();
      expect(canContinue!(), isFalse);
      expect(find.text('Stopping…'), findsOneWidget);
      pending.complete(output);
      await tester.pumpAndSettle();
      expect(closes, 0);
      expect(find.text('Print preparation stopped.'), findsOneWidget);
      expect(_printEnabled(tester), isTrue);

      await tester.tap(_action('Print'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Try again.'), findsOneWidget);
      expect(closes, 0);
      expect(_printEnabled(tester), isTrue);

      await tester.tap(_action('Print'));
      await tester.pumpAndSettle();
      expect(requests, 3);
      expect(closes, 1);
      expect(delivered, same(output));
      expect(find.byType(StudioPrintDialog), findsNothing);
    },
  );

  testWidgets('closing preparation discards a late raster result', (
    tester,
  ) async {
    final pending = Completer<StudioPrintResult?>();
    bool Function()? canContinue;
    StudioPrintResult? delivered;
    var closes = 0;
    await _openDialog(
      tester,
      _openFixture('r6-empty'),
      prepareRestrictedPrint:
          ({
            required file,
            required indices,
            required shouldContinue,
            required onPage,
          }) {
            canContinue = shouldContinue;
            return pending.future;
          },
      onClose: (result) {
        closes++;
        delivered = result;
      },
    );
    await _until(tester, () => _printEnabled(tester));
    await tester.tap(_action('Print'));
    await tester.pump();
    expect(canContinue!(), isTrue);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(StudioPrintDialog), findsNothing);
    expect(canContinue!(), isFalse);
    pending.complete(StudioPrintResult(Uint8List(3), 195, 220));
    await tester.pumpAndSettle();
    expect(closes, 1);
    expect(delivered, isNull);
    expect(find.text('Open print dialog'), findsOneWidget);
  });

  testWidgets('a restricted PDF needs an installed print adapter', (
    tester,
  ) async {
    await _openDialog(tester, _openFixture('r6-empty'));
    expect(
      find.text('Low-resolution printing is unavailable here.'),
      findsOneWidget,
    );
    expect(_printEnabled(tester), isFalse);
    expect(find.byType(PdfPageThumb), findsNothing);
  });

  testWidgets('declared print denial cannot enter raster preparation', (
    tester,
  ) async {
    final file = _openFixture('r6-unicode', password: 'Rätsel-北');
    expect(file.printQuality, PdfPrintQuality.denied);
    await _openDialog(
      tester,
      file,
      prepareRestrictedPrint:
          ({
            required file,
            required indices,
            required shouldContinue,
            required onPage,
          }) async => fail('A denied print reached preparation'),
    );
    expect(find.text('This PDF does not allow printing.'), findsOneWidget);
    expect(_printEnabled(tester), isFalse);
    expect(find.byType(PdfPageThumb), findsNothing);
  });

  testWidgets('encrypted PDF export cannot use the print-only adapter', (
    tester,
  ) async {
    await _openDialog(
      tester,
      _openFixture('r6-empty'),
      printing: false,
      prepareRestrictedPrint:
          ({
            required file,
            required indices,
            required shouldContinue,
            required onPage,
          }) async => fail('An encrypted export reached print preparation'),
    );
    expect(find.text('Use Save As to keep the PDF encrypted.'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(_action('Export PDF')).onPressed,
      isNull,
    );
    expect(find.byType(PdfPageThumb), findsNothing);
  });

  testWidgets('full-quality protected printing keeps the vector job', (
    tester,
  ) async {
    final file = _openFixture('r6-normalized', password: 'pass café IX');
    expect(file.printQuality, PdfPrintQuality.full);
    StudioPrintResult? delivered;

    await _openDialog(
      tester,
      file,
      onClose: (result) => delivered = result,
      prepareRestrictedPrint:
          ({
            required file,
            required indices,
            required shouldContinue,
            required onPage,
          }) async => fail('A full-quality job entered the raster adapter'),
    );
    await _until(tester, () => _printEnabled(tester));
    await tester.tap(_action('Print'));
    await _until(tester, () => delivered != null);
    final output = PdfFile.open(delivered!.bytes);
    expect(output.pageCount, 1);
    expect(
      PdfExtract.documentText(output),
      contains(PdfExtract.documentText(file)),
    );
    expect(PdfExtract.documentText(output).trim(), isNotEmpty);
  });
}
