import '../styles/sml_styles.dart';
import 'sml_analysis.dart';
import 'sml_workbook.dart';

/// How the styles of its tables color the cells of a sheet. What a cell has
/// itself comes first.
class SmlTableFormats {
  SmlTableFormats(this.sheet, this.styles)
    : _looks = [
        for (final table in sheet.tables)
          if (table.look(styles?.themeColors ?? const []) case final look?)
            (table, look),
      ];

  final SmlWorksheet sheet;
  final SmlStyleSheet? styles;
  final List<(SmlTable, SmlTableLook)> _looks;

  bool get isEmpty => _looks.isEmpty;

  /// Whether the cell is in a table with a look.
  bool contains(int col, int row) => _tableAt(col, row) != null;

  (SmlTable, SmlTableLook)? _tableAt(int col, int row) {
    for (final entry in _looks) {
      if (entry.$1.range.contains(col, row)) return entry;
    }
    return null;
  }

  /// The `RRGGBB` behind a cell without a color of its own, or empty.
  String fillAt(int col, int row) => switch (_tableAt(col, row)) {
    (final table, final look) => table.cellLook(look, col, row)!.fill,
    null => '',
  };

  /// The color and weight of the text of [cell], or null if the table changes
  /// nothing about it.
  ({String color, bool bold})? textOf(SmlCell cell) {
    if (_tableAt(cell.ref.col, cell.ref.row) case (final table, final look)) {
      final format = table.cellLook(look, cell.ref.col, cell.ref.row)!;
      final own = cell.fontRgb.toUpperCase();
      // Files give the color of plain text to cells that have none.
      final plain =
          own.isEmpty || own == '000000' && !cell.hasExplicitFontColorEdit;
      final color = plain ? format.text : '';
      if (color.isEmpty && !format.bold) return null;
      return (color: color, bold: format.bold || cell.fontBold);
    }
    return null;
  }

  /// The colors of the lines above and below a cell, or empty for none.
  ({String top, String bottom}) linesAt(int col, int row) {
    if (_tableAt(col, row) case (final table, final look)) {
      final range = table.range;
      return (
        top: row == range.minRow ? look.edge : '',
        bottom:
            row == range.maxRow ||
                table.headerRow && row == range.minRow ||
                table.totalsRow && row == range.maxRow - 1
            ? look.edge
            : look.line,
      );
    }
    return (top: '', bottom: '');
  }
}
