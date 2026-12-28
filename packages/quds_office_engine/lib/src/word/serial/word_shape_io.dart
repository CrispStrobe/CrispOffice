import '../../opc/opc_archive.dart';
import '../../slide/model/pml_presentation.dart';
import '../../slide/shapes/drawingml.dart';
import '../../xml/namespaces.dart';
import '../../xml/xml_node.dart';
import '../../xml/xml_reader.dart';
import '../../xml/xml_writer.dart';
import '../model/wml_document.dart';
import '../model/wml_shape.dart';
import 'word_opaque_io.dart';

/// The look of shapes in Word files, which is written as in presentations.
abstract final class WordShapeIo {
  static final _themes = Expando<WordShapeTheme>();

  /// The theme of the document in [package].
  static WordShapeTheme themeOf(OpcPackage package) => _themes[package] ??=
      WordShapeTheme._(package.getPart('/word/theme/theme1.xml')?.readText());

  /// The shape with these [properties] (`wps:spPr`) and this [style].
  static WmlShape? read(
    XmlElement properties,
    XmlElement? style,
    OpcPackage package,
    String owner, {
    bool connector = false,
    String? name,
    String? description,
  }) {
    final theme = themeOf(package);
    final styleXml = style == null ? null : _xml(style);
    final PmlShape look;
    final WmlOpaqueBlock source;
    try {
      source = WordOpaqueIo.of(properties, package, owner);
      final kind = connector ? 'cxnSp' : 'sp';
      look = parseSlideShapes(
        '<sld xmlns="${OfficeNamespaces.p}"><cSld><spTree><$kind>'
        '<nvSpPr><cNvPr id="2" name=""/></nvSpPr>'
        '${source.xml}${styleXml ?? ''}'
        '</$kind></spTree></cSld></sld>',
        colors: theme.colors,
      ).single;
    } on XmlParseException {
      return null;
    } on FormatException {
      return null;
    }
    final line = properties.firstChild('ln');
    if (int.tryParse(line?.getAttribute('w') ?? '') == null) {
      final index = int.tryParse(
        style?.firstChild('lnRef')?.getAttribute('idx') ?? '',
      );
      look.strokeWidth = theme.lineWidth(index ?? 0);
    }
    final ink = look.textColor.toUpperCase();
    return WmlShape(
      properties: source,
      look: look..textColor = '',
      preset:
          properties.firstChild('prstGeom')?.getAttribute('prst') ??
          (properties.firstChild('custGeom') == null ? 'rect' : ''),
      styleXml: styleXml,
      connector: connector,
      fill: look.fillColor.isEmpty ? null : look.fillColor.toUpperCase(),
      stroke: look.strokeColor.isEmpty ? null : look.strokeColor.toUpperCase(),
      textColor: ink.isEmpty || ink == '000000' ? null : ink,
      name: name,
      description: description,
    );
  }

  /// Writes `wps:spPr` for [frame] with this size and these colors, and then
  /// its style.
  static void write(
    XmlWriter writer,
    WmlFrame frame, {
    required int cx,
    required int cy,
    required String fill,
    required String stroke,
    required void Function(XmlWriter writer) writeLine,
    required void Function(XmlWriter writer, WmlOpaqueBlock source) writeSource,
  }) {
    final shape = frame.shape!;
    final properties = XmlDocument.parse(shape.properties.xml).root!;
    final place = properties.firstChild('xfrm');
    if (place?.firstChild('ext') case final size?) {
      size
        ..setAttribute('cx', '$cx')
        ..setAttribute('cy', '$cy');
    }
    if (fill != (shape.fill ?? '')) {
      final at = _replace(
        properties,
        const {
          ...{'noFill', 'solidFill', 'gradFill', 'blipFill', 'pattFill'},
          'grpFill',
        },
        after: const {'xfrm', 'prstGeom', 'custGeom'},
      );
      properties.children.insert(at, _color(fill));
    }
    if (stroke != (shape.stroke ?? '')) {
      final line = XmlWriter();
      writeLine(line);
      final at = _replace(
        properties,
        const {'ln'},
        after: const {
          ...{
            'xfrm',
            'prstGeom',
            'custGeom',
            'noFill',
            'solidFill',
            'gradFill',
          },
          ...{'blipFill', 'pattFill', 'grpFill'},
        },
      );
      properties.children.insert(
        at,
        XmlDocument.parse(
          '<x xmlns:a="${OfficeNamespaces.a}">${line.toXml()}</x>',
        ).root!.firstChild('ln')!,
      );
    }
    writeSource(
      writer,
      WmlOpaqueBlock(
        xml: _xml(properties),
        sourcePartUri: shape.properties.sourcePartUri,
        relationships: shape.properties.relationships,
      ),
    );
    if (shape.styleXml case final style?) {
      XmlDocument.parse(style).root!.writeTo(writer);
    }
  }

  static int _replace(
    XmlElement parent,
    Set<String> names, {
    required Set<String> after,
  }) {
    parent.children.removeWhere(
      (child) => child is XmlElement && names.contains(child.localName),
    );
    return parent.children.lastIndexWhere(
          (child) => child is XmlElement && after.contains(child.localName),
        ) +
        1;
  }

  static XmlElement _color(String color) => color.isEmpty
      ? XmlElement(localName: 'noFill', prefix: 'a')
      : (XmlElement(localName: 'solidFill', prefix: 'a')..addChild(
          XmlElement(localName: 'srgbClr', prefix: 'a')
            ..setAttribute('val', color),
        ));

  static String _xml(XmlElement element) =>
      XmlDocument(root: element).toXmlString(declaration: false);
}

/// What shapes take from the theme of their document.
final class WordShapeTheme {
  WordShapeTheme._(String? xml) {
    XmlElement? elements;
    try {
      elements = xml == null
          ? null
          : XmlDocument.parse(xml).root?.firstChild('themeElements');
    } on XmlParseException {
      // Its shapes have the colors of no theme.
    }
    for (final color
        in elements?.firstChild('clrScheme')?.childElements ??
            const <XmlElement>[]) {
      final value = color.childElements.firstOrNull;
      final hex = value?.getAttribute('lastClr') ?? value?.getAttribute('val');
      if (hex != null && _hex.hasMatch(hex)) {
        colors[color.localName] = hex.toUpperCase();
      }
    }
    for (final (role, name) in const [
      ('tx1', 'dk1'),
      ('bg1', 'lt1'),
      ('tx2', 'dk2'),
      ('bg2', 'lt2'),
    ]) {
      if (colors[name] case final color?) colors[role] = color;
    }
    for (final line
        in elements
                ?.firstChild('fmtScheme')
                ?.firstChild('lnStyleLst')
                ?.childElements ??
            const <XmlElement>[]) {
      _lines.add((int.tryParse(line.getAttribute('w') ?? '') ?? 9525) / 12700);
    }
  }

  static final _hex = RegExp(r'^[0-9a-fA-F]{6}$');

  final colors = <String, String>{'dk1': '000000', 'lt1': 'FFFFFF'};
  final _lines = <double>[];

  /// The width of the line with this number, which begins with one.
  double lineWidth(int index) =>
      index > 0 && index <= _lines.length ? _lines[index - 1] : .75;
}
