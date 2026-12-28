import 'dart:math' as math;
import 'dart:typed_data';

import '../../odf/odf_text.dart';
import '../../slide/model/pml_presentation.dart';
import '../../slide/shapes/preset_paths.dart';
import '../../visual/drawing_line_style.dart';
import '../../xml/xml_writer.dart';
import '../model/sml_workbook.dart';
import '../serial/sheet_shapes.dart';

/// Writes the text boxes, arrows and other shapes of sheets into ODS files.
class OdsShapeWriter {
  OdsShapeWriter({required this.font, required this.addMedia});

  /// The family of letters that have none of their own.
  final String font;

  /// Puts a picture into the file and tells its path.
  final String Function(Uint8List bytes) addMedia;

  final _styles = <String, String>{};
  final _definitions = <String, String>{};
  final _cells = <SmlWorksheet, Map<(int, int), List<String>>>{};
  final _floating = <SmlWorksheet, List<String>>{};

  /// The cells of [sheet] that shapes begin in.
  Iterable<(int, int)> cells(SmlWorksheet sheet) =>
      _cells[sheet]?.keys ?? const [];

  /// The shapes in a cell, and those on the sheet itself.
  List<String> inCell(SmlWorksheet sheet, int col, int row) =>
      _cells[sheet]?[(col, row)] ?? const [];
  List<String> on(SmlWorksheet sheet) => _floating[sheet] ?? const [];

  /// The styles of the shapes and their texts, for the sheets.
  Iterable<String> get styles => [
    for (final MapEntry(key: look, value: name) in _styles.entries)
      look.replaceFirst('<style:style', '<style:style style:name="$name"'),
  ];

  /// Gradients and arrows, for the common styles.
  Iterable<String> get definitions => _definitions.values;

  /// The place of each of the drawings of a sheet among the [shapes] on it.
  static int orderOfDrawing(List<SheetShape> shapes, int drawing) =>
      drawing + shapes.where((shape) => shape.below <= drawing).length;

  /// Adds the shapes of [sheet].
  void add(SmlWorksheet sheet, List<SheetShape> shapes) {
    for (final (index, shape) in shapes.indexed) {
      final place = shape.placeOn(sheet);
      if (place == null) continue;
      final order = index + shape.below;
      if (shape.moves == SheetShapeMoves.none) {
        _floating
            .putIfAbsent(sheet, () => [])
            .add(_write(sheet, shape, place, (place.left, place.top), order));
      } else {
        final (col, row) = switch (shape) {
          SheetShape(within: null, :final start?) => (start.col, start.row),
          _ => (
            sheet.columnAt(math.max(0, place.left)),
            sheet.rowAt(math.max(0, place.top)),
          ),
        };
        _cells
            .putIfAbsent(sheet, () => {})
            .putIfAbsent((col, row), () => [])
            .add(
              _write(sheet, shape, place, (
                place.left - sheet.columnLeft(col),
                place.top - sheet.rowTop(row),
              ), order),
            );
      }
    }
  }

  static String _inches(double pixels) =>
      '${(pixels / 96).toStringAsFixed(4)}in';

  static String _points(double points) => _inches(points * 96 / 72);

