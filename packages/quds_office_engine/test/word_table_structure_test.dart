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
