import '../../opc/content_types.dart';
import '../../opc/opc_archive.dart';
import '../../opc/relationships.dart';
import '../../visual/office_visual.dart';
import '../../xml/namespaces.dart';
import '../../xml/xml_node.dart';
import '../../xml/xml_reader.dart';
import '../model/sml_workbook.dart';

enum SheetPrintShapePreset { rightBrace, line }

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
  });

  final SheetPrintShapePreset preset;
  final SmlDrawingMarker start;
  final SmlDrawingMarker end;
  final String color;
  final bool flipHorizontal;
  final bool flipVertical;
  final double bend;
  final double tip;

  static List<SheetPrintShape> read(
    OpcPackage? package,
    String? sheetUri,
    List<String> themeColors,
  ) {
    if (package == null || sheetUri == null) return const [];
    final relationships = package.relationshipsFor(sheetUri);
    if (!relationships
        .byType(RelationshipTypes.drawing)
        .any((link) => link.targetMode == RelationshipTargetMode.internal)) {
      return const [];
    }
    final sheet = package.getPart(sheetUri);
    if (sheet == null) return const [];
    try {
      final id =
          XmlDocument.parse(
                sheet.readText(),
                keepRootChild: (_, child) =>
                    child.namespaceUri == OfficeNamespaces.x &&
                    child.localName == 'drawing',
              ).root
              ?.firstChild('drawing', namespaceUri: OfficeNamespaces.x)
              ?.getAttribute('id', namespaceUri: OfficeNamespaces.r);
      final link = id == null ? null : relationships.byId(id);
      if (link == null ||
          link.type != RelationshipTypes.drawing ||
          link.targetMode != RelationshipTargetMode.internal) {
        return const [];
      }
      final part = package.getPart(relationships.resolve(link));
      if (part == null ||
          part.contentType != OfficeContentTypes.spreadsheetDrawing ||
          part.length > 1024 * 1024) {
        return const [];
      }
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
          ?_readAnchor(anchor, themeColors),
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
    if (hidden == '1' ||
        hidden == 'true' ||
        (shape
                .firstChild('txBody', namespaceUri: xdr)
                ?.text
                .trim()
                .isNotEmpty ??
            false)) {
      return null;
    }
    final properties = shape.firstChild('spPr', namespaceUri: xdr);
    if (properties == null ||
        properties.childElements.any(
          (child) =>
              child.namespaceUri != a ||
              !const {'xfrm', 'prstGeom', 'noFill'}.contains(child.localName),
        )) {
      return null;
    }
    final geometry = properties.firstChild('prstGeom', namespaceUri: a);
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
