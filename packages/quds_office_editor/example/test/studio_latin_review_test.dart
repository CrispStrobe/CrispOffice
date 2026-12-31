import 'package:crisp_language/crispnlp.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_crispnlp_dialog.dart';

const _source = 'amo amo';
const _preview = 'amō amō';

Future<WordEditorController> _open(
  WidgetTester tester, {
  bool tracked = false,
}) async {
  await tester.binding.setSurfaceSize(const Size(1300, 1050));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final controller = WordEditorController(
    document: WmlDocument(
      sections: [
        WmlSection(
          blocks: [
            WmlParagraph(inlines: [WmlRun(text: _source)]),
            WmlParagraph(
              inlines: [
                WmlRun(text: '😀 amo', properties: WmlRunProps(bold: true)),
                WmlRun(text: ' amo amo'),
              ],
            ),
          ],
        ),
      ],
    )..trackRevisions = tracked,
    config: const OfficeSurfaceConfig(autofocus: false),
  );
  addTearDown(controller.dispose);
  controller.documentCaret
    ..paragraphIndex = 1
    ..selectionAnchorParagraph = 1
    ..selectionAnchor = 3
    ..logicalIndex = 3 + _source.length;
  await tester.pumpWidget(
    MaterialApp(home: StudioCrispNlpDialog(controller: controller)),
  );
  await tester.tap(find.byKey(const Key('crispnlp-language')));
  await tester.pumpAndSettle();
  final latin = find.text(CrispNlpModel.latin.label).last;
  await tester.ensureVisible(latin);
  await tester.pumpAndSettle();
  await tester.tap(latin);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Inspect Latin offline'));
  await tester.pumpAndSettle();
  return controller;
}

void main() {
  testWidgets('review and reveal preserve the selection scope for one undo', (
    tester,
  ) async {
    final controller = await _open(tester);
    final paragraph = controller.document.paragraphs.last;
    expect(paragraph.text, '😀 $_source amo');
    expect(find.text(_preview), findsOneWidget);
    final second = find.byKey(const PageStorageKey('latin-word-1'));
    await tester.scrollUntilVisible(
      second,
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: second,
        matching: find.byTooltip('Select token in document'),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.documentCaret.normalizedRange.startIdx, 7);
    expect(controller.documentCaret.normalizedRange.endIdx, 10);
    final apply = find.text('Apply macrons');
    await tester.ensureVisible(apply);
    await tester.pumpAndSettle();
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(paragraph.text, '😀 $_preview amo');
    expect(controller.document.paragraphs.first.text, _source);
    final runs = paragraph.inlines.whereType<WmlRun>();
    expect(runs.first.properties.bold, isTrue);
    expect(runs.last.properties.bold, isFalse);
    controller.commands.undo();
    expect(paragraph.text, '😀 $_source amo');
    controller.commands.redo();
    expect(paragraph.text, '😀 $_preview amo');
  });

  testWidgets('inspect inflections with tracked changes, without editing', (
    tester,
  ) async {
    final controller = await _open(tester, tracked: true);
    expect(find.text(_preview), findsOneWidget);
    expect(find.text('Apply macrons'), findsNothing);
    final first = find.text('1. amo');
    await tester.ensureVisible(first);
    await tester.pumpAndSettle();
    await tester.tap(first);
    await tester.pumpAndSettle();
    final inflect = find.textContaining('Inflect ').first;
    await tester.ensureVisible(inflect);
    await tester.pumpAndSettle();
    await tester.tap(inflect);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNWidgets(2));
    expect(find.text('No known inflections.'), findsNothing);
    expect(controller.document.paragraphs.last.text, '😀 $_source amo');
  });

  testWidgets('external edits discard a stale preview', (tester) async {
    final controller = await _open(tester);
    expect(find.text('Apply macrons'), findsOneWidget);
    controller.insertText('novum');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('latin-preview')), findsNothing);
    expect(find.text('Apply macrons'), findsNothing);
    expect(find.byKey(const Key('crispnlp-status')), findsOneWidget);
  });
}
