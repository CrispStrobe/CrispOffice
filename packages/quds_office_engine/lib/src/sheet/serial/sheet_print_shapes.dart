import 'dart:math' as math;

import '../../opc/content_types.dart';
import '../../opc/package_part.dart';
import '../../slide/model/pml_presentation.dart';
import '../../slide/shapes/slide_rich_text.dart';
import '../../visual/office_visual.dart';
import '../../xml/namespaces.dart';
import '../../xml/xml_node.dart';
import '../../xml/xml_reader.dart';
import '../model/sml_workbook.dart';

enum SheetPrintShapePreset { rightBrace, line, textRectangle }

typedef SheetPrintTextbox = ({
  String? fill,
  String? stroke,
  double strokeWidth,
  double left,
  double top,
  double right,
  double bottom,
  String family,
  String color,
  bool wrap,
  List<PmlTextParagraph> paragraphs,
});

/// An authored DrawingML shape projected only for worksheet print output.
class SheetPrintShape {
  const SheetPrintShape._({
    required this.preset,
    required this.start,
    required this.end,
    required this.color,
    required this.flipHorizontal,
    required this.flipVertical,
    required this.bend,
    required this.tip,
    this.textbox,
  });

  final SheetPrintShapePreset preset;
  final SmlDrawingMarker start;
  final SmlDrawingMarker end;
  final String color;
  final bool flipHorizontal;
  final bool flipVertical;
  final double bend;
  final double tip;
  final SheetPrintTextbox? textbox;

  static List<SheetPrintShape> read(
    PackagePart? part,
    List<String> themeColors, {
    Map<String, String> themeFonts = const {},
  }) {
    if (part == null ||
        part.contentType != OfficeContentTypes.spreadsheetDrawing ||
        part.length > 1024 * 1024) {
      return const [];
    }
    try {
      final root = XmlDocument.parse(
        part.readText(),
        keepRootChild: (_, child) =>
            child.namespaceUri == OfficeNamespaces.xdr &&
            child.localName == 'twoCellAnchor',
      ).root;
      if (root == null ||
          root.namespaceUri != OfficeNamespaces.xdr ||
          root.localName != 'wsDr') {
        return const [];
      }
      return [
        for (final anchor in root.childElements)
          ?_readAnchor(anchor, themeColors, themeFonts),
      ];
    } on XmlParseException {
      return const [];
    } on FormatException {
      return const [];
    }
  }

