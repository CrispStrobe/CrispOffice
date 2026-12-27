import 'dart:async';
import 'dart:io';

import 'package:crispoffice_cli/arud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_arud_dialog.dart';

const _text = 'بيت # شعر';

Future<WordEditorController> _start(
  WidgetTester tester,
  Future<List<ArudVerse>> Function(String) scan,
) async {
  final controller = WordEditorController(
    document: WmlDocument.empty(text: '😀 $_text'),
    config: const OfficeSurfaceConfig(autofocus: false),
  );
  addTearDown(controller.dispose);
  controller.documentCaret
    ..paragraphIndex = 0
    ..selectionAnchorParagraph = 0
    ..selectionAnchor = 3
    ..logicalIndex = 3 + _text.length;
  await tester.pumpWidget(
    MaterialApp(
      home: StudioArudDialog(controller: controller, scan: scan),
    ),
  );
  return controller;
}

void main() {
  testWidgets(
    'scans only on request and keeps original spelling and selection',
    (tester) async {
      String? input;
      final controller = await _start(tester, (text) async {
        input = text;
        return ArudVerse.parse(text, '{"status":"needs_vowels"}');
      });
      final revision = controller.contentRevision;
      expect(input, isNull);
      await tester.tap(find.text('Scan verse'));
      await tester.pumpAndSettle();
      expect(input, _text);
      expect(find.textContaining('Add vowel marks'), findsOneWidget);
      expect(controller.document.paragraphs.first.text, '😀 $_text');
      expect(controller.contentRevision, revision);
      expect(controller.documentCaret.normalizedRange.startIdx, 3);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('ignores stale scans after an edit', (tester) async {
    final answer = Completer<List<ArudVerse>>();
    final controller = await _start(tester, (_) => answer.future);
    await tester.tap(find.text('Scan verse'));
    await tester.pump();
    controller.insertText('جديد');
    answer.complete(ArudVerse.parse(_text, '{"status":"needs_vowels"}'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Add vowel marks'), findsNothing);
    expect(find.textContaining('changed'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('a missing optional executable shows setup guidance', (
    tester,
  ) async {
    await _start(
      tester,
      (_) async => throw const ProcessException('crisp-arud', []),
    );
    await tester.tap(find.text('Scan verse'));
    await tester.pumpAndSettle();
    expect(find.textContaining('CRISP_ARUD_EXECUTABLE'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