  String _write(
    SmlWorksheet sheet,
    SheetShape placed,
    ({double left, double top, double width, double height}) place,
    (double, double) at,
    int order,
  ) {
    final shape = placed.shape;
    final (x, y) = at;
    final (:left, :top, :width, :height) = place;
    final PmlTransform(:flipH, :flipV) = shape.transform;
    final angle = -shape.transform.rotationDegrees * math.pi / 180;
    final turned = shape.transform.rot % 21600000 != 0;
    final (sin, cos) = (math.sin(angle), math.cos(angle));
    final (cx, cy) = (width / 2, height / 2);
    final w = XmlWriter();
    void start(String name, {bool size = true}) {
      w.writeStartElement(name, prefix: 'draw');
      // For one that is turned, the end would be read as something else.
      if (placed.moves == SheetShapeMoves.andSizes &&
          placed.end != null &&
          !turned) {
        final (:end, start: _) = placed.markersOn(sheet);
        w.writeAttribute(
          'table:end-cell-address',
          '${_sheetName(sheet)}.${SmlCellRef(end.col, end.row).a1}',
        );
        w.writeAttribute('table:end-x', _inches(end.colEmu / 9525));
        w.writeAttribute('table:end-y', _inches(end.rowEmu / 9525));
      }
      w.writeAttribute('draw:z-index', '$order');
      if (shape.name.isNotEmpty) w.writeAttribute('draw:name', shape.name);
      w.writeAttribute('draw:style-name', _graphic(shape, placed.prints));
      if (!size) return;
      w.writeAttribute('svg:width', _inches(width));
      w.writeAttribute('svg:height', _inches(height));
      if (turned) {
        w.writeAttribute(
          'draw:transform',
          'rotate (${angle.toStringAsFixed(6)}) translate '
              '(${_inches(x + cx - cx * cos - cy * sin)} '
              '${_inches(y + cy + cx * sin - cy * cos)})',
        );
      } else {
        w.writeAttribute('svg:x', _inches(x));
        w.writeAttribute('svg:y', _inches(y));
      }
    }

    if (shape.visual?.imageBytes case final bytes?) {
      start('frame');
      w.writeEmptyElement(
        'image',
        prefix: 'draw',
        attributes: {
          'xlink:href': addMedia(Uint8List.fromList(bytes)),
          'xlink:type': 'simple',
          'xlink:show': 'embed',
          'xlink:actuate': 'onLoad',
        },
      );
      w.writeEndElement();
      return w.toXml();
    }
    if (shape.preset == PmlShapePreset.connector) {
      (double, double) end(double dx, double dy) =>
          (x + cx + dx * cos + dy * sin, y + cy - dx * sin + dy * cos);
      final one = end(flipH ? cx : -cx, flipV ? cy : -cy);
      final two = end(flipH ? -cx : cx, flipV ? -cy : cy);
      start('line', size: false);
      w.writeAttribute('svg:x1', _inches(one.$1));
      w.writeAttribute('svg:y1', _inches(one.$2));
      w.writeAttribute('svg:x2', _inches(two.$1));
      w.writeAttribute('svg:y2', _inches(two.$2));
      _writeText(w, shape);
      w.writeEndElement();
      return w.toXml();
    }

    var points = shape.path;
    var (across, down) = (shape.pathWidth ?? 0, shape.pathHeight ?? 0);
    if (PresetPaths.ofShape(shape, width * .75, height * .75) case final own?) {
      points = own;
      (across, down) = ((width * 9525).round(), (height * 9525).round());
    }
    (across, down) = (math.max(1, across), math.max(1, down));
    final free =
        shape.preset != PmlShapePreset.rect &&
        shape.preset != PmlShapePreset.ellipse &&
        points.isNotEmpty;
    final line =
        free &&
        shape.fillColor.isEmpty &&
        shape.gradient == null &&
        !points.any((point) => point.close);
    if (line) {
      // Only these can have arrows at their ends.
      start('path');
      w.writeAttribute('svg:viewBox', '0 0 $across $down');
      w.writeAttribute(
        'svg:d',
        [
          for (final point in points)
            '${point.move ? 'M' : 'L'}'
                '${flipH ? across - point.x : point.x} '
                '${flipV ? down - point.y : point.y}',
        ].join(),
      );
      _writeText(w, shape);
      w.writeEndElement();
      return w.toXml();
    }
    start('custom-shape');
    _writeText(w, shape);
    w.writeEmptyElement(
      'enhanced-geometry',
      prefix: 'draw',
      attributes: {
        if (flipH) 'draw:mirror-horizontal': 'true',
        if (flipV) 'draw:mirror-vertical': 'true',
        if (free) ...{
          'svg:viewBox': '0 0 $across $down',
          'draw:type': 'non-primitive',
          'draw:enhanced-path': _path(points),
        } else ...{
          'svg:viewBox': '0 0 21600 21600',
          ...(shape.preset == PmlShapePreset.ellipse
              ? const {
                  'draw:type': 'ellipse',
                  'draw:text-areas': '3163 3163 18437 18437',
                  'draw:enhanced-path': 'U 10800 10800 10800 10800 0 360 Z N',
                }
              : const {
                  'draw:type': 'rectangle',
                  'draw:enhanced-path':
                      'M 0 0 L 21600 0 21600 21600 0 21600 0 0 Z N',
                }),
        },
      },
    );
    w.writeEndElement();
    return w.toXml();
  }

