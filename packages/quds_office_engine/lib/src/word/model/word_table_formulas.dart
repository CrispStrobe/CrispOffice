import 'dart:math' as math;

import '../properties/wml_properties.dart';
import 'wml_document.dart';
import 'word_tree.dart';

/// Native Word table aggregates with cached numeric results.
abstract final class WordTableFormulas {
  static final _known = Expando<bool>();
  static final _function = RegExp(
    r'^(SUM|AVERAGE|MIN|MAX|COUNT|PRODUCT)\s*\(([^()]*)\)$',
  );
  static final _address = RegExp(r'^([A-Z]{1,5})([1-9][0-9]{0,8})$');

  /// The native field in a cell with a single result run.
  static WmlRun? field(WmlTableCell cell) {
    final paragraph = cell.blocks.singleOrNull;
    if (paragraph is! WmlParagraph) return null;
    final run = paragraph.inlines.singleOrNull;
    return run is WmlRun && _code(paragraph, run) != null ? run : null;
  }

  static String? _code(WmlParagraph paragraph, WmlRun run) {
    final props = paragraph.properties;
    final instruction =
        run.fieldInstruction ??
        (props.fieldBegin && props.fieldSeparate && props.fieldEnd
            ? props.fieldInstruction
            : null);
    return instruction != null && isFormula(instruction) ? instruction : null;
  }

  static bool isFormula(String instruction) =>
      instruction.trimLeft().startsWith('=');

  /// Refuses grids with ambiguous coordinates and cells that contain content.
  static bool canEdit(WmlTable table, int row, int column) {
    if (!_isRectangular(table) ||
        row < 0 ||
        row >= table.rows.length ||
        column < 0 ||
        column >= table.rows[row].cells.length) {
      return false;
    }
    final cell = table.rows[row].cells[column];
    if (cell.contentControlWrappers.isNotEmpty) return false;
    final paragraph = cell.blocks.singleOrNull;
    if (paragraph is! WmlParagraph ||
        paragraph.contentControlWrappers.isNotEmpty ||
        paragraph.properties.fieldInstruction != null) {
      return false;
    }
    if (field(cell) case final run?) return !run.fieldLocked;
    return paragraph.inlines.every(
      (inline) =>
          inline is WmlRun &&
          inline.text.isEmpty &&
          inline.inlineVisual == null &&
          inline.fieldInstruction == null &&
          inline.noteRefId == null,
    );
  }

  /// Evaluates a proposed instruction without changing any model fields.
  static String? preview(
    WmlTable table,
    int row,
    int column,
    String instruction,
  ) {
    if (!canEdit(table, row, column)) return null;
    final position = (row, column);
    final value = _Calculation(
      table,
      replacement: (position, instruction),
    ).value(position);
    return _display(value);
  }

  /// Refreshes supported fields before publishing layout or saving. Local
  /// edits can skip the walk when a complete scan found no formula fields.
  static bool refresh(WmlDocument document, {bool onlyKnown = false}) {
    if (onlyKnown && _known[document] != true) return false;
    var found = false;
    var changed = false;
    final revised = {
      for (final revision in document.revisions) revision.targetParagraph,
    };
    final stories = [
      for (final section in document.sections) section.blocks,
      for (final note in [...document.footnotes, ...document.endnotes])
        note.blocks,
    ];
    for (final story in stories) {
      for (final table in WordTree.descendants(story).whereType<WmlTable>()) {
        final fields = [
          for (final (row, record) in table.rows.indexed)
            for (final (column, cell) in record.cells.indexed)
              if (field(cell) case final run?
                  when !run.fieldLocked &&
                      !revised.contains(cell.blocks.single))
                (
                  (row, column),
                  run,
                  _code(cell.blocks.single as WmlParagraph, run)!,
                ),
        ];
        if (fields.isEmpty || !_isRectangular(table)) continue;
        found = true;
        final calculation = _Calculation(table);
        final results = [
          for (final (position, run, code) in fields)
            (run, _display(calculation.result(position, code))),
        ];
        for (final (run, result) in results) {
          if (result == null || result == run.text) continue;
          run.text = result;
          changed = true;
        }
      }
    }
    _known[document] = found;
    return changed;
  }

  static bool _isRectangular(WmlTable table) {
    final width = table.rows.firstOrNull?.cells.length ?? 0;
    return width > 0 &&
        table.rows.every(
          (row) =>
              row.gridBefore == 0 &&
              row.gridAfter == 0 &&
              row.cells.length == width &&
              row.cells.every(
                (cell) => cell.gridSpan == 1 && cell.vMerge == WmlVMerge.none,
              ),
        );
  }

  static String? _display(double? value) {
    if (value == null || !value.isFinite) return null;
    if (value == 0) return '0';
    final result = double.parse(value.toStringAsPrecision(15)).toString();
    return result.endsWith('.0')
        ? result.substring(0, result.length - 2)
        : result;
  }
}

