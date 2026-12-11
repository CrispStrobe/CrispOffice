import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_pdf_go_to.dart';
import 'package:quds_office_studio/studio_pdf_location.dart';

PdfFile _labeledPdf({bool duplicate = false}) {
  final objects = [
    '<</Type/Catalog/Pages 2 0 R/PageLabels <</Nums [0 <</P (ii)>>'
        ' 1 <</P (${duplicate ? 'Appendix' : '3'})>> 2 <</P (Appendix)>>]>>'
        '/Dests <</Overview [4 0 R/Fit] /Legacy#20only [4 0 R/Fit]>>'
        '/Names <</Dests <</Names ['
        '(Overview) [5 0 R /XYZ 41 610 1.5] (Overview Detail) [4 0 R /Fit] '
        '(Another Overview) [3 0 R /Fit] (A+B) [3 0 R /Fit] (Broken) [99 0 R /Fit]'
        ']>>>>>>',
    '<</Type/Pages/Count 3/Kids [3 0 R 4 0 R 5 0 R]>>',
    '<</Type/Page/Parent 2 0 R/MediaBox [0 0 520 720]>>',
    '<</Type/Page/Parent 2 0 R/MediaBox [0 0 520 720]>>',
    '<</Type/Page/Parent 2 0 R/MediaBox [0 0 520 720]/CropBox [10 20 410 620]/Rotate 90>>',
  ];
  final pdf = StringBuffer('%PDF-1.7\n');
  final offsets = <int>[];
  for (var index = 0; index < objects.length; index++) {
    offsets.add(pdf.length);
    pdf.writeln('${index + 1} 0 obj ${objects[index]} endobj');
  }
  final xref = pdf.length;
  pdf.writeln('xref\n0 ${objects.length + 1}\n0000000000 65535 f ');
  for (final offset in offsets) {
    pdf.writeln('${offset.toString().padLeft(10, '0')} 00000 n ');
  }
  pdf.write(
    'trailer\n<</Size ${objects.length + 1}/Root 1 0 R>>\nstartxref\n$xref\n%%EOF\n',
  );
  return PdfFile.open(Uint8List.fromList(ascii.encode(pdf.toString())));
}