  static String _path(List<PmlPathPoint> points) {
    final parts = <List<PmlPathPoint>>[];
    for (final point in points) {
      if (point.move || parts.isEmpty) parts.add([]);
      parts.last.add(point);
    }
    // Twice the area, below zero in the other direction.
    double area(List<PmlPathPoint> part) {
      final corners = part.where((point) => !point.close).toList();
      var sum = 0.0;
      for (final (index, a) in corners.indexed) {
        final b = corners[(index + 1) % corners.length];
        sum += a.x.toDouble() * b.y - b.x.toDouble() * a.y;
      }
      return sum;
    }

    final path = StringBuffer();
    double? around;
    for (final part in parts) {
      final own = area(part);
      // One in the other direction is a hole, all others lie on top.
      if (around != null && own * around >= 0) path.write('N ');
      if (around == null || own * around >= 0) around = own;
      for (final point in part) {
        path.write(
          point.close
              ? 'Z '
              : '${point.move ? 'M' : 'L'} ${point.x} ${point.y} ',
        );
      }
    }
    return (path..write('N')).toString();
  }

  static String _sheetName(SmlWorksheet sheet) =>
      RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(sheet.name)
      ? sheet.name
      : "'${sheet.name.replaceAll("'", "''")}'";

  // Looks.

  String _style(String prefix, String family, void Function(XmlWriter w) body) {
    final w = XmlWriter()
      ..writeStartElement('style', prefix: 'style')
      ..writeAttribute('style:family', family);
    body(w);
    w.writeEndElement();
    return _styles.putIfAbsent(w.toXml(), () => '$prefix${_styles.length + 1}');
  }

  static String? _color(String color) =>
      RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(color)
      ? '#${color.toLowerCase()}'
      : null;

  String _graphic(PmlShape shape, bool prints) => _style('gr', 'graphic', (w) {
    final fill = _color(shape.fillColor);
    final gradient = switch (shape.gradient) {
      final gradient? when gradient.stops.isNotEmpty => _gradient(gradient),
      _ => null,
    };
    final stroke = _color(shape.strokeColor);
    final insets = shape.textInsets;
    final align = shape.richText.firstOrNull?.align ?? shape.textAlign;
    w.writeEmptyElement(
      'graphic-properties',
      prefix: 'style',
      attributes: {
        if (shape.visual != null)
          'draw:fill': 'none'
        else if (gradient != null) ...{
          'draw:fill': 'gradient',
          'draw:fill-gradient-name': gradient,
        } else if (fill != null) ...{
          'draw:fill': 'solid',
          'draw:fill-color': fill,
          if (shape.fillOpacity < 1)
            'draw:opacity':
                '${(shape.fillOpacity * 100).clamp(0, 100).round()}%',
        } else
          'draw:fill': 'none',
        if (stroke == null)
          'draw:stroke': 'none'
        else ...{
          if (_dash(shape) case final dash?) ...{
            'draw:stroke': 'dash',
            'draw:stroke-dash': dash,
          } else
            'draw:stroke': 'solid',
          'svg:stroke-width': _points(shape.strokeWidth),
          'svg:stroke-color': stroke,
          for (final (end, side) in [
            (shape.lineStart, 'start'),
            (shape.lineEnd, 'end'),
          ])
            if (end != PmlLineEnd.none) ...{
              'draw:marker-$side': _marker(end),
              'draw:marker-$side-width': _points(
                math.max(3 * shape.strokeWidth, 5),
              ),
              if (end == PmlLineEnd.oval || end == PmlLineEnd.diamond)
                'draw:marker-$side-center': 'true',
            },
        },
        'draw:textarea-vertical-align': switch (shape.displayTextAnchor) {
          PmlTextAnchor.top => 'top',
          PmlTextAnchor.center => 'middle',
          PmlTextAnchor.bottom => 'bottom',
        },
        'draw:textarea-horizontal-align': shape.wrapsText
            ? 'justify'
            : switch (align) {
                PmlTextAlign.center => 'center',
                PmlTextAlign.right => 'right',
                _ => 'left',
              },
        'draw:auto-grow-height': 'false',
        'fo:wrap-option': shape.wrapsText ? 'wrap' : 'no-wrap',
        'fo:padding-top': _points(insets.top),
        'fo:padding-bottom': _points(insets.bottom),
        'fo:padding-left': _points(insets.left),
        'fo:padding-right': _points(insets.right),
        if (!prints) 'style:print-content': 'false',
      },
    );
  });