  static SheetPrintShape? _readAnchor(
    XmlElement anchor,
    List<String> themeColors,
    Map<String, String> themeFonts,
  ) {
    const xdr = OfficeNamespaces.xdr;
    const a = OfficeNamespaces.a;
    final editAs = anchor.getAttribute('editAs', namespaceUri: '');
    if (editAs != null && editAs != 'twoCell') return null;
    final client = anchor.firstChild('clientData', namespaceUri: xdr);
    final prints = client?.getAttribute('fPrintsWithSheet', namespaceUri: '');
    if (prints == '0' || prints == 'false') return null;
    final start = _marker(anchor, 'from');
    final end = _marker(anchor, 'to');
    if (start == null ||
        end == null ||
        end.col < start.col ||
        end.row < start.row ||
        end.col == start.col && end.colEmu < start.colEmu ||
        end.row == start.row && end.rowEmu < start.rowEmu ||
        end == start) {
      return null;
    }
    final shape =
        anchor.firstChild('sp', namespaceUri: xdr) ??
        anchor.firstChild('cxnSp', namespaceUri: xdr);
    if (shape == null) return null;
    final connector = shape.localName == 'cxnSp';
    final nonVisual = shape
        .firstChild(connector ? 'nvCxnSpPr' : 'nvSpPr', namespaceUri: xdr)
        ?.firstChild('cNvPr', namespaceUri: xdr);
    final hidden = nonVisual?.getAttribute('hidden', namespaceUri: '');
    if (hidden == '1' || hidden == 'true') return null;
    final properties = shape.firstChild('spPr', namespaceUri: xdr);
    if (properties == null) return null;
    final geometry = properties.firstChild('prstGeom', namespaceUri: a);
    final text = shape.firstChild('txBody', namespaceUri: xdr);
    if (!connector &&
        geometry?.getAttribute('prst', namespaceUri: '') == 'rect' &&
        text != null &&
        text.text.trim().isNotEmpty) {
      final textbox = _readTextbox(
        shape,
        properties,
        text,
        themeColors,
        themeFonts,
      );
      if (textbox == null) return null;
      return SheetPrintShape._(
        preset: SheetPrintShapePreset.textRectangle,
        start: start,
        end: end,
        color: '',
        flipHorizontal: false,
        flipVertical: false,
        bend: 0,
        tip: 0,
        textbox: textbox,
      );
    }
    if ((text?.text.trim().isNotEmpty ?? false) ||
        properties.childElements.any(
          (child) =>
              child.namespaceUri != a ||
              !const {'xfrm', 'prstGeom', 'noFill'}.contains(child.localName),
        )) {
      return null;
    }
    final preset = switch (geometry?.getAttribute('prst', namespaceUri: '')) {
      'rightBrace' when !connector => SheetPrintShapePreset.rightBrace,
      'line' when connector => SheetPrintShapePreset.line,
      _ => null,
    };
    if (preset == null) return null;

    // Support the unfilled, solid outline style. Unsupported fill/effect
    // references and explicit line overrides stay in the original drawing.
    final style = shape.firstChild('style', namespaceUri: xdr);
    final outline = style?.firstChild('lnRef', namespaceUri: a);
    if (outline?.getAttribute('idx', namespaceUri: '') != '1' ||
        style
                ?.firstChild('fillRef', namespaceUri: a)
                ?.getAttribute('idx', namespaceUri: '') !=
            '0' ||
        style
                ?.firstChild('effectRef', namespaceUri: a)
                ?.getAttribute('idx', namespaceUri: '') !=
            '0') {
      return null;
    }
    final paint = outline?.childElements.singleOrNull;
    if (paint == null ||
        paint.namespaceUri != a ||
        paint.childElements.isNotEmpty) {
      return null;
    }
    final value = paint.getAttribute('val', namespaceUri: '');
    final color = switch (paint.localName) {
      'schemeClr' when value == 'dk1' => themeColors.firstOrNull ?? '000000',
      'srgbClr' => value,
      _ => null,
    };
    if (color == null || !_rgb.hasMatch(color)) return null;

    final transform = properties.firstChild('xfrm', namespaceUri: a);
    final rotation = transform?.getAttribute('rot', namespaceUri: '');
    if (rotation != null && rotation != '0') return null;
    bool flipped(String axis) {
      final value = transform?.getAttribute(axis, namespaceUri: '');
      return value == '1' || value == 'true';
    }

    var bend = 8333;
    var tip = 50000;
    final adjustments = geometry!.firstChild('avLst', namespaceUri: a);
    if (adjustments != null) {
      for (final child in adjustments.childElements) {
        if (connector || child.namespaceUri != a || child.localName != 'gd') {
          return null;
        }
        final match = _adjustment.firstMatch(
          child.getAttribute('fmla', namespaceUri: '') ?? '',
        );
        final number = int.tryParse(match?.group(1) ?? '');
        if (number == null) return null;
        switch (child.getAttribute('name', namespaceUri: '')) {
          case 'adj1' when number >= 0 && number <= 25000:
            bend = number;
          case 'adj2' when number >= 0 && number <= 100000:
            tip = number;
          default:
            return null;
        }
      }
    }

    return SheetPrintShape._(
      preset: preset,
      start: start,
      end: end,
      color: color,
      flipHorizontal: flipped('flipH'),
      flipVertical: flipped('flipV'),
      bend: bend / 100000,
      tip: tip / 100000,
    );
  }