Future<void> _open(
  WidgetTester tester,
  ValueChanged<StudioPdfGoToTarget?> done, {
  PdfFile? file,
  int currentPage = 0,
}) async {
  final source = file ?? _labeledPdf();
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: FilledButton(
            onPressed: () async {
              done(
                await showStudioPdfGoTo(
                  context,
                  file: source,
                  currentPage: currentPage,
                  t: (en, _, _) => en,
                ),
              );
            },
            child: const Text('Navigate'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Navigate'));
  await tester.pumpAndSettle();
}

Future<void> _submit(WidgetTester tester, String value) async {
  await tester.enterText(find.byType(TextField), value);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  test(
    'local fragments preserve visual coordinates on rotated cropped pages',
    () {
      final file = _labeledPdf();
      final page = file.pageAt(2);
      final zoom = studioResolvePdfLocation(file, '#page=3&zoom=125,40,70')!;
      expect(zoom.pageIndex, 2);
      expect(
        (zoom.destination!.left, zoom.destination!.top, zoom.destination!.zoom),
        (80, 60, 1.25),
      );
      final fit = studioResolvePdfLocation(
        file,
        '#PAGE=3#view=FitH,30',
      )!.destination!;
      expect((fit.mode, fit.left, fit.top), (PdfDestinationMode.fitH, 40, 20));
      final region = studioResolvePdfLocation(
        file,
        '#page=3&viewrect=40,70,100,150',
      )!.destination!;
      expect(
        (region.mode, region.left, region.top, region.right, region.bottom),
        (PdfDestinationMode.fitR, 80, 160, 230, 60),
      );
      for (final destination in [zoom.destination!, fit, region]) {
        final copied = studioBookmarkLocation(page, destination)!;
        expect(
          studioResolvePdfLocation(file, copied)!.destination,
          destination,
        );
      }
      expect(
        studioResolvePdfLocation(file, '#page=3&view=Fit')!.destination!.mode,
        PdfDestinationMode.fit,
      );
    },
  );

  test('malformed and unsupported location fragments stay local and inert', () {
    final file = _labeledPdf();
    for (final fragment in [
      'https://example.test/other.pdf#page=1',
      '#page=0',
      '#page=3&zoom=150,20',
      '#page=3&zoom=NaN',
      '#page=3&zoom=0',
      '#page=3&view=fit,20',
      '#page=3&viewrect=20,20,-30,10',
      '#page=3&viewrect=900,900,20,20',
      '#page=1&toolbar=1',
      '#nameddest=%ZZ',
      '#page=1&',
    ]) {
      expect(
        studioResolvePdfLocation(file, fragment),
        isNull,
        reason: fragment,
      );
    }
    expect(
      studioResolvePdfLocation(file, '#nameddest=Legacy%20only')!.pageIndex,
      1,
    );
    expect(
      studioResolvePdfLocation(file, '#page=1&nameddest=Overview')!.pageIndex,
      2,
    );
    expect(studioResolvePdfLocation(file, '#nameddest=A+B')!.pageIndex, 0);
  });

  test(
    'page and destination lookup preserve named targets and localized digits',
    () {
      final file = _labeledPdf();
      expect(file.resolvePageLabel(' Appendix '), 2);
      expect(file.resolvePageLabel('٢', physical: true), 1);
      expect(file.resolvePageLabel('۳', physical: true), 2);
      expect(file.resolveRelativePage('−١', from: 2), 1);
      expect(file.resolveRelativePage('+۲', from: 1), isNull);
      expect(file.findNamedDestinations('over').map((item) => item.name), [
        'Overview',
        'Overview Detail',
        'Another Overview',
      ]);
      expect(file.findNamedDestinations('broken'), isEmpty);
      expect(
        file.findNamedDestinations('legacy').single.destination.pageIndex,
        1,
      );
    },
  );

  testWidgets(
    'duplicate labels allow selection of the intended physical page',
    (tester) async {
      StudioPdfGoToTarget? result;
      await _open(
        tester,
        (target) => result = target,
        file: _labeledPdf(duplicate: true),
      );
      await _submit(tester, 'Appendix');
      expect(result, isNull);
      expect(find.text('Choose a matching page below.'), findsOneWidget);
      expect(find.text('Physical page 2'), findsOneWidget);
      await tester.tap(find.text('Physical page 3'));
      await tester.pumpAndSettle();
      expect(result?.pageIndex, 2);
    },
  );

  testWidgets('the Go To dialog browses and opens named destinations', (
    tester,
  ) async {
    StudioPdfGoToTarget? result;
    await _open(tester, (target) => result = target);
    await tester.tap(
      find.byWidgetPredicate((widget) => widget is DropdownButtonFormField),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Named destination').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Over');
    await tester.pumpAndSettle();
    expect(find.text('Broken'), findsNothing);
    expect(find.text('Overview Detail'), findsOneWidget);
    await tester.tap(find.text('Overview Detail'));
    await tester.pumpAndSettle();
    expect(result?.pageIndex, 1);
    expect(result?.destination?.mode, PdfDestinationMode.fit);
  });

  testWidgets('relative navigation and first and last page shortcuts', (
    tester,
  ) async {
    StudioPdfGoToTarget? result;
    await _open(tester, (target) => result = target, currentPage: 1);
    await _submit(tester, '+١');
    expect(result?.pageIndex, 2);

    await tester.tap(find.text('Navigate'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('First page'));
    await tester.pumpAndSettle();
    expect(result?.pageIndex, 0);

    await tester.tap(find.text('Navigate'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Last page'));
    await tester.pumpAndSettle();
    expect(result?.pageIndex, 2);
  });

  testWidgets(
    'Go To keeps invalid input open and resolves an authored numeric label',
    (tester) async {
      StudioPdfGoToTarget? result;
      await _open(tester, (target) => result = target);
      await _submit(tester, '99');
      expect(find.text('Destination not found.'), findsOneWidget);
      expect(result, isNull);
      await _submit(tester, '3');
      expect(find.byType(AlertDialog), findsNothing);
      expect(result, (pageIndex: 1, destination: null));
    },
  );

  testWidgets('Go To resolves the physical page despite ambiguous labels', (
    tester,
  ) async {
    StudioPdfGoToTarget? result;
    await _open(tester, (target) => result = target);
    await tester.tap(
      find.byWidgetPredicate((widget) => widget is DropdownButtonFormField),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Physical page number').last);
    await tester.pumpAndSettle();
    await _submit(tester, '3');
    expect(result, (pageIndex: 2, destination: null));
  });

  testWidgets(
    'Go To accepts copied physical locations and encoded named targets',
    (tester) async {
      StudioPdfGoToTarget? result;
      await _open(tester, (target) => result = target);
      await _submit(tester, '#page=3');
      expect(result, (pageIndex: 2, destination: null));
      await tester.tap(find.text('Navigate'));
      await tester.pumpAndSettle();
      await _submit(tester, '#nameddest=%ZZ');
      expect(find.text('Destination not found.'), findsOneWidget);
      await _submit(tester, '#nameddest=%4Fverview');
      expect(result?.pageIndex, 2);
      expect(result?.destination?.top, 610.0);
      expect(result?.destination?.left, 41.0);
      expect(result?.destination?.zoom, 1.5);
    },
  );
}
