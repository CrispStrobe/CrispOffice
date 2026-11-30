part of 'word_table_formulas.dart';

/// The shared subset of Word fields and LibreOffice Writer's ODF dialect.
abstract final class WordTableOdtFormulas {
  static const namespace = 'http://openoffice.org/2004/writer';

  // Writer's COUNT counts nonempty cells. Word's counts numeric values.
  static const _sharedAggregates = {'SUM', 'AVERAGE', 'MIN', 'MAX', 'PRODUCT'};
  static const _sharedScalars = {'ABS', 'SIGN', 'INT'};
  static final _nonSpace = RegExp(r'\S');
  static final _whiteSpace = RegExp(r'\s');
  static final _reference = RegExp(
    r'<([A-Z]+[1-9][0-9]*(?::[A-Z]+[1-9][0-9]*)?)>',
  );
  static final _range = RegExp(
    r'(?:R[1-9][0-9]*C[1-9][0-9]*|[A-Z]+[1-9][0-9]*)\s*:\s*(?:R[1-9][0-9]*C[1-9][0-9]*|[A-Z]+[1-9][0-9]*)',
  );
  static final _odtToken = RegExp(
    r'\s*(?:[0-9]+(?:\.[0-9]*)?(?:E[+-]?[0-9]+)?|\.[0-9]+(?:E[+-]?[0-9]+)?|[A-Z]+|[-+*/^%()|])',
  );

  static bool _rectangular(WmlTable table) {
    if (table.rows.isEmpty) return false;
    final columns = table.rows.first.cells.length;
    return columns > 0 &&
        WordTable.columnCount(table) == columns &&
        table.rows.every(
          (row) =>
              row.gridBefore == 0 &&
              row.gridAfter == 0 &&
              row.cells.length == columns &&
              row.cells.every(
                (cell) => cell.gridSpan == 1 && cell.vMerge == WmlVMerge.none,
              ),
        );
  }

  /// Translates editable fields with numeric caches, keyed by their cell.
  static Map<WmlTableCell, ({String expression, double cache})> export(
    WmlTable table, {
    WmlFieldNumberSeparators? separators,
  }) {
    // ODT has no matching document-wide separator settings. Preserve the
    // cached result when source-cell values are interpreted as decimal comma.
    if (separators?.decimal == ',' || !_rectangular(table)) return const {};
    final candidates =
        <(int, int), ({String expression, double cache, String code})>{};
    final calculation = _Calculation(table, separators: separators);
    var unlockedFields = 0;
    for (final (row, record) in table.rows.indexed) {
      for (final (column, cell) in record.cells.indexed) {
        final run = WordTableFormulas.field(cell);
        if (run == null || run.fieldLocked) continue;
        unlockedFields++;
        if (run.hyperlink != null ||
            run.inlineVisual != null ||
            run.noteRefId != null ||
            run.commentIds.isNotEmpty) {
          continue;
        }
        final paragraph = cell.blocks.single as WmlParagraph;
        if (paragraph.inlines.length != 1) continue;
        final code = WordTableFormulas._code(paragraph, run)!;
        final parsed = _FormulaInstruction.parse(code);
        final cache = double.tryParse(run.text);
        if (parsed == null ||
            parsed.picture != null ||
            cache == null ||
            !cache.isFinite) {
          continue;
        }
        final expression = _toOdt(parsed.expression, calculation, row, column);
        if (expression == null ||
            calculation.result((row, column), code)?.isFinite != true) {
          continue;
        }
        candidates[(row, column)] = (
          expression: expression,
          cache: cache,
          code: code,
        );
      }
    }
    // Recheck dependencies against the set eligible for active exchange.
    // An omitted field poisons its dependents, even through other formulas.
    final exchange = candidates.length < unlockedFields
        ? _Calculation(
            table,
            separators: separators,
            editableFields: candidates.keys.toSet(),
          )
        : null;
    return {
      for (final MapEntry(key: (row, column), value: candidate)
          in candidates.entries)
        if (exchange == null ||
            exchange.result((row, column), candidate.code)?.isFinite == true)
          table.rows[row].cells[column]: (
            expression: candidate.expression,
            cache: candidate.cache,
          ),
    };
  }

  static String? _toOdt(
    String source,
    _Calculation calculation,
    int row,
    int column,
  ) {
    final syntax = _FormulaSyntax.forExpression(source, calculation.separators);
    final lexer = syntax.lexer;
    final result = <String>[];
    var offset = 0;
    while (offset < source.length) {
      final start = source.indexOf(_nonSpace, offset);
      if (start < 0) break;
      if (_range.matchAsPrefix(source, start) case final range?) {
        final endpoints = range[0]!.replaceAll(_whiteSpace, '').split(':');
        final first = calculation._cell(endpoints.first);
        final last = calculation._cell(endpoints.last);
        if (first == null || last == null) return null;
        result.add('<${_address(first)}:${_address(last)}>');
        offset = range.end;
        continue;
      }
      final match = lexer.matchAsPrefix(source, start);
      if (match == null) return null;
      final token = syntax.normalizeToken(match[0]!);
      offset = match.end;
      if (calculation._cell(token) case final coordinate?) {
        result.add('<${_address(coordinate)}>');
      } else if (_FormulaExpression._wholeBands.contains(token)) {
        // Writer ranges include the current field cell. Split the range on
        // either side of it to keep the ODT calculation free of self-reference.
        final ranges = token == 'R'
            ? [
                if (column > 0) ((row, 0), (row, column - 1)),
                if (column + 1 < calculation.columns)
                  ((row, column + 1), (row, calculation.columns - 1)),
              ]
            : [
                if (row > 0) ((0, column), (row - 1, column)),
                if (row + 1 < calculation.rows)
                  ((row + 1, column), (calculation.rows - 1, column)),
              ];
        if (ranges.isEmpty) return null;
        result.add(ranges.map(_rangeAddress).join(' | '));
      } else if (_FormulaExpression._directions.contains(token)) {
        final range = switch (token) {
          'ABOVE' when row > 0 => ((0, column), (row - 1, column)),
          'BELOW' when row + 1 < calculation.rows => (
            (row + 1, column),
            (calculation.rows - 1, column),
          ),
          'LEFT' when column > 0 => ((row, 0), (row, column - 1)),
          'RIGHT' when column + 1 < calculation.columns => (
            (row, column + 1),
            (row, calculation.columns - 1),
          ),
          _ => null,
        };
        if (range == null) return null;
        result.add(_rangeAddress(range));
      } else if (_sharedAggregates.contains(token)) {
        result.add(token == 'AVERAGE' ? 'MEAN' : token);
      } else if (_sharedScalars.contains(token)) {
        result.add(token);
      } else if (token == ',' || token == ';') {
        result.add('|');
      } else if (!_appendArithmetic(result, token)) {
        return null;
      }
    }
    return result.join(' ');
  }

