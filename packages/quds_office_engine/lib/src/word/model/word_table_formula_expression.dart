part of 'word_table_formulas.dart';

class _FormulaInstruction {
  const _FormulaInstruction(this.expression, this.picture);

  final String expression;
  final String? picture;

  static final _instruction = RegExp(
    r'^=([^\\]+?)(?:\s*\\#\s*(?:"([^"]+)"|(\S+)))?(?:\s*\\\*\s+MERGEFORMAT)?$',
    caseSensitive: false,
  );
  static final _picture = RegExp(r'^(?:0|#,##0)(?:\.0{1,8}#{0,8})?%?$');

  static _FormulaInstruction? parse(String source) {
    if (source.length > 2048) return null;
    final match = _instruction.firstMatch(source.trim());
    if (match == null) return null;
    final picture = match[2] ?? match[3];
    if (picture != null && !_picture.hasMatch(picture)) return null;
    return _FormulaInstruction(match[1]!.trim().toUpperCase(), picture);
  }
}

/// Parses scalar arithmetic. Aggregate arguments also accept native grid
/// ranges and relative directions, which can yield several numeric values.
class _FormulaExpression {
  _FormulaExpression(this.calculation, this.position, this.source);

  final _Calculation calculation;
  final (int, int) position;
  final String source;
  static final _token = RegExp(
    r'\s*(?:[0-9]+(?:\.[0-9]*)?(?:E[+-]?[0-9]+)?|\.[0-9]+(?:E[+-]?[0-9]+)?|[A-Z]+[0-9]*|<=|>=|<>|[-+*/^%=<>():,;])',
  );
  static const _directions = {'ABOVE', 'BELOW', 'LEFT', 'RIGHT'};
  static const _functions = {
    'SUM',
    'COUNT',
    'AVERAGE',
    'MIN',
    'MAX',
    'PRODUCT',
  };

  static const _comparisons = {'=', '<>', '<', '<=', '>', '>='};

  final _tokens = <String>[];
  var _index = 0;
  var _evaluating = true;

  String get _current => _index < _tokens.length ? _tokens[_index] : '';
  String get _next => _index + 1 < _tokens.length ? _tokens[_index + 1] : '';

  double parse() {
    var offset = 0;
    while (offset < source.length) {
      final match = _token.matchAsPrefix(source, offset);
      if (match == null) throw const FormatException('Invalid formula token');
      _tokens.add(match[0]!.trim());
      offset = match.end;
    }
    final result = _comparison();
    if (_index != _tokens.length) {
      throw const FormatException('Unexpected formula token');
    }
    return result;
  }

  double _comparison() {
    final left = _sum();
    final op = _current;
    if (!_comparisons.contains(op)) return left;
    _index++;
    final right = _sum();
    if (!left.isFinite || !right.isFinite) return double.nan;
    final result = switch (op) {
      '=' => left == right,
      '<>' => left != right,
      '<' => left < right,
      '<=' => left <= right,
      '>' => left > right,
      _ => left >= right,
    };
    return result ? 1 : 0;
  }

  double _sum() {
    var value = _product();
    while (_current == '+' || _current == '-') {
      final op = _current;
      _index++;
      final right = _product();
      value = op == '+' ? value + right : value - right;
    }
    return value;
  }

  double _product() {
    var value = _unary();
    while (_current == '*' || _current == '/') {
      final op = _current;
      _index++;
      final right = _unary();
      value = !value.isFinite || !right.isFinite
          ? double.nan
          : op == '*'
          ? value * right
          : right == 0
          ? double.nan
          : value / right;
    }
    return value;
  }

  double _unary() {
    var sign = 1;
    while (_current == '+' || _current == '-') {
      if (_current == '-') sign = -sign;
      _index++;
    }
    return sign * _power();
  }

