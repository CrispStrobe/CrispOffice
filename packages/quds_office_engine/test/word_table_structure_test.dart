import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

WmlTable _table() => WmlTable(
  grid: [72, 108],
  rows: [
    WmlTableRow(cells: [WordTable.emptyCell(), WordTable.emptyCell()]),
    WmlTableRow(cells: [WordTable.emptyCell(), WordTable.emptyCell()]),
    WmlTableRow(cells: [WordTable.emptyCell(), WordTable.emptyCell()]),
  ],
);

void main() {
  test('split boundaries preserve vertical merge chains', () {
    final table = _table();
    table.rows[0].cells[1].vMerge = WmlVMerge.restart;
    table.rows[1].cells[1].vMerge = WmlVMerge.cont;
    expect(WordTable.canSplitAt(table, 0), isFalse);
    expect(WordTable.canSplitAt(table, 1), isFalse);
    expect(WordTable.canSplitAt(table, 2), isTrue);
    expect(WordTable.canSplitAt(table, 3), isFalse);
    table.rows[0].gridBefore = 1;
    expect(WordTable.canSplitAt(table, 2), isFalse);
  });

  test('copy and styled blank preserve a two-row heading geometry', () {
    final table = _table();
    table.rows[0]
      ..repeatHeader = true
      ..height = 30
      ..heightIsExact = true;
    table.rows[1].repeatHeader = true;
    final original = table.rows.first.cells.first
      ..vMerge = WmlVMerge.restart
      ..fillColor = 'F0E0D0';
    table.rows[1].cells.first.vMerge = WmlVMerge.cont;
    final run = WmlRun(text: 'Heading', properties: WmlRunProps(bold: true));
    (original.blocks.single as WmlParagraph).inlines = [run];
    final copy = WordTable.splitHeadings(table, 2, WordTableSplitHeading.copy)!;
    final styled = WordTable.splitHeadings(
      table,
      2,
      WordTableSplitHeading.styledBlank,
    )!;
    final blank = WordTable.splitHeadings(
      table,
      2,
      WordTableSplitHeading.blank,
    )!;
    for (final heading in [copy, styled]) {
      expect(heading, hasLength(2));
      expect(heading.map((row) => row.cells.first.vMerge), [
        WmlVMerge.restart,
        WmlVMerge.cont,
      ]);
      expect(heading.map((row) => row.repeatHeader), everyElement(isTrue));
      expect(heading.first, isNot(same(table.rows.first)));
      final cell = heading.first.cells.first;
      expect(cell, isNot(same(original)));
      expect(cell.fillColor, 'F0E0D0');
      expect(heading.first.exactHeight, 30);
      final newRun =
          (cell.blocks.single as WmlParagraph).inlines.single as WmlRun;
      expect(newRun, isNot(same(run)));
      expect(newRun.properties.bold, isTrue);
      expect(newRun.text, identical(heading, copy) ? 'Heading' : '');
    }
    expect(blank.single.repeatHeader, isTrue);
    expect(blank.single.cells.map((cell) => cell.width), [72, 108]);
    expect(blank.single.cells.first.fillColor, isNull);
    expect(table.rows.length, 3);
    expect(run.text, 'Heading');
  });

  test('heading choices avoid copying protected content or partial merges', () {
    final table = _table();
    table.rows.first.repeatHeader = true;
    final cell = table.rows.first.cells.first;
    cell
      ..vMerge = WmlVMerge.restart
      ..blocks = [
        WmlParagraph(
          inlines: [WmlRun(text: 'Formula', fieldInstruction: 'SUM(ABOVE)')],
        ),
      ];
    table.rows[1].cells.first.vMerge = WmlVMerge.cont;
    expect(WordTable.splitHeadingChoices(table, 1), isEmpty);
    expect(WordTable.splitHeadingChoices(table, 2), [
      WordTableSplitHeading.none,
      WordTableSplitHeading.blank,
    ]);
    table.rows[1].repeatHeader = true;
    expect(WordTable.splitHeadingChoices(table, 2), [
      WordTableSplitHeading.none,
      WordTableSplitHeading.styledBlank,
      WordTableSplitHeading.blank,
    ]);
    expect(
      WordTable.splitHeadings(table, 2, WordTableSplitHeading.copy),
      isNull,
    );
    final empty = WordTable.splitHeadings(
      table,
      2,
      WordTableSplitHeading.styledBlank,
    )!.first;
    expect((empty.cells.first.blocks.single as WmlParagraph).text, isEmpty);
    expect((cell.blocks.single as WmlParagraph).text, 'Formula');
    cell.blocks = [
      WmlParagraph(
        properties: WmlParagraphProps(numId: 7),
        inlines: [WmlRun(text: 'Numbered heading')],
      ),
    ];
    expect(
      WordTable.splitHeadingChoices(table, 2),
      isNot(contains(WordTableSplitHeading.copy)),
    );
  });

  test('join requires the same complete grid and native table properties', () {
    final first = _table();
    final second = _table();
    expect(WordTable.canJoin(first, second), isTrue);
    expect(WordTable.canJoin(first, first), isFalse);
    second.grid[1] = 109;
    expect(WordTable.canJoin(first, second), isFalse);
    second.grid[1] = 108;
    second.properties.rightToLeft = true;
    expect(WordTable.canJoin(first, second), isFalse);
    second.properties.rightToLeft = false;
    second.properties.sourcePropertiesXml =
        '<w:tblPr><w:tblCaption/></w:tblPr>';
    expect(WordTable.canJoin(first, second), isFalse);
    second.properties.sourcePropertiesXml = null;
    second.rows.first.cells.first.vMerge = WmlVMerge.cont;
    expect(WordTable.canJoin(first, second), isFalse);
    second.rows.first.cells.first.vMerge = WmlVMerge.none;
    first.properties.floating = true;
    expect(WordTable.canJoin(first, second), isFalse);
    expect(WordTable.canSplitAt(first, 1), isFalse);
  });
}