  /// Decodes the local, numeric subset of Writer's formula dialect.
  static String? importExpression(String expression) {
    if (expression.length > 4096) return null;
    var source = expression.trim().toUpperCase();
    final shorthand = RegExp(
      r'^(SUM|MEAN|MIN|MAX|PRODUCT|ABS|SIGN|INT)\s+([^(]+)$',
    ).firstMatch(source);
    if (shorthand != null &&
        shorthand[2]!.split('|').every((part) {
          final argument = part.trim();
          return _reference.stringMatch(argument) == argument ||
              _Calculation._number(argument) != null;
        })) {
      source = '${shorthand[1]}(${shorthand[2]})';
    }
    final result = <String>[];
    var offset = 0;
    while (offset < source.length) {
      final start = source.indexOf(_nonSpace, offset);
      if (start < 0) break;
      if (_reference.matchAsPrefix(source, start) case final reference?) {
        result.add(reference[1]!);
        offset = reference.end;
        continue;
      }
      final match = _odtToken.matchAsPrefix(source, start);
      if (match == null) return null;
      offset = match.end;
      final token = match[0]!.trim();
      if (token == 'MEAN') {
        result.add('AVERAGE');
      } else if (token == '|') {
        result.add(',');
      } else if (_sharedAggregates.contains(token) ||
          _sharedScalars.contains(token)) {
        result.add(token);
      } else if (!_appendArithmetic(result, _nativeOperators[token] ?? token)) {
        return null;
      }
    }
    final code =
        '=${result.join(' ').replaceAllMapped(RegExp(r'\s*([(),])\s*'), (match) => match[1]!)}';
    return _FormulaInstruction.parse(code) == null ? null : code;
  }

  static const _nativeOperators = {
    'ADD': '+',
    'SUB': '-',
    'MUL': '*',
    'DIV': '/',
    'POW': '^',
    'PHD': '%',
  };
  static final _functionName = RegExp(r'^[A-Z]+$');

  static bool _appendArithmetic(List<String> tokens, String token) {
    final last = tokens.lastOrNull ?? '';
    if (token == '%') {
      // Writer consumes this suffix in the numeric-literal production.
      if (_Calculation._number(last) == null) return false;
    } else if (token == '^') {
      if (!_canPowerBase(tokens, last)) return false;
    } else if (!'+-*/()'.contains(token) &&
        _Calculation._number(token) == null) {
      return false;
    }
    tokens.add(token);
    return true;
  }

  static bool _canPowerBase(List<String> tokens, String last) {
    if (last != ')') {
      return _Calculation._number(last) != null ||
          WordTableFormulas._address.hasMatch(last) ||
          (last.startsWith('<') && !last.contains(':'));
    }
    // Writer accepts a grouped expression before a power. Its prefix
    // functions use a different production unless explicitly grouped.
    var depth = 0;
    for (var i = tokens.length - 1; i >= 0; i--) {
      if (tokens[i] == ')') depth++;
      if (tokens[i] == '(' && --depth == 0) {
        return i == 0 || !_functionName.hasMatch(tokens[i - 1]);
      }
    }
    return false;
  }

  /// Rejects unsupported or malformed active formulas at the import boundary.
  static bool validate(WmlTable table, Iterable<(int, int)> fields) {
    if (fields.isEmpty) return true;
    if (!_rectangular(table)) return false;
    final calculation = _Calculation(table);
    return fields.every((position) {
      final (row, column) = position;
      final cell = table.rows[row].cells[column];
      final run = WordTableFormulas.field(cell);
      if (run == null) return false;
      final code = WordTableFormulas._code(
        cell.blocks.single as WmlParagraph,
        run,
      )!;
      return calculation.result(position, code) != null;
    });
  }

  static String _rangeAddress(((int, int), (int, int)) range) {
    final first = _address(range.$1);
    final last = _address(range.$2);
    return first == last ? '<$first>' : '<$first:$last>';
  }

  static String _address((int, int) position) {
    final (row, column) = position;
    var index = column + 1;
    var letters = '';
    while (index > 0) {
      index--;
      letters = String.fromCharCode(65 + index % 26) + letters;
      index ~/= 26;
    }
    return '$letters${row + 1}';
  }
}
