import 'dart:math' as math;

/// The outline of an old shape (VML), whose path can have formulas and values
/// to adjust, as paths of today's drawings.
final class WordVmlPath {
  /// Reads [path] in a space of [width] by [height] units that begins at
  /// [left] and [top]. [aspect] is the width of the shape by its height.
  ///
  /// Throws a [FormatException] for what has no counterpart.
  WordVmlPath(
    this.path, {
    required this.left,
    required this.top,
    required double width,
    required double height,
    required this.formulas,
    required this.adjustments,
    (double, double)? limit,
    double aspect = 1,
  }) : _width = width,
       _height = height,
       _limit = limit,
       // A path with a limit is not stretched: what lies beyond it is moved.
       width = limit != null && aspect * height > width
           ? aspect * height
           : width,
       height = limit != null && aspect * height < width
           ? width / aspect
           : height;

  final String path;
  final double left;
  final double top;

  /// The size of the space in which the path is drawn.
  final double width;
  final double height;
  final double _width;
  final double _height;
  final (double, double)? _limit;
  final List<String> formulas;
  final List<double> adjustments;

  final _known = <int, double>{};
  final _out = StringBuffer();
  final _segments = StringBuffer();
  var _commands = 0;
  var _x = 0.0;
  var _y = 0.0;
  var _filled = true;
  var _stroked = true;

  /// `a:path` elements, or an empty text if nothing is drawn.
  String toDrawing() {
    for (final match in RegExp(r'([a-z]+)([^a-z]*)').allMatches(_split(path))) {
      _draw(match[1]!, _values(match[2]!));
    }
    _end();
    return '$_out';
  }

  /// The numbers in [text], in the space of the path.
  List<double> rect(String text) {
    final values = _values(text.split(';').first);
    if (values.length != 4) throw const FormatException('VML text rectangle.');
    return [
      _across(values[0]),
      _down(values[1]),
      _across(values[2]),
      _down(values[3]),
    ];
  }

  /// [path] with a blank between commands that follow one another.
  static String _split(String path) => path.toLowerCase().replaceAllMapped(
    RegExp('n[fs]|a[eltr]|w[ar]|q[xyb]|h[a-i]|[a-z]'),
    (match) => ' ${match[0]} ',
  );

  List<double> _values(String text) {
    final clean = text
        .trim()
        .replaceAll(RegExp(r'\s*,\s*'), ',')
        .replaceAllMapped(
          RegExp(r'([0-9])\s*([-@#])'),
          (match) => '${match[1]},${match[2]}',
        )
        .replaceAll(RegExp(r'\s+'), ',');
    if (clean.isEmpty) return [];
    if (clean.length > 1000000) throw const FormatException('VML path.');
    return [
      for (final part in clean.split(',')) part.isEmpty ? 0 : _value(part),
    ];
  }

  double _value(String text) {
    if (text.startsWith('@')) {
      return _formula(int.tryParse(text.substring(1)) ?? -1);
    }
    if (text.startsWith('#')) {
      final index = int.tryParse(text.substring(1)) ?? -1;
      return index < 0 || index >= adjustments.length ? 0 : adjustments[index];
    }
    final result =
        double.tryParse(text) ??
        switch (text) {
          'width' => _width,
          'height' => _height,
          'xcenter' => left + _width / 2,
          'ycenter' => top + _height / 2,
          'xlimo' => _limit?.$1,
          'ylimo' => _limit?.$2,
          'hasstroke' || 'hasfill' => 1.0,
          _ => null,
        };
    if (result == null || !result.isFinite) {
      throw const FormatException('VML value.');
    }
    return result;
  }