  /// The style for the dashes of a line.
  String? _dash(PmlShape shape) {
    final dashes = DrawingLineStyle.openDocumentDashes(shape.strokeDashes);
    return dashes == null ? null : _define('Dash', 'stroke-dash', '$dashes/>');
  }

  /// The name of a definition that looks like this.
  String _define(String kind, String element, String look) {
    for (var i = 1; ; i++) {
      final name = '${kind}_20_$i';
      final known = _definitions[name];
      if (known != null && !known.endsWith(' $look')) continue;
      _definitions[name] =
          '<draw:$element draw:name="$name" draw:display-name="$kind $i" $look';
      return name;
    }
  }

  static const _markers = {
    PmlLineEnd.triangle: ('Arrow', '0 0 20 30', 'M10 0l-10 30h20z'),
    PmlLineEnd.arrow: (
      'Open Arrow',
      '0 0 100 100',
      'M50 0l50 85-13 15-28-48v48h-18v-48l-28 48-13-15z',
    ),
    PmlLineEnd.stealth: (
      'Stealth Arrow',
      '0 0 100 100',
      'M50 0l50 100-50-40-50 40z',
    ),
    PmlLineEnd.diamond: ('Diamond', '0 0 100 100', 'M50 0l50 50-50 50-50-50z'),
    PmlLineEnd.oval: (
      'Oval',
      '0 0 100 100',
      'M100 50c0 28-22 50-50 50s-50-22-50-50 22-50 50-50 50 22 50 50z',
    ),
  };

  /// The name of a style, whose spaces have a number.
  static String _named(String name) => name.replaceAll(' ', '_20_');

  String _marker(PmlLineEnd end) {
    final (name, box, path) = _markers[end]!;
    _definitions[name] =
        '<draw:marker draw:name="${_named(name)}" draw:display-name="$name" '
        'svg:viewBox="$box" svg:d="$path"/>';
    return _named(name);
  }

