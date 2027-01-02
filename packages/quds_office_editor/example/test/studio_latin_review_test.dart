import 'dart:async';

import 'package:crisp_language/classical.dart';
import 'package:crisp_language/crispnlp.dart';
import 'package:crispoffice_cli/georges.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_crispnlp_dialog.dart';
import 'package:quds_office_studio/studio_latin_review.dart';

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
  testWidgets('Georges is opt-in and keeps the second occurrence separate', (
    tester,
  ) async {
    final analysis = analyzeLatin(_source);
    var requests = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              StudioLatinReview(
                analysis: analysis,
                onReveal: (_) {},
                onApply: null,
                lookup: (query) async {
                  expect(query.analysis, same(analysis));
                  if (++requests == 1) throw const FormatException();
                  return {
                    1: const GeorgesHint(
                      sense: (
                        id: 'demo.1',
                        definition: 'lieben',
                        reviewed: true,
                      ),
                      gap: 0.09,
                      examples: [
                        (text: 'amo te', cosine: 0.91),
                        (text: 'amo patriam', cosine: 0.83),
                      ],
                      alternatives: [
                        (id: 'demo.2', definition: 'mögen', reviewed: true),
                      ],
                      url:
                          'https://www.e-rara.ch/zut/content/pageview/28180404',
                    ),
                  };
                },
              ),
            ],
          ),
        ),
      ),
    );
    final button = find.textContaining('Send this passage');
    expect(requests, 0);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.textContaining('Check the local Georges'), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(requests, 2);
    expect(find.textContaining('Check the local Georges'), findsNothing);
    final second = find.byKey(const PageStorageKey('latin-word-1'));
    expect(
      find.descendant(
        of: second,
        matching: find.textContaining('Reviewed · lieben'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('lieben'), findsOneWidget);
    await tester.tap(find.text('2. amo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cosine gap 0.090'), findsOneWidget);
    expect(find.textContaining('demo.2 · mögen'), findsOneWidget);
    expect(find.text('amo te'), findsNothing);
    await tester.ensureVisible(find.text('Why this meaning?'));
    await tester.tap(find.text('Why this meaning?'));
    await tester.pumpAndSettle();
    expect(find.text('amo te'), findsOneWidget);
    expect(find.text('Cosine similarity 0.910'), findsOneWidget);
    expect(find.text('amo patriam'), findsOneWidget);
    expect(requests, 2);
    expect(find.text(_preview), findsOneWidget);
  });

  testWidgets('a late response does not cross analysis snapshots', (
    tester,
  ) async {
    final pending = Completer<Map<int, GeorgesHint>>();
    Widget page(LanguageAnalysis analysis) => MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          slivers: [
            StudioLatinReview(
              key: ObjectKey(analysis),
              analysis: analysis,
              onReveal: (_) {},
              onApply: null,
              lookup: (_) => pending.future,
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(page(analyzeLatin('amo')));
    await tester.tap(find.textContaining('Send this passage'));
    await tester.pump();
    await tester.pumpWidget(page(analyzeLatin('creavit')));
    pending.complete({});
    await tester.pumpAndSettle();
    expect(find.textContaining('No contextual Georges'), findsNothing);
    expect(find.text('1. creavit'), findsOneWidget);
  });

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