  double _formula(int index) {
    if (index < 0 || index >= formulas.length) {
      throw const FormatException('VML formula.');
    }
    final known = _known[index];
    if (known != null) return known;
    // A formula that needs itself never gets a value.
    _known[index] = double.nan;
    final parts = formulas[index].trim().split(RegExp(r'\s+'));
    double at(int place) => place < parts.length ? _value(parts[place]) : 0;
    final a = at(1), b = at(2), c = at(3);
    const unit = math.pi / 180 / 65536;
    final result = switch (parts.first) {
      'val' => a,
      'sum' => a + b - c,
      'prod' => c == 0 ? 0.0 : a * b / c,
      'mid' => (a + b) / 2,
      'abs' => a.abs(),
      'min' => math.min(a, b),
      'max' => math.max(a, b),
      'if' => a > 0 ? b : c,
      'mod' => math.sqrt(a * a + b * b + c * c),
      'atan2' => math.atan2(b, a) / unit,
      'sin' => a * math.sin(b * unit),
      'cos' => a * math.cos(b * unit),
      'cosatan2' => a * math.cos(math.atan2(c, b)),
      'sinatan2' => a * math.sin(math.atan2(c, b)),
      'sqrt' => math.sqrt(math.max(0, a)),
      'sumangle' => a + (b - c) * 65536,
      'ellipse' =>
        b == 0 ? 0.0 : c * math.sqrt(math.max(0, 1 - (a / b) * (a / b))),
      'tan' => a * math.tan(b * unit),
      _ => double.nan,
    };
    if (!result.isFinite) throw const FormatException('VML formula.');
    return _known[index] = result;
  }

  double _across(double x) => _moved(x, _limit?.$1, width - _width) - left;

  double _down(double y) => _moved(y, _limit?.$2, height - _height) - top;

  static double _moved(double value, double? limit, double more) =>
      limit == null || value < limit
      ? value
      : value > limit
      ? value + more
      : value + more / 2;

  void _draw(String command, List<double> values) {
    if ((_commands += 1 + values.length) > 200000) {
      throw const FormatException('VML path.');
    }
    List<List<double>> groups(int size) {
      final all = [...values];
      while (all.isEmpty || all.length % size != 0) {
        all.add(0);
      }
      return [
        for (var at = 0; at < all.length; at += size)
          all.sublist(at, at + size),
      ];
    }

    switch (command) {
      case 'm' || 't':
        final relative = command == 't';
        for (final (index, [x, y]) in groups(2).indexed) {
          final (toX, toY) = relative ? (_x + x, _y + y) : (x, y);
          index == 0 ? _move(toX, toY) : _line(toX, toY);
        }
      case 'l':
        for (final [x, y] in groups(2)) {
          _line(x, y);
        }
      case 'r':
        for (final [x, y] in groups(2)) {
          _line(_x + x, _y + y);
        }
      case 'c':
        for (final [a, b, c, d, x, y] in groups(6)) {
          _curve(a, b, c, d, x, y);
        }
      case 'v':
        for (final [a, b, c, d, x, y] in groups(6)) {
          _curve(_x + a, _y + b, _x + c, _y + d, _x + x, _y + y);
        }
      case 'qx' || 'qy':
        var level = command == 'qx';
        for (final [x, y] in groups(2)) {
          const k = .5522847498;
          final (fromX, fromY) = (_x, _y);
          level
              ? _curve(
                  fromX + k * (x - fromX),
                  fromY,
                  x,
                  y - k * (y - fromY),
                  x,
                  y,
                )
              : _curve(
                  fromX,
                  fromY + k * (y - fromY),
                  x - k * (x - fromX),
                  y,
                  x,
                  y,
                );
          level = !level;
        }
      case 'qb':
        final points = groups(2);
        for (var i = 0; i + 1 < points.length; i++) {
          final [a, b] = points[i];
          final last = i + 2 == points.length;
          final x = last ? points[i + 1][0] : (a + points[i + 1][0]) / 2;
          final y = last ? points[i + 1][1] : (b + points[i + 1][1]) / 2;
          _curve(
            _x + (a - _x) * 2 / 3,
            _y + (b - _y) * 2 / 3,
            x + (a - x) * 2 / 3,
            y + (b - y) * 2 / 3,
            x,
            y,
          );
        }
      case 'ae' || 'al':
        for (final (index, [x, y, w, h, from, turn]) in groups(6).indexed) {
          // Which way a part of it goes differs between programs.
          if (turn.abs() < 359.9 * 65536) {
            throw const FormatException('Part of a VML ellipse.');
          }
          final start = from * math.pi / 180 / 65536;
          _arc(
            (x, y, w, h),
            start,
            turn < 0 ? -2 * math.pi : 2 * math.pi,
            move: command == 'al' && index == 0,
          );
        }
      case 'at' || 'ar' || 'wa' || 'wr':
        for (final (index, [l, t, r, b, x1, y1, x2, y2]) in groups(8).indexed) {
          final (x, y) = ((l + r) / 2, (t + b) / 2);
          final (w, h) = ((r - l).abs() / 2, (b - t).abs() / 2);
          if (w == 0 || h == 0) continue;
          final from = math.atan2((y1 - y) / h, (x1 - x) / w);
          final to = math.atan2((y2 - y) / h, (x2 - x) / w);
          final clockwise = command.startsWith('w');
          var turn = (to - from) % (2 * math.pi);
          if (!clockwise) turn -= 2 * math.pi;
          if (turn.abs() < 1e-9) turn = clockwise ? 2 * math.pi : -2 * math.pi;
          _arc(
            (x, y, w, h),
            from,
            turn,
            move: command.endsWith('r') && index == 0,
          );
        }
      case 'x':
        if (_segments.isNotEmpty) _segments.write('<a:close/>');
      case 'nf':
        _filled = false;
      case 'ns':
        _stroked = false;
      case 'e':
        _end();
      default:
        // The others (h…) only say how a selected shape is lit up.
        if (!command.startsWith('h')) {
          throw const FormatException('VML path command.');
        }
    }
  }