  String _gradient(PmlGradientFill gradient) {
    var stops = [
      for (final stop in gradient.stops)
        (stop.position.clamp(0.0, 1.0), _color(stop.color) ?? '#ffffff'),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    // Round ones go from the edge to the middle.
    if (gradient.radial) {
      stops = [for (final (at, color) in stops.reversed) (1 - at, color)];
    }
    // A color before the first one is that of the border.
    final angle = (90 - gradient.angleDegrees) % 360;
    final look =
        'draw:style="${gradient.radial ? 'radial' : 'linear'}" '
        '${gradient.radial ? 'draw:cx="50%" draw:cy="50%" ' : ''}'
        'draw:start-color="${stops.first.$2}" '
        'draw:end-color="${stops.last.$2}" '
        'draw:start-intensity="100%" draw:end-intensity="100%" '
        'draw:angle="${angle.toStringAsFixed(1)}deg" draw:border="0%">'
        '${[for (final (at, color) in stops) '<loext:gradient-stop svg:offset="${at.toStringAsFixed(4)}" loext:color-type="rgb" loext:color-value="$color"/>'].join()}'
        '</draw:gradient>';
    return _define('Gradient', 'gradient', look);
  }

  // Text.

  void _writeText(XmlWriter w, PmlShape shape) {
    if (shape.text.isEmpty && shape.richText.isEmpty) return;
    final paragraphs = shape.resolvedRichText;
    if (paragraphs.isEmpty) {
      for (final line in shape.text.split('\n')) {
        _writeParagraph(
          w,
          shape,
          PmlTextParagraph(
            runs: [PmlTextRun(text: line)],
            align: shape.textAlign,
            rightToLeft: shape.rightToLeft ?? false,
          ),
        );
      }
    }
    for (final paragraph in paragraphs) {
      _writeParagraph(w, shape, paragraph);
    }
  }

  void _writeParagraph(
    XmlWriter w,
    PmlShape shape,
    PmlTextParagraph paragraph,
  ) {
    String space(double points, double ratio) => _points(
      points > 0
          ? points
          : ratio * (shape.fontSizePt > 0 ? shape.fontSizePt : 11),
    );
    w.writeStartElement('p', prefix: 'text');
    w.writeAttribute(
      'text:style-name',
      _style('P', 'paragraph', (w) {
        w.writeEmptyElement(
          'paragraph-properties',
          prefix: 'style',
          attributes: {
            'fo:text-align': switch (paragraph.align) {
              PmlTextAlign.center => 'center',
              PmlTextAlign.justify => 'justify',
              PmlTextAlign.right => 'right',
              PmlTextAlign.left => 'left',
            },
            'style:writing-mode': paragraph.rightToLeft ? 'rl-tb' : 'lr-tb',
            if (paragraph.marginLeftPt != 0 || paragraph.indentPt != 0) ...{
              'fo:margin-left': _points(paragraph.marginLeftPt),
              'fo:text-indent': _points(paragraph.indentPt),
            },
            'fo:margin-top': space(
              paragraph.spaceBeforePt,
              paragraph.spaceBeforeLineRatio,
            ),
            'fo:margin-bottom': space(
              paragraph.spaceAfterPt,
              paragraph.spaceAfterLineRatio,
            ),
            if (paragraph.lineSpacingPt case final fixed?)
              'fo:line-height': _points(fixed)
            else if (paragraph.lineSpacing != 1)
              'fo:line-height': '${(paragraph.lineSpacing * 100).round()}%',
          },
        );
      }),
    );
    for (final run in paragraph.runs) {
      if (run.text.isEmpty) continue;
      w.writeStartElement('span', prefix: 'text');
      w.writeAttribute('text:style-name', _letters(shape, paragraph, run));
      writeOdfText(w, run.text);
      w.writeEndElement();
    }
    w.writeEndElement();
  }

  String _letters(PmlShape shape, PmlTextParagraph paragraph, PmlTextRun run) =>
      _style('T', 'text', (w) {
        double size() {
          for (final size in [
            run.fontSizePt,
            paragraph.defaultFontSizePt,
            shape.fontSizePt,
          ]) {
            if (size > 0) return size * shape.textScale;
          }
          return 11;
        }

        String first(List<String> choices) =>
            choices.where((choice) => choice.isNotEmpty).firstOrNull ?? '';
        final family = first([
          run.fontFamily,
          paragraph.defaultFontFamily,
          font,
        ]);
        final color = _color(
          first([run.color, paragraph.defaultColor, shape.textColor]),
        );
        w.writeEmptyElement(
          'text-properties',
          prefix: 'style',
          attributes: {
            for (final (prefix, suffix) in const [
              ('fo', ''),
              ('style', '-asian'),
              ('style', '-complex'),
            ]) ...{
              if (family.isNotEmpty) '$prefix:font-family$suffix': family,
              '$prefix:font-size$suffix': '${_number(size())}pt',
              '$prefix:font-weight$suffix': run.bold ? 'bold' : 'normal',
              '$prefix:font-style$suffix': run.italic ? 'italic' : 'normal',
            },
            'fo:color': ?color,
            if (run.underline) ...{
              'style:text-underline-style': 'solid',
              'style:text-underline-width': 'auto',
              'style:text-underline-color': 'font-color',
            },
            if (run.strike) 'style:text-line-through-style': 'solid',
            if (run.baseline != 0)
              'style:text-position': '${(run.baseline * 100).round()}% 67%',
          },
        );
      });

  static String _number(double value) =>
      value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}
