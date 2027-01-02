import 'dart:math' as math;

import '../../xml/namespaces.dart';
import '../../xml/xml_node.dart';
import '../model/pml_presentation.dart';

/// The outline that a file draws itself, in an `a:custGeom`.
typedef CustomPath = ({List<PmlPathPoint> points, int? width, int? height});

/// Reads the outline [geometry] of a shape of this size, or returns null if
/// there is none. Curves become short lines.
CustomPath? readCustomPath(XmlElement geometry, double width, double height) {
  XmlElement? child(XmlElement? parent, String name) =>
      parent?.firstChild(name, namespaceUri: OfficeNamespaces.a);
  final paths = [
    ...?child(
      geometry,
      'pathLst',
    )?.childrenNamed('path', namespaceUri: OfficeNamespaces.a).take(64),
  ];
  if (paths.isEmpty) return null;
  final names = _Guides(width, height)
    ..addAll(child(geometry, 'avLst'))
    ..addAll(child(geometry, 'gdLst'));
  final only = paths.length == 1;
  final result = <PmlPathPoint>[];
  int? pathWidth, pathHeight;
  for (final path in paths) {
    final w = int.tryParse(path.getAttribute('w') ?? '');
    final h = int.tryParse(path.getAttribute('h') ?? '');
    // Several outlines can count in different ways.
    var (sx, sy) = (1.0, 1.0);
    if (only) {
      (pathWidth, pathHeight) = (w, h);
    } else {
      (pathWidth, pathHeight) = (width.round(), height.round());
      if (w != null && w > 0) sx = width / w;
      if (h != null && h > 0) sy = height / h;
    }
    final part = only ? result : <PmlPathPoint>[];
    var (x, y) = (0.0, 0.0);
    var (startX, startY) = (0.0, 0.0);
    void to(double toX, double toY, {bool move = false}) {
      (x, y) = (toX, toY);
      if (move) (startX, startY) = (x, y);
      part.add(PmlPathPoint((x * sx).round(), (y * sy).round(), move: move));
    }

    for (final step in path.childElements) {
      if (result.length + part.length > 20000) return null;
      final points = [
        for (final point in step.childrenNamed(
          'pt',
          namespaceUri: OfficeNamespaces.a,
        ))
          (
            names.valueOf(point.getAttribute('x')),
            names.valueOf(point.getAttribute('y')),
          ),
      ];
      switch (step.localName) {
        case 'close':
          part.add(const PmlPathPoint(0, 0, close: true));
          (x, y) = (startX, startY);
        case 'moveTo' || 'lnTo' when points.isNotEmpty:
          to(points[0].$1, points[0].$2, move: step.localName == 'moveTo');
        case 'cubicBezTo' || 'quadBezTo':
          final cubic = step.localName == 'cubicBezTo';
          final size = cubic ? 3 : 2;
          for (var i = 0; i + size <= points.length; i += size) {
            final (ax, ay) = (x, y);
            final (bx, by) = points[i];
            final (cx, cy) = points[i + 1];
            for (var n = 1; n <= 12; n++) {
              final t = n / 12;
              final u = 1 - t;
              if (cubic) {
                final (dx, dy) = points[i + 2];
                double at(double a, double b, double c, double d) =>
                    u * u * u * a +
                    3 * u * u * t * b +
                    3 * u * t * t * c +
                    t * t * t * d;
                to(at(ax, bx, cx, dx), at(ay, by, cy, dy));
              } else {
                double at(double a, double b, double c) =>
                    u * u * a + 2 * u * t * b + t * t * c;
                to(at(ax, bx, cx), at(ay, by, cy));
              }
            }
          }
        case 'arcTo':
          final rx = names.valueOf(step.getAttribute('wR'));
          final ry = names.valueOf(step.getAttribute('hR'));
          final from = names.valueOf(step.getAttribute('stAng'));
          final sweep = names.valueOf(step.getAttribute('swAng'));
          // Directions are those that are seen, not those of a circle.
          double turn(double angle) {
            final seen = angle * _unit;
            final turned = math.atan2(rx * math.sin(seen), ry * math.cos(seen));
            return turned +
                ((seen - turned) / (2 * math.pi)).roundToDouble() * 2 * math.pi;
          }

          final (start, end) = (turn(from), turn(from + sweep));
          final (cx, cy) = (x - rx * math.cos(start), y - ry * math.sin(start));
          final count = math.max(
            2,
            ((end - start).abs() / (math.pi / 18)).ceil().clamp(0, 720),
          );
          for (var n = 1; n <= count; n++) {
            final angle = start + (end - start) * n / count;
            to(cx + rx * math.cos(angle), cy + ry * math.sin(angle));
          }
      }
    }
    if (!only) {
      result.addAll(
        _partOf(
          part,
          filled: path.getAttribute('fill') != 'none',
          stroked: !const {'0', 'false'}.contains(path.getAttribute('stroke')),
        ),
      );
    }
  }
  return result.length < 2
      ? null
      : (points: result, width: pathWidth, height: pathHeight);
}

