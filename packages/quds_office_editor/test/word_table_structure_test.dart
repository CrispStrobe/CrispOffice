import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

WmlTable _table(List<String> values, {double width = 150}) => WmlTable(
  grid: [width],
  rows: [
    for (final (index, text) in values.indexed)
      WmlTableRow(
        repeatHeader: index == 0,
        cells: [
          WmlTableCell(
            width: width,
            blocks: [
              WmlParagraph(
                inlines: [
                  WmlRun(
                    text: text,
                    properties: WmlRunProps(bold: index == 0),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
  ],
);

List<WmlTable> _tables(WmlDocument doc) =>
    doc.sections.single.blocks.whereType<WmlTable>().toList();

List<String> _values(WmlTable table) =>
    WordTree.paragraphs([table]).map((paragraph) => paragraph.text).toList();

Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

void main() {
  setUpAll(OfficeHostFonts.ensureRegistered);

  test('split and join preserve live rows, bookmark and revision identity', () {
    final original = _table(['Heading', 'First', 'Second', 'Third']);
    final rows = List.of(original.rows);
    final paragraphs = WordTree.paragraphs([original]).toList();
    final start = WmlBookmarkBoundary(id: '11', isStart: true, name: 'Across');
    final end = WmlBookmarkBoundary(id: '11', isStart: false);
    paragraphs[1].inlines.insert(0, start);
    paragraphs[2].inlines.add(end);
    final document = WmlDocument(
      sections: [
        WmlSection(blocks: [original]),
      ],
    );
    final revision = WmlRevision(
      id: 4,
      kind: WmlRevisionKind.insert,
      paragraphIndex: 2,
      start: 0,
      end: 6,
      text: 'Second',
    );
    document.revisions.add(revision);
    final controller = WordEditorController(document: document);
    addTearDown(controller.dispose);
    controller.documentCaret
      ..paragraphIndex = 2
      ..logicalIndex = 3
      ..collapseSelection();

    expect(controller.splitTable(original, 2), isTrue);
    final split = _tables(document);
    expect(split.map(_values), [
      ['Heading', 'First'],
      ['Second', 'Third'],
    ]);
    expect(split.first.rows.first, same(rows.first));
    expect(split.last.rows.first, same(rows[2]));
    expect(split.map(WordTable.headerRowCount), [1, 0]);
    expect(document.sections.single.blocks[1], isA<WmlParagraph>());
    expect(paragraphs[1].inlines.first, same(start));
    expect(paragraphs[2].inlines.last, same(end));
    expect(
      WordRevisions.resolveParagraph(document, revision),
      same(paragraphs[2]),
    );
    expect(controller.tableAtCaret?.table, same(split.last));
    expect(controller.documentCaret.logicalIndex, 3);

    expect(controller.joinTable(split.last, previous: true), isTrue);
    expect(_tables(document).single.rows, rows);
    expect(controller.documentCaret.paragraphIndex, 2);
    expect(controller.documentCaret.logicalIndex, 3);
    controller.undo();
    expect(_tables(document), split);
    expect(controller.tableAtCaret?.table, same(split.last));
    controller.undo();
    expect(_tables(document).single, same(original));
    expect(controller.tableAtCaret?.row, 2);
    controller.redo();
    controller.redo();
    expect(_tables(document).single.rows, rows);
    expect(
      WordRevisions.resolveParagraph(document, revision),
      same(paragraphs[2]),
    );
    expect(WordBookmarks.boundariesInBlocks(document.sections.single.blocks), [
      start,
      end,
    ]);
  });

  test('joining protects meaningful separators and incompatible tables', () {
    final upper = _table(['Upper']);
    final lower = _table(['Lower'], width: 149);
    final gap = WmlParagraph(
      properties: WmlParagraphProps(pageBreakBefore: true),
    );
    final section = WmlSection(blocks: [upper, gap, lower]);
    final document = WmlDocument(sections: [section]);
    final controller = WordEditorController(document: document);
    addTearDown(controller.dispose);
    expect(controller.joinTable(upper, previous: false), isFalse);
    lower.grid[0] = 150;
    expect(controller.joinTable(upper, previous: false), isFalse);
    gap.properties.pageBreakBefore = false;
    gap.inlines.add(WmlBookmarkBoundary(id: '12', isStart: true, name: 'Keep'));
    expect(controller.joinTable(upper, previous: false), isFalse);
    gap.inlines.clear();
    gap.inlines.add(WmlRun(text: ' '));
    expect(controller.joinTable(upper, previous: false), isFalse);
    gap.inlines.clear();
    expect(controller.canJoinTable(upper, previous: false), isTrue);
    document.trackRevisions = true;
    expect(controller.joinTable(upper, previous: false), isFalse);
    expect(section.blocks, [upper, gap, lower]);
    expect(controller.canUndo, isFalse);
    document.trackRevisions = false;
    section.blocks.remove(gap);
    expect(controller.joinTable(lower, previous: true), isTrue);
    expect(_values(_tables(document).single), ['Upper', 'Lower']);
  });

  test('saved split stays separate and can be joined after reopening', () {
    final original = _table(['Stock', 'Apples', 'Pears', 'Plums']);
    final controller = WordEditorController(
      document: WmlDocument(
        sections: [
          WmlSection(blocks: [original]),
        ],
      ),
    );
    addTearDown(controller.dispose);
    expect(controller.splitTable(original, 2), isTrue);
    final splitBytes = controller.saveBytes();
    final reopened = WordEditorController.fromBytes(splitBytes);
    addTearDown(reopened.dispose);
    final split = _tables(reopened.document);
    expect(split.map(_values), [
      ['Stock', 'Apples'],
      ['Pears', 'Plums'],
    ]);
    expect(reopened.document.sections.single.blocks[1], isA<WmlParagraph>());
    expect(reopened.joinTable(split.first, previous: false), isTrue);
    final joinedBytes = reopened.saveBytes();
    final joined = _tables(WordDeserializer().readBytes(joinedBytes)).single;
    expect(_values(joined), ['Stock', 'Apples', 'Pears', 'Plums']);
    expect(joined.grid, [150]);
    expect(WordTable.headerRowCount(joined), 1);
    final heading = joined.rows.first.cells.first.blocks.single as WmlParagraph;
    expect((heading.inlines.first as WmlRun).properties.bold, isTrue);
    if (Platform.environment['CRISP_WRITER_TABLE_STRUCTURE_FIXTURE']
        case final path?) {
      File('$path-split.docx').writeAsBytesSync(splitBytes);
      File('$path-joined.docx').writeAsBytesSync(joinedBytes);
    }
  });

  testWidgets('cell context menu splits at the clicked row and rejoins', (
    tester,
  ) async {
    final controller = WordEditorController(
      config: const OfficeSurfaceConfig(showRulers: false),
      document: WmlDocument(
        sections: [
          WmlSection(
            blocks: [
              _table(['Heading', 'First', 'Second', 'Third']),
            ],
          ),
        ],
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QudsWordEditor(
            controller: controller,
            enableLiveProofing: false,
          ),
        ),
      ),
    );
    await _frames(tester);
    Future<void> openCell(WmlTable table, int row) async {
      final canvas = tester.renderObject<RenderWordCanvas>(
        find.byType(WordCanvas),
      );
      final box = controller.documentLaidOut.pages.first.frames.firstWhere(
        (box) => identical(box.table, table) && box.tableRow == row,
      );
      final gesture = await tester.startGesture(
        canvas.localToGlobal(
          canvas.windowForPagePoint(0, Offset(box.x + 10, box.y + 8)),
        ),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await _frames(tester);
    }

    await openCell(_tables(controller.document).single, 2);
    await tester.tap(find.text('Split Table'));
    await _frames(tester);
    final split = _tables(controller.document);
    expect(split.map(_values), [
      ['Heading', 'First'],
      ['Second', 'Third'],
    ]);
    await openCell(split.last, 0);
    await tester.tap(find.text('Join with Previous Table'));
    await _frames(tester);
    expect(_values(_tables(controller.document).single), [
      'Heading',
      'First',
      'Second',
      'Third',
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