  static SheetPrintTextbox? _readTextbox(
    XmlElement shape,
    XmlElement properties,
    XmlElement text,
    List<String> themeColors,
    Map<String, String> themeFonts,
  ) {
    const xdr = OfficeNamespaces.xdr;
    const a = OfficeNamespaces.a;
    if (properties.childElements.any(
      (child) =>
          child.namespaceUri != a ||
          !const {
            'xfrm',
            'prstGeom',
            'noFill',
            'solidFill',
            'ln',
          }.contains(child.localName),
    )) {
      return null;
    }
    final transform = properties.firstChild('xfrm', namespaceUri: a);
    if (transform != null &&
        ['rot', 'flipH', 'flipV'].any((name) {
          final value = transform.getAttribute(name, namespaceUri: '');
          return value != null && value != '0' && value != 'false';
        })) {
      return null;
    }
    final body = text.firstChild('bodyPr', namespaceUri: a);
    if (body == null ||
        !const {
          null,
          'horz',
        }.contains(body.getAttribute('vert', namespaceUri: '')) ||
        !const {
          null,
          't',
        }.contains(body.getAttribute('anchor', namespaceUri: '')) ||
        !const {
          null,
          'square',
          'none',
        }.contains(body.getAttribute('wrap', namespaceUri: '')) ||
        body.childElements.any(
          (element) =>
              element.namespaceUri != a || element.localName != 'noAutofit',
        ) ||
        text
                .firstChild('lstStyle', namespaceUri: a)
                ?.childElements
                .isNotEmpty ==
            true) {
      return null;
    }
    double inset(String name, double fallback) {
      final value = int.tryParse(
        body.getAttribute(name, namespaceUri: '') ?? '',
      );
      return value != null && value >= 0 ? value / 12700 : fallback;
    }

    const names = [
      'dk1',
      'lt1',
      'dk2',
      'lt2',
      'accent1',
      'accent2',
      'accent3',
      'accent4',
      'accent5',
      'accent6',
      'hlink',
      'folHlink',
    ];
    final palette = {
      'dk1': '000000',
      'lt1': 'FFFFFF',
      for (
        var index = 0;
        index < names.length && index < themeColors.length;
        index++
      )
        names[index]: themeColors[index],
    };
    final solidFill = properties.firstChild('solidFill', namespaceUri: a);
    final fill = _textboxColor(solidFill?.childElements.singleOrNull, palette);
    if (solidFill != null && fill == null) return null;

    final line = properties.firstChild('ln', namespaceUri: a);
    if (line != null &&
        (!const {
              null,
              'sng',
            }.contains(line.getAttribute('cmpd', namespaceUri: '')) ||
            line.childElements.any(
              (element) =>
                  element.namespaceUri != a ||
                  !const {'noFill', 'solidFill'}.contains(element.localName),
            ))) {
      return null;
    }
    final lineFill = line?.firstChild('solidFill', namespaceUri: a);
    final stroke = _textboxColor(lineFill?.childElements.singleOrNull, palette);
    if (lineFill != null && stroke == null) return null;
    final strokeEmu =
        int.tryParse(line?.getAttribute('w', namespaceUri: '') ?? '') ?? 12700;
    if (strokeEmu < 0 || strokeEmu > 1270000) return null;
    final style = shape.firstChild('style', namespaceUri: xdr);
    String? styleIndex(String name) => style
        ?.firstChild(name, namespaceUri: a)
        ?.getAttribute('idx', namespaceUri: '');
    if (!const {null, '0'}.contains(styleIndex('effectRef')) ||
        (solidFill == null &&
            !const {null, '0'}.contains(styleIndex('fillRef'))) ||
        (line == null && !const {null, '0'}.contains(styleIndex('lnRef')))) {
      return null;
    }
    final font = style?.firstChild('fontRef', namespaceUri: a);
    final paragraphs = parseDrawingmlParagraphs(text, palette);
    if (paragraphs.isEmpty ||
        paragraphs.any(
          (paragraph) =>
              paragraph.definedProperties.isNotEmpty ||
              paragraph.runs.any(
                (run) =>
                    run.underline ||
                    run.strike ||
                    run.baseline != 0 ||
                    (run.letterSpacingPt ?? 0) != 0,
              ),
        )) {
      return null;
    }
    return (
      fill: fill,
      stroke: stroke,
      strokeWidth: (strokeEmu / 12700).ceilToDouble(),
      left: inset('lIns', 7.2),
      top: inset('tIns', 3.6),
      right: inset('rIns', 7.2),
      bottom: inset('bIns', 3.6),
      family:
          themeFonts[font?.getAttribute('idx', namespaceUri: '')] ?? 'Calibri',
      color:
          _textboxColor(font?.childElements.singleOrNull, palette) ?? '000000',
      wrap: body.getAttribute('wrap', namespaceUri: '') != 'none',
      paragraphs: paragraphs,
    );
  }