// Non-numeric cells are null. NaN distinguishes errors in evaluated
// dependencies from labels and blanks that an aggregate can skip.
class _Calculation {
  _Calculation(this.table, {this.replacement});

  final WmlTable table;
  final ((int, int), String)? replacement;
  final _values = <(int, int), double?>{};
  final _visiting = <(int, int)>{};
  var _remainingReferences = 100000;

  int get rows => table.rows.length;
  int get columns => table.rows.first.cells.length;

  double? value((int, int) position) {
    if (_values.containsKey(position)) return _values[position];
    if (_visiting.length >= 64 || !_visiting.add(position)) return double.nan;
    final (row, column) = position;
    final cell = table.rows[row].cells[column];
    final run = WordTableFormulas.field(cell);
    final instruction = replacement?.$1 == position
        ? replacement!.$2
        : (run == null || run.fieldLocked
              ? null
              : WordTableFormulas._code(
                  cell.blocks.single as WmlParagraph,
                  run,
                ));
    final double? computed = instruction == null
        ? _plainValue(cell)
        : _evaluate(instruction, position) ??
              (replacement?.$1 == position ? double.nan : _plainValue(cell));
    _visiting.remove(position);
    return _values[position] = computed;
  }

  double? _plainValue(WmlTableCell cell) {
    final paragraph = cell.blocks.singleOrNull;
    return paragraph is WmlParagraph ? _number(paragraph.text.trim()) : null;
  }

  static double? _number(String text) {
    final number = double.tryParse(text);
    return number != null && number.isFinite ? number : null;
  }

  double? result((int, int) position, String instruction) {
    // Unsupported instructions own their native cache, even if it parses as
    // a number when another supported formula refers to the cell.
    final expression = instruction.trim().toUpperCase();
    if (!expression.startsWith('=') || expression.contains('\\')) return null;
    return _evaluate(instruction, position);
  }

  double? _evaluate(String instruction, (int, int) position) {
    final normalized = instruction.trim().toUpperCase();
    if (!normalized.startsWith('=') || normalized.length > 2048) return null;
    final expression = normalized.substring(1).trim();
    if (_number(expression) case final number?) return number;
    if (_cell(expression) case final address?) {
      return value(address) ?? double.nan;
    }
    final match = WordTableFormulas._function.firstMatch(expression);
    if (match == null) return null;
    final numbers = <double>[];
    for (final argument in match[2]!.split(',')) {
      final token = argument.trim();
      if (_number(token) case final number?) {
        numbers.add(number);
        continue;
      }
      final cells = _cells(token, position);
      if (cells == null) return double.nan;
      for (final coordinate in cells) {
        if (_remainingReferences-- <= 0) return double.nan;
        if (value(coordinate) case final number?) {
          if (!number.isFinite) return double.nan;
          numbers.add(number);
        }
      }
    }
    final total = numbers.fold(0.0, (sum, value) => sum + value);
    return switch (match[1]!) {
      'SUM' => total,
      'COUNT' => numbers.length.toDouble(),
      'AVERAGE' => numbers.isEmpty ? double.nan : total / numbers.length,
      'MIN' => numbers.isEmpty ? double.nan : numbers.reduce(math.min),
      'MAX' => numbers.isEmpty ? double.nan : numbers.reduce(math.max),
      'PRODUCT' =>
        numbers.isEmpty
            ? double.nan
            : numbers.fold<double>(1.0, (a, b) => a * b),
      _ => double.nan,
    };
  }

  Iterable<(int, int)>? _cells(String token, (int, int) position) {
    final (row, col) = position;
    switch (token) {
      case 'ABOVE':
        return Iterable.generate(row, (r) => (r, col));
      case 'BELOW':
        return Iterable.generate(rows - row - 1, (r) => (r + row + 1, col));
      case 'LEFT':
        return Iterable.generate(col, (c) => (row, c));
      case 'RIGHT':
        return Iterable.generate(columns - col - 1, (c) => (row, c + col + 1));
    }
    final parts = token.split(':');
    if (parts.length > 2) return null;
    final first = _cell(parts.first.trim());
    final last = _cell(parts.last.trim());
    return first == null || last == null ? null : _rectangle(first, last);
  }

  Iterable<(int, int)> _rectangle((int, int) a, (int, int) b) sync* {
    for (var row = math.min(a.$1, b.$1); row <= math.max(a.$1, b.$1); row++) {
      for (var col = math.min(a.$2, b.$2); col <= math.max(a.$2, b.$2); col++) {
        yield (row, col);
      }
    }
  }

  (int, int)? _cell(String text) {
    final match = WordTableFormulas._address.firstMatch(text);
    if (match == null) return null;
    final row = int.parse(match[2]!) - 1;
    final col =
        match[1]!.codeUnits.fold(0, (value, ch) => value * 26 + ch - 64) - 1;
    return row < rows && col < columns ? (row, col) : null;
  }
}
