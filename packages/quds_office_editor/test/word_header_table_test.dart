import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

WmlParagraph _paragraph(String text) =>
    WmlParagraph(inlines: [WmlRun(text: text)]);

/// A header with a table of two columns below a long line, as it is read.
WordEditorController _controller() {
  final table = WmlTable(
    grid: [230, 230],
    rows: [
      for (final row in [
        ['One', 'Two'],
        ['Three', 'Four'],
      ])
        WmlTableRow(
          cells: [
            for (final text in row)
              WmlTableCell(width: 230, blocks: [_paragraph(text)]),
          ],
        ),
    ],
  );
  final document = WmlDocument(
    sections: [
      WmlSection(
        header: [
          _paragraph('${'Some words of a letterhead ' * 6}end'),
          ...WordStory.paragraphsOf(table),
        ],
        blocks: [_paragraph('Body')],
      ),
    ],
  );
  final controller = WordEditorController(document: document);
  addTearDown(controller.dispose);
  controller.proofing.enabled = false;
  controller.beginHeaderFooterEdit(0, footer: false);
  return controller;
}

void main() {
  List<String> texts(WordEditorController controller) => [
    for (final paragraph in controller.headerFooterParagraphs.skip(1))
      paragraph.text,
  ];
  void place(WordEditorController controller, int paragraph, int index) =>
      controller.caret
        ..paragraphIndex = paragraph
        ..logicalIndex = index
        ..collapseSelection();

  test('the caret moves by lines, and within the columns of a table', () {
    final controller = _controller();
    final lines = controller.documentLaidOut.pages.single.header;
    final long = lines.where((line) => line.paragraphIndex == 0).toList();
    expect(long.length, greaterThan(1));
    final second = long[1].glyphs.first.glyph.logicalIndex;
    place(controller, 0, 3);
    controller.moveCaretLine(1);
    expect(controller.caret.paragraphIndex, 0);
    expect(controller.caret.logicalIndex, closeTo(second + 3, 1));
    controller.moveCaretToBoundary(end: false, line: true);
    expect(controller.caret.logicalIndex, second);
    controller.moveCaretLine(-1);
    expect(
      [controller.caret.paragraphIndex, controller.caret.logicalIndex],
      [0, 0],
    );

    // Between the last word of a line and its space.
    place(controller, 0, second - 1);
    controller.moveCaretToBoundary(end: false, line: true);
    expect(controller.caret.logicalIndex, 0);

    place(controller, 2, 0);
    controller.moveCaretVisual(toRight: true);
    controller.moveCaretLine(1);
    expect(controller.caret.paragraphIndex, 4);
    controller.moveCaretLine(-1);
    expect(controller.caret.paragraphIndex, 2);
    controller.moveCaretVisual(toRight: true);
    expect(
      [controller.caret.paragraphIndex, controller.caret.logicalIndex],
      [2, 2],
    );
  });

  test('cells stay when text is removed at their edges', () {
    final controller = _controller();
    place(controller, 2, 0);
    controller.deleteSelectionOr(backward: true);
    place(controller, 1, 3);
    controller.deleteSelectionOr(backward: false);
    place(controller, 1, 0);
    controller.deleteSelectionOr(backward: true);
    expect(texts(controller), ['One', 'Two', 'Three', 'Four']);

    controller.caret
      ..selectionAnchorParagraph = 1
      ..selectionAnchor = 1
      ..paragraphIndex = 4
      ..logicalIndex = 2;
    controller.deleteSelectionOr(backward: true);
    expect(texts(controller), ['O', '', '', 'ur']);
    controller.undo();
    expect(texts(controller), ['One', 'Two', 'Three', 'Four']);
  });

  test('a new paragraph is in the same cell, and can go again', () {
    final controller = _controller();
    place(controller, 1, 3);
    controller.insertParagraphBreak();
    controller.insertText('more');
    expect(texts(controller), ['One', 'more', 'Two', 'Three', 'Four']);
    final blocks = WordStory.blocks(controller.headerFooterParagraphs);
    final cell = (blocks[1] as WmlTable).rows.first.cells.first;
    expect(
      [for (final block in cell.blocks) (block as WmlParagraph).text],
      ['One', 'more'],
    );
    place(controller, 2, 0);
    controller.deleteSelectionOr(backward: true);
    expect(texts(controller), ['Onemore', 'Two', 'Three', 'Four']);
  });

  testWidgets('a click finds its cell', (tester) async {
    final controller = _controller()..endHeaderFooterEdit();
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1000, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: QudsWordEditor(controller: controller)),
      ),
    );
    controller.beginHeaderFooterEdit(0, footer: false);
    await tester.pump();
    final canvas = tester.renderObject<RenderWordCanvas>(
      find.byType(WordCanvas),
    );
    final line = controller.documentLaidOut.pages.single.header.last;
    final glyph = line.glyphs[2];
    await tester.tapAt(
      canvas.localToGlobal(
        canvas.windowForPagePoint(
          0,
          Offset(glyph.x + glyph.advance * .1, line.y + line.height / 2),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      [controller.caret.paragraphIndex, controller.caret.logicalIndex],
      [4, 2],
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('tables and pictures stay in sight while the header is edited', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 460);
    addTearDown(tester.view.reset);
    final document = WmlDocument(
      sections: [
        WmlSection(
          header: [
            ...WordStory.paragraphsOf(
              WmlTable(
                grid: [200],
                properties: WmlTableProps(
                  borders: true,
                  borderColor: 'FF0000',
                  borderWidth: 3,
                ),
                rows: [
                  WmlTableRow(
                    cells: [
                      WmlTableCell(
                        fillColor: '00FF00',
                        blocks: [_paragraph('One')],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          blocks: [_paragraph('Body')],
        ),
      ],
    );
    final laid = WordLayoutEngine(font: null).layout(document);
    final cell = laid.pages.single.frames.firstWhere(
      (box) => box.kind == LaidOutBoxKind.tableCell,
    );
    for (final editing in [false, true]) {
      const key = ValueKey('page');
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: key,
            child: WordCanvas(
              document: document,
              laidOut: laid,
              caret: CaretEngine(),
              editingHeader: editing,
              storyParagraphs: editing ? document.sections.single.header : null,
              config: const OfficeSurfaceConfig(
                mode: OfficeInteractionMode.viewing,
                theme: OfficeTheme.light,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final canvas = tester.renderObject<RenderWordCanvas>(
        find.byType(WordCanvas),
      );
      final colors = await tester.runAsync(() async {
        final image = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(key))
            .toImage();
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        List<int> at(double x, double y) {
          final point = canvas.windowForPagePoint(0, Offset(x, y));
          final start = (point.dy.round() * image.width + point.dx.round()) * 4;
          return [for (var i = 0; i < 3; i++) data.getUint8(start + i)];
        }

        final result = [
          at(cell.x, cell.y + cell.height / 2),
          at(cell.x + cell.width - 20, cell.y + cell.height / 2),
        ];
        image.dispose();
        return result;
      });
      expect(colors, [
        [255, 0, 0],
        [0, 255, 0],
      ], reason: 'editing: $editing');
    }
  });
}
