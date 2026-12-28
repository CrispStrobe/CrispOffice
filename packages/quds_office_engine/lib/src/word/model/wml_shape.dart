import 'dart:math' as math;

import '../../slide/model/pml_presentation.dart';
import '../../slide/shapes/preset_paths.dart';
import 'wml_document.dart';

/// How a frame of a file looks when it is a shape: an ellipse, an arrow, a
/// line, or a box with colors of the theme.
final class WmlShape {
  WmlShape({
    required this.properties,
    required this.look,
    this.preset = 'rect',
    this.styleXml,
    this.connector = false,
    this.fill,
    this.stroke,
    this.textColor,
    this.name,
    this.description,
  });

  /// The same shape with its [properties] for another document.
  WmlShape withProperties(WmlOpaqueBlock properties) => WmlShape(
    properties: properties,
    look: look,
    preset: preset,
    styleXml: styleXml,
    connector: connector,
    fill: fill,
    stroke: stroke,
    textColor: textColor,
    name: name,
    description: description,
  );

  /// `wps:spPr` of the file with the pictures that it names. It is saved
  /// again, as far as the frame did not get other colors.
  final WmlOpaqueBlock properties;

  /// `wps:style`, the colors and lines of the theme that it has.
  final String? styleXml;

  /// Whether the file calls it a line between other shapes.
  final bool connector;

  /// The name of its form in the file, empty for a free one.
  final String preset;

  /// The adjustments of [preset], also of those that [look] has only as an
  /// outline.
  late final Map<String, int> guides = look.guides.isNotEmpty
      ? look.guides
      : {
          for (final match in _guide.allMatches(properties.xml))
            match[1]!: int.parse(match[2]!),
        };

  static final _guide = RegExp(
    r'<\w+:gd\b[^>]*\bname="(\w+)"[^>]*\bfmla="val (-?\d+)"',
  );

  /// What is seen of it, without its text and its place.
  final PmlShape look;

  /// The colors in the file, or null for none.
  final String? fill, stroke;

  /// The color of text that has none of its own, if it is not black.
  final String? textColor;

  /// What the file calls it, and what it says for those who can't see it.
  final String? name, description;

  /// Whether [look] says no more than a frame does.
  late final bool isPlain =
      look.preset == PmlShapePreset.rect &&
      look.gradient == null &&
      look.fillOpacity == 1 &&
      look.transform.rot % 21600000 == 0;

  /// The space that the form leaves free around the text of a place with this
  /// size.
  ({double left, double top, double right, double bottom}) textSpace(
    double width,
    double height,
  ) => textSpaceOf(preset, guides, width, height);

  /// That space for a form with the name [preset] and the adjustments [guides].
  static ({double left, double top, double right, double bottom}) textSpaceOf(
    String preset,
    Map<String, int> guides,
    double width,
    double height,
  ) {
    ({double left, double top, double right, double bottom}) part(
      double left,
      double top,
      double right,
      double bottom,
    ) => (
      left: left * width,
      top: top * height,
      right: right * width,
      bottom: bottom * height,
    );
    double adjust(String name, double other) =>
        (guides[name]?.toDouble() ?? other) / 100000;
    final side = math.min(width, height);
    // Text goes into the head as far as the shaft is wide.
    (double, double) arrow(double length, double across) {
      final shaft = adjust('adj1', 50000).clamp(0.0, 1.0);
      final head = (side * adjust('adj2', 50000)).clamp(0.0, length);
      return (head * shaft, across * (1 - shaft) / 2);
    }

    switch (preset) {
      case 'ellipse' ||
          'flowChartConnector' ||
          'wedgeEllipseCallout' ||
          'flowChartOr' ||
          'flowChartSummingJunction':
        const edge = .14645;
        return part(edge, edge, edge, edge);
      case 'triangle' || 'flowChartExtract':
        final top = adjust('adj', 50000).clamp(0.0, 1.0);
        return part(top / 2, .5, (1 - top) / 2, 0);
      case 'diamond' || 'flowChartDecision':
        return part(.25, .25, .25, .25);
      case 'star5':
        return part(.309, .382, .309, .236);
      case 'roundRect' || 'flowChartAlternateProcess':
        final edge = side * adjust('adj', 16667).clamp(0.0, .5) * .29289;
        return (left: edge, top: edge, right: edge, bottom: edge);
      case 'rightArrow':
        final (tip, edge) = arrow(width, height);
        return (left: 0, top: edge, right: tip, bottom: edge);
      case 'leftArrow':
        final (tip, edge) = arrow(width, height);
        return (left: tip, top: edge, right: 0, bottom: edge);
      case 'downArrow':
        final (tip, edge) = arrow(height, width);
        return (left: edge, top: 0, right: edge, bottom: tip);
      case 'upArrow':
        final (tip, edge) = arrow(height, width);
        return (left: edge, top: tip, right: edge, bottom: 0);
      case 'homePlate':
        final head = side * adjust('adj', 50000).clamp(0.0, 1.0);
        return (left: 0, top: 0, right: head / 2, bottom: 0);
      default:
        return (left: 0, top: 0, right: 0, bottom: 0);
    }
  }

  /// The outline of [shape] at a place of a page, as polygons, or nothing for
  /// a line.
  static List<List<(double, double)>> outline(
    PmlShape shape,
    double x,
    double y,
    double width,
    double height,
  ) {
    if (shape.preset == PmlShapePreset.connector) return const [];
    final parts = <List<(double, double)>>[[]];
    final path = shape.preset == PmlShapePreset.freeform
        ? shape.path
        : PresetPaths.ofShape(shape, width, height);
    if (shape.preset == PmlShapePreset.ellipse) {
      const steps = 72;
      for (var i = 0; i < steps; i++) {
        final angle = 2 * math.pi * i / steps;
        parts.last.add((
          width / 2 * (1 + math.cos(angle)),
          height / 2 * (1 + math.sin(angle)),
        ));
      }
    } else if (path == null || path.length < 3) {
      parts.last.addAll([(0, 0), (width, 0), (width, height), (0, height)]);
    } else {
      final free = shape.preset == PmlShapePreset.freeform;
      final across = free ? shape.pathWidth ?? 0 : 0;
      final down = free ? shape.pathHeight ?? 0 : 0;
      final sx = across > 0 ? width / across : 1 / 12700;
      final sy = down > 0 ? height / down : 1 / 12700;
      for (final point in path) {
        if (point.close) continue;
        if (point.move && parts.last.isNotEmpty) parts.add([]);
        parts.last.add((point.x * sx, point.y * sy));
      }
    }
    final transform = shape.transform;
    final angle = transform.rotationDegrees * math.pi / 180;
    final (sin, cos) = (math.sin(angle), math.cos(angle));
    final (cx, cy) = (width / 2, height / 2);
    (double, double) place((double, double) point) {
      final dx = (point.$1 - cx) * (transform.flipH ? -1 : 1);
      final dy = (point.$2 - cy) * (transform.flipV ? -1 : 1);
      return (x + cx + dx * cos - dy * sin, y + cy + dx * sin + dy * cos);
    }

    return [
      for (final part in parts)
        if (part.length > 2) [for (final point in part) place(point)],
    ];
  }
}