  double _power() {
    var base = _primary();
    if (_take('%')) base /= 100;
    if (!_take('^')) return base;
    if (calculation._expressionDepth >= 64) {
      throw const FormatException('Formula is too deeply nested');
    }
    calculation._expressionDepth++;
    try {
      final exponent = _unary();
      return base.isFinite && exponent.isFinite
          ? math.pow(base, exponent).toDouble()
          : double.nan;
    } finally {
      calculation._expressionDepth--;
    }
  }

  double _primary() {
    if (calculation._expressionDepth >= 64) {
      throw const FormatException('Formula is too deeply nested');
    }
    calculation._expressionDepth++;
    try {
      if (_take('(')) {
        final value = _comparison();
        _expect(')');
        return value;
      }
      final token = _current;
      if (token.isEmpty) throw const FormatException('Missing formula value');
      _index++;
      if (_Calculation._number(token) case final number?) return number;
      if (token == 'TRUE' || token == 'FALSE') {
        if (_take('(')) _expect(')');
        return token == 'TRUE' ? 1 : 0;
      }
      if (token == 'IF') return _conditional();
      if (_functions.contains(token)) return _aggregate(token);
      final coordinate = calculation._cell(token);
      if (coordinate != null) {
        return _evaluating
            ? calculation.referenceValue(coordinate) ?? double.nan
            : 0;
      }
      throw const FormatException('Unsupported formula value');
    } finally {
      calculation._expressionDepth--;
    }
  }

  double _conditional() {
    _expect('(');
    final condition = _comparison();
    if (!_separator()) throw const FormatException('Expected an IF argument');
    final valid = condition.isFinite;
    final whenTrue = _branch(valid && condition != 0);
    if (!_separator()) throw const FormatException('Expected an IF argument');
    final whenFalse = _branch(valid && condition == 0);
    _expect(')');
    if (!valid) return double.nan;
    return condition != 0 ? whenTrue : whenFalse;
  }

  double _branch(bool active) {
    final before = _evaluating;
    _evaluating = before && active;
    try {
      // Parse both branches while skipping reference evaluation in the
      // inactive branch, including cycles and expensive aggregate ranges.
      return _comparison();
    } finally {
      _evaluating = before;
    }
  }

  bool _separator() => _take(',') || _take(';');

  double _aggregate(String name) {
    _expect('(');
    final values = <double>[];
    do {
      final token = _current;
      if (_directions.contains(token) ||
          _next == ':' ||
          (calculation._cell(token) != null &&
              (_next == ',' || _next == ';' || _next == ')'))) {
        _index++;
        final argument = _take(':') ? '$token:${_currentAndAdvance()}' : token;
        final cells = calculation._cells(argument, position);
        if (cells == null) throw const FormatException('Invalid formula range');
        if (!_evaluating) continue;
        for (final coordinate in cells) {
          if (calculation.value(coordinate) case final number?) {
            // Drain the syntax of the rest of the expression even if this
            // range contains an error or exhausts the reference budget.
            values.add(number);
            if (!number.isFinite) break;
          }
        }
      } else {
        values.add(_comparison());
      }
    } while (_separator());
    _expect(')');
    if (values.any((value) => !value.isFinite)) return double.nan;
    final total = values.fold(0.0, (sum, value) => sum + value);
    return switch (name) {
      'SUM' => total,
      'COUNT' => values.length.toDouble(),
      _ when values.isEmpty => double.nan,
      'AVERAGE' => total / values.length,
      'MIN' => values.reduce(math.min),
      'MAX' => values.reduce(math.max),
      _ => values.fold<double>(1, (a, b) => a * b),
    };
  }

  String _currentAndAdvance() {
    final token = _current;
    if (token.isEmpty) throw const FormatException('Missing formula address');
    _index++;
    return token;
  }

  bool _take(String token) {
    if (_current != token) return false;
    _index++;
    return true;
  }

  void _expect(String token) {
    if (!_take(token)) throw FormatException('Expected $token in formula');
  }
}