  static String? _textboxColor(XmlElement? paint, Map<String, String> colors) {
    if (paint == null || paint.namespaceUri != OfficeNamespaces.a) return null;
    final value = paint.getAttribute('val', namespaceUri: '');
    final color = switch (paint.localName) {
      'schemeClr' => colors[value],
      'srgbClr' => value,
      _ => null,
    };
    if (color == null || !_rgb.hasMatch(color)) return null;
    if (paint.childElements.isEmpty) return color;
    final shade = paint.childElements.singleOrNull;
    final amount = int.tryParse(
      shade?.getAttribute('val', namespaceUri: '') ?? '',
    );
    if (shade?.namespaceUri != OfficeNamespaces.a ||
        shade?.localName != 'shade' ||
        amount == null ||
        amount < 0 ||
        amount > 100000) {
      return null;
    }
    // Excel applies shade in linear light and then encodes the result in sRGB.
    final rgb = int.parse(color, radix: 16);
    final result = StringBuffer();
    for (final shift in [16, 8, 0]) {
      final encoded = ((rgb >> shift) & 255) / 255;
      final linear = encoded <= 0.04045
          ? encoded / 12.92
          : math.pow((encoded + 0.055) / 1.055, 2.4);
      final adjusted = linear * amount / 100000;
      final channel = adjusted <= 0.0031308
          ? adjusted * 12.92
          : 1.055 * math.pow(adjusted, 1 / 2.4) - 0.055;
      result.write((channel * 255).round().toRadixString(16).padLeft(2, '0'));
    }
    return result.toString().toUpperCase();
  }

  static final _rgb = RegExp(r'^[0-9a-fA-F]{6}$');
  static final _adjustment = RegExp(r'^val\s+(\d+)$');

  static SmlDrawingMarker? _marker(XmlElement anchor, String name) {
    final marker = anchor.firstChild(name, namespaceUri: OfficeNamespaces.xdr);
    int? value(String name) => int.tryParse(
      marker
              ?.firstChild(name, namespaceUri: OfficeNamespaces.xdr)
              ?.text
              .trim() ??
          '',
    );
    final col = value('col');
    final row = value('row');
    final colEmu = value('colOff');
    final rowEmu = value('rowOff');
    if (col == null ||
        col < 0 ||
        col >= SmlWorksheet.excelColumnCount ||
        row == null ||
        row < 0 ||
        row >= SmlWorksheet.excelRowCount ||
        colEmu == null ||
        colEmu < 0 ||
        colEmu > 12700 * 14400 ||
        rowEmu == null ||
        rowEmu < 0 ||
        rowEmu > 12700 * 14400) {
      return null;
    }
    return (col: col, row: row, colEmu: colEmu, rowEmu: rowEmu);
  }
}
