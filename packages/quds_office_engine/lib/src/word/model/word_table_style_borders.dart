import '../properties/wml_properties.dart';
import 'wml_document.dart';
import 'word_table.dart';

/// Projects the active style onto a rectangular table's physical cell edges.
/// Both layout and ODT export consume this projection independently of DOCX
/// serialization, which continues to carry the original style declarations.
final class WordTableBorderCascade {
  WordTableBorderCascade(this.table);

  final WmlTable table;
  late final int _columns = WordTable.columnCount(table);
  late final bool active =
      table.properties.styleRegionBorders.isNotEmpty &&
      _columns > 0 &&
      table.rows.every(
        (row) =>
            row.gridBefore == 0 &&
            row.gridAfter == 0 &&
            row.cells.length == _columns &&
            row.cells.every(
              (cell) => cell.gridSpan == 1 && cell.vMerge == WmlVMerge.none,
            ),
      );

  late final _regions = [
    for (final (row, record) in table.rows.indexed)
      [
        for (var col = 0; col < record.cells.length; col++)
          WordTable.styleRegions(
            table,
            row,
            col,
            1,
            _columns,
          ).where(table.properties.styleRegionBorders.containsKey).toSet(),
      ],
  ];
  late final _resolved = <(int, int), Map<WmlCellEdge, WmlCellBorder>>{};

  Map<WmlCellEdge, WmlCellBorder> at(int row, int column) {
    if (!active) return const {};
    return _resolved.putIfAbsent((row, column), () {
      final current = _regions[row][column];
      if (current.isEmpty) return const {};
      final cell = table.rows[row].cells[column];
      final rtl = table.properties.rightToLeft;
      final results = <WmlCellEdge, WmlCellBorder>{};
      for (final (edge, flag, dy, dx, outer, inner) in [
        (WmlCellEdge.top, cell.borderTop, -1, 0, 'top', 'insideH'),
        (WmlCellEdge.bottom, cell.borderBottom, 1, 0, 'bottom', 'insideH'),
        (
          WmlCellEdge.left,
          cell.borderLeft,
          0,
          rtl ? 1 : -1,
          rtl ? 'end' : 'start',
          'insideV',
        ),
        (
          WmlCellEdge.right,
          cell.borderRight,
          0,
          rtl ? -1 : 1,
          rtl ? 'start' : 'end',
          'insideV',
        ),
      ]) {
        if (flag != null && cell.borders[edge]?.style != 'none') continue;
        final adjacentRow = row + dy;
        final adjacentColumn = column + dx;
        final adjacent =
            adjacentRow >= 0 &&
                adjacentRow < table.rows.length &&
                adjacentColumn >= 0 &&
                adjacentColumn < _columns
            ? _regions[adjacentRow][adjacentColumn]
            : const <String>{};
        for (final region in current) {
          final declarations = table.properties.styleRegionBorders[region]!;
          final border =
              declarations[adjacent.contains(region) ? inner : outer];
          if (border == null) continue;
          results[edge] = WmlCellBorder(
            style: border.style,
            color: border.color,
            width: border.width,
          );
        }
      }
      return results;
    });
  }

  static bool? visible(WmlCellBorder? styleBorder) => styleBorder == null
      ? null
      : styleBorder.style != 'none' && styleBorder.style != 'nil';
}