/// One of several outlines, so that they can be drawn as one.
List<PmlPathPoint> _partOf(
  List<PmlPathPoint> points, {
  required bool filled,
  required bool stroked,
}) {
  if (!filled && !stroked) return const [];
  final lines = <({List<PmlPathPoint> points, bool closed})>[];
  for (final point in points) {
    if (point.close) {
      if (lines.isEmpty || lines.last.closed) continue;
      lines.last = (points: lines.last.points, closed: true);
    } else if (point.move || lines.isEmpty) {
      lines.add((points: [point], closed: false));
    } else if (lines.last.closed) {
      // After its end, a line goes on where it began.
      lines.add((points: [lines.last.points.first, point], closed: false));
    } else {
      lines.last.points.add(point);
    }
  }
  var area = 0.0;
  for (final line in lines) {
    for (final (index, a) in line.points.indexed) {
      final b = line.points[(index + 1) % line.points.length];
      area += a.x.toDouble() * b.y - b.x.toDouble() * a.y;
    }
  }
  return [
    for (final (:points, :closed) in lines)
      for (final (index, point) in [
        if (!filled) ...[
          // It is only a line. There and back again it has no area.
          ...points,
          if (closed) points.first,
          ...points.reversed.skip(closed ? 0 : 1),
        ] else
          // All go around in the same direction. Otherwise one would be a hole
          // in those below it.
          ...area < 0 ? points.reversed : points,
        if (filled && closed) const PmlPathPoint(0, 0, close: true),
      ].indexed)
        PmlPathPoint(
          point.x,
          point.y,
          move: index == 0,
          close: point.close,
          bare: !stroked,
        ),
  ];
}

const _unit = math.pi / 10800000;

/// Numbers that outlines can use by their name.
class _Guides {
  _Guides(double w, double h) {
    final (small, large) = (math.min(w, h), math.max(w, h));
    _values.addAll({
      'l': 0,
      't': 0,
      'r': w,
      'b': h,
      'w': w,
      'h': h,
      'hc': w / 2,
      'vc': h / 2,
      'ss': small,
      'ls': large,
      'cd2': 10800000,
      'cd4': 5400000,
      'cd8': 2700000,
      '3cd4': 16200000,
      '3cd8': 8100000,
      '5cd8': 13500000,
      '7cd8': 18900000,
      for (final n in const [2, 3, 4, 5, 6, 8, 10, 12, 32]) 'wd$n': w / n,
      for (final n in const [2, 3, 4, 5, 6, 8]) 'hd$n': h / n,
      for (final n in const [2, 4, 6, 8, 16, 32]) 'ssd$n': small / n,
    });
  }

  final _values = <String, double>{};

  double valueOf(String? name) =>
      name == null ? 0 : double.tryParse(name) ?? _values[name] ?? 0;

  void addAll(XmlElement? list) {
    for (final guide in list?.childElements ?? const <XmlElement>[]) {
      final name = guide.getAttribute('name');
      final words = (guide.getAttribute('fmla') ?? '').trim().split(
        RegExp(r'\s+'),
      );
      if (name == null || _values.length > 4096) continue;
      double part(int index) => valueOf(words.elementAtOrNull(index));
      final (x, y, z) = (part(1), part(2), part(3));
      final value = switch (words.first) {
        'val' => x,
        '*/' => z == 0 ? 0.0 : x * y / z,
        '+-' => x + y - z,
        '+/' => z == 0 ? 0.0 : (x + y) / z,
        '?:' => x > 0 ? y : z,
        'abs' => x.abs(),
        'at2' => math.atan2(y, x) / _unit,
        'cat2' => x * math.cos(math.atan2(z, y)),
        'sat2' => x * math.sin(math.atan2(z, y)),
        'cos' => x * math.cos(y * _unit),
        'sin' => x * math.sin(y * _unit),
        'tan' => x * math.tan(y * _unit),
        'max' => math.max(x, y),
        'min' => math.min(x, y),
        'mod' => math.sqrt(x * x + y * y + z * z),
        'pin' => y < x ? x : math.min(y, z),
        'sqrt' => math.sqrt(math.max(0, x)),
        _ => 0.0,
      };
      _values[name] = value.isFinite ? value : 0;
    }
  }
}
