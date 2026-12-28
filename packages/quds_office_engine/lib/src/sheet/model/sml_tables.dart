import '../formula/formula_tables.dart';
import 'sml_analysis.dart';
import 'sml_workbook.dart';

/// Why cells cannot be a table.
enum SmlTableProblem { tooSmall, overlap, merged }

/// What tables need of the workbook around them.
abstract final class SmlTables {
  /// The table that the filter of [sheet] belongs to, if any.
  static SmlTable? filtered(SmlWorksheet sheet) {
    final range = sheet.autoFilter?.range;
    if (range == null) return null;
    for (final table in sheet.tables) {
      if (table.headerRow &&
          table.range.minCol == range.minCol &&
          table.range.minRow == range.minRow &&
          table.range.maxCol == range.maxCol &&
          table.range.maxRow >= range.maxRow) {
        return table;
      }
    }
    return null;
  }

  /// Makes the filter of [table] the one of [sheet], which has only one that
  /// can be changed. Another table keeps its own as it is.
  static void shareFilter(SmlWorksheet sheet, SmlTable table) {
    if (!table.headerRow || identical(filtered(sheet), table)) return;
    if (filtered(sheet) case final other?) {
      other.sharesFilter = false;
      sheet.importedTableFilters.add(sheet.autoFilter!);
    } else if (sheet.autoFilter != null) {
      return;
    }
    final start = table.range.start;
    final own = sheet.importedTableFilters
        .where((filter) => _same(filter.range.start, start))
        .firstOrNull;
    sheet
      ..importedTableFilters.remove(own)
      ..autoFilter = own ?? SmlAutoFilter(range: table.filterRange);
    table.sharesFilter = true;
  }

  static bool _same(SmlCellRef a, SmlCellRef b) =>
      a.col == b.col && a.row == b.row;

  static final _name = RegExp(r'^[\p{L}_\\][\p{L}\p{N}_.\\]*$', unicode: true);
  static final _address = RegExp(
    r'^(?:[a-z]{1,3}\d+|r\d*(?:c\d*)?|c\d*)$',
    caseSensitive: false,
  );

  /// Whether other programs take [name] for a table.
  static bool isName(String name) =>
      name.length <= 255 && _name.hasMatch(name) && !_address.hasMatch(name);

  /// Whether nothing in [book] but [table] is called [name].
  static bool isFreeName(SmlWorkbook book, String name, [SmlTable? table]) =>
      isName(name) && !_names(book, table).contains(name.toLowerCase());

  static Set<String> _names(SmlWorkbook book, [SmlTable? except]) => {
    for (final sheet in book.sheets)
      for (final table in sheet.tables)
        if (!identical(table, except)) table.name.toLowerCase(),
    for (final name in book.definedNames) name.name.toLowerCase(),
  };

  /// [base] with the first number that makes it free, as in `Table1`.
  static String newName(SmlWorkbook book, String base) {
    final taken = _names(book);
    for (var number = 1; ; number++) {
      final name = '$base$number';
      if (isName(name) && !taken.contains(name.toLowerCase())) return name;
    }
  }

  /// Why [range] of [sheet] cannot be that of [table], or of a new one.
  static SmlTableProblem? problem(
    SmlWorksheet sheet,
    SmlRange range, {
    SmlTable? table,
    bool header = true,
    bool totals = false,
  }) {
    if (range.maxRow - range.minRow + 1 <
        1 + (header ? 1 : 0) + (totals ? 1 : 0)) {
      return SmlTableProblem.tooSmall;
    }
    bool meets(SmlRange other) =>
        other.minRow <= range.maxRow &&
        other.maxRow >= range.minRow &&
        other.minCol <= range.maxCol &&
        other.maxCol >= range.minCol;
    if (sheet.tables.any(
      (other) => !identical(other, table) && meets(other.range),
    )) {
      return SmlTableProblem.overlap;
    }
    if (sheet.merges.any(
      (merge) => meets(
        SmlRange(
          SmlCellRef(merge.c0, merge.r0),
          SmlCellRef(merge.c1, merge.r1),
        ),
      ),
    )) {
      return SmlTableProblem.merged;
    }
    return null;
  }

  /// The texts that the header of [table] needs in place of what is there now,
  /// by their columns. Each column has a name of its own, which is no formula.
  static Map<int, String> headerTexts(
    SmlWorksheet sheet,
    SmlTable table,
    String Function(SmlCell cell) shown,
  ) {
    if (!table.headerRow) return const {};
    final range = table.range;
    final texts = <int, String>{};
    final taken = <String>{};
    for (var col = range.minCol; col <= range.maxCol; col++) {
      final cell = sheet.cellOrNull(SmlCellRef(col, range.minRow));
      final value = cell?.value;
      final index = col - range.minCol;
      final text = cell == null || value == null
          ? ''
          : value is String
          ? value
          : shown(cell);
      final saved = table.columnNames.elementAtOrNull(index) ?? '';
      var name = text.trim().isNotEmpty
          ? text
          : saved.isNotEmpty
          ? saved
          : 'Column${index + 1}';
      if (!taken.add(name.toLowerCase())) {
        var number = 2;
        while (!taken.add('$name$number'.toLowerCase())) {
          number++;
        }
        name = '$name$number';
      }
      if (name != value || cell?.formula != null) texts[col] = name;
    }
    return texts;
  }

  static void setHeader(
    SmlWorksheet sheet,
    SmlTable table,
    int col,
    String to,
  ) {
    sheet.cell(SmlCellRef(col, table.range.minRow))
      ..formula = null
      ..type = SmlCellType.string
      ..value = to;
  }

  /// Formulas of [sheet] with their tables called [names] from now on.
  static void renameIn(SmlWorksheet sheet, Map<String, String> names) {
    if (names.isEmpty) return;
    String next(String formula) => FormulaTables.rename(formula, names);
    for (final cell in sheet.allCells) {
      final formula = cell.formula;
      if (formula == null) continue;
      final renamed = next(formula);
      if (renamed != formula) cell.moveFormula(renamed);
    }
    for (final SmlDataValidation rule in sheet.activeValidations) {
      rule
        ..formula1 = next(rule.formula1)
        ..formula2 = next(rule.formula2);
    }
    for (final rule in sheet.conditionalFormats) {
      rule
        ..formula = next(rule.formula)
        ..formula2 = next(rule.formula2);
    }
    for (final pivot in sheet.pivots) {
      final name = names[pivot.sourceName?.toLowerCase()];
      if (name != null) pivot.sourceName = name;
    }
  }
}