  void _end() {
    if (_segments.isNotEmpty) {
      _out.write(
        '<a:path w="${width.round()}" h="${height.round()}"'
        '${_filled ? '' : ' fill="none"'}${_stroked ? '' : ' stroke="0"'}>'
        '$_segments</a:path>',
      );
    }
    _segments.clear();
    _filled = _stroked = true;
  }

  String _point(double x, double y) {
    final (toX, toY) = (_across(x), _down(y));
    if (toX.abs() > 0x7fffffff || toY.abs() > 0x7fffffff) {
      throw const FormatException('VML path.');
    }
    return '<a:pt x="${toX.round()}" y="${toY.round()}"/>';
  }

  void _move(double x, double y) {
    _segments.write('<a:moveTo>${_point(x, y)}</a:moveTo>');
    _x = x;
    _y = y;
  }

  void _line(double x, double y) {
    if (_segments.isEmpty) return _move(x, y);
    _segments.write('<a:lnTo>${_point(x, y)}</a:lnTo>');
    _x = x;
    _y = y;
  }

  void _curve(double a, double b, double c, double d, double x, double y) {
    if (_segments.isEmpty) _move(_x, _y);
    _segments.write(
      '<a:cubicBezTo>${_point(a, b)}${_point(c, d)}${_point(x, y)}'
      '</a:cubicBezTo>',
    );
    _x = x;
    _y = y;
  }

  void _arc(
    (double, double, double, double) ellipse,
    double from,
    double turn, {
    required bool move,
  }) {
    final (x, y, w, h) = ellipse;
    final pieces = math.max(1, (turn.abs() / (math.pi / 2) - 1e-6).ceil());
    final step = turn / pieces;
    final k = 4 / 3 * math.tan(step / 4);
    final (startX, startY) = (x + w * math.cos(from), y + h * math.sin(from));
    move ? _move(startX, startY) : _line(startX, startY);
    for (var i = 0; i < pieces; i++) {
      final (a, b) = (from + step * i, from + step * (i + 1));
      _curve(
        x + w * (math.cos(a) - k * math.sin(a)),
        y + h * (math.sin(a) + k * math.cos(a)),
        x + w * (math.cos(b) + k * math.sin(b)),
        y + h * (math.sin(b) - k * math.cos(b)),
        x + w * math.cos(b),
        y + h * math.sin(b),
      );
    }
  }
}
