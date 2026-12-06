import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_pdf_go_to.dart';

PdfFile _labeledPdf() {
  const objects = [
    '<</Type/Catalog/Pages 2 0 R/PageLabels <</Nums [0 <</P (ii)>>'
        ' 1 <</P (3)>> 2 <</P (Appendix)>>]>>/Dests <</Overview [5 0 R/XYZ 41 610 1.5]>>>>',
    '<</Type/Pages/Count 3/Kids [3 0 R 4 0 R 5 0 R]>>',
    '<</Type/Page/Parent 2 0 R/MediaBox [0 0 520 720]>>',
    '<</Type/Page/Parent 2 0 R/MediaBox [0 0 520 720]>>',
    '<</Type/Page/Parent 2 0 R/MediaBox [0 0 520 720]>>',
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
  ValueChanged<StudioPdfGoToTarget?> done,
) async {
  final file = _labeledPdf();
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: FilledButton(
            onPressed: () async {
              done(
                await showStudioPdfGoTo(
                  context,
                  file: file,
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
