import 'dart:math' as math;

import '../../opc/opc_archive.dart';
import '../../opc/zip/zip_reader.dart';
import '../../sheet/legacy/ods_shapes.dart';
import '../../sheet/serial/shape_anchor.dart';
import '../../visual/drawingml_visual_io.dart';
import '../../visual/office_media.dart';
import '../../visual/office_visual.dart';
import '../../xml/namespaces.dart';
import '../../xml/xml_node.dart';
import '../../xml/xml_writer.dart';
import '../model/wml_document.dart';
import '../model/word_zotero_note_image.dart';
import '../properties/wml_properties.dart';
import 'odt_reader_images.dart';
import 'odt_reader_styles.dart';
import 'word_drawing_io.dart';
import 'word_frame_io.dart';
import 'word_serializer.dart';
import 'word_shape_group.dart';
import 'word_shape_io.dart';

/// Reads shapes that are drawn in ODT files. They get the words that Word has
/// for them, so that they are shown, edited and saved like those of its files.
final class OdtReaderShapes {
  OdtReaderShapes(
    OdtReaderStyles styles,
    Iterable<XmlElement> roots,
    this._zip,
    this._package,
  ) : _shapes = OdsShapes(styles.drawingStyles, styles.fonts, roots);

  /// For [styles] with keys such as `graphic:gr1`, and [fonts] by their names.
  OdtReaderShapes.of(
    Map<String, XmlElement> styles,
    Map<String, String> fonts,
    Iterable<XmlElement> roots,
    this._zip,
    this._package,
  ) : _shapes = OdsShapes(styles, fonts, roots);

  /// The part that the relationships of pictures in groups belong to.
  var owner = _owner;

  static const _text = 'urn:oasis:names:tc:opendocument:xmlns:text:1.0';
  static const _svg =
      'urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0';
  static const _xlink = 'http://www.w3.org/1999/xlink';
  static const _owner = '/word/document.xml';
  static const _points = 72 / 96;

  final OdsShapes _shapes;
  final ZipReader _zip;

  /// The package of the new document, for the pictures in groups.
  final OpcPackage Function() _package;

  static const _kinds = {
    ...{'custom-shape', 'rect', 'ellipse', 'circle', 'line', 'connector'},
    ...{'measure', 'path', 'polyline', 'polygon', 'caption', 'g'},
  };

  /// Whether [node] is a shape, or a group of them.
  static bool isShape(XmlElement node) =>
      node.namespaceUri == OdsShapes.draw && _kinds.contains(node.localName);

  /// What the style of [node] says about the property [name].
  String? property(XmlElement node, String name) =>
      _shapes.property(node, name);

  /// The place of the frame [node] in points before it is turned, and how far
  /// it is turned clockwise.
  static ({double x, double y, double width, double height, double degrees})
  boxOf(XmlElement node) {
    final (:x, :y, :width, :height, :degrees) = OdsShapes.boxOf(node);
    return (
      x: x * _points,
      y: y * _points,
      width: width * _points,
      height: height * _points,
      degrees: degrees,
    );
  }

  /// Whether [node] is a group.
  static bool isGroup(XmlElement node) =>
      node.namespaceUri == OdsShapes.draw && node.localName == 'g';

  /// How [node] stands in the text: `as-char`, `char`, `paragraph` or `page`.
  static String anchorOf(XmlElement node) =>
      node.getAttribute('anchor-type', namespaceUri: _text) ?? 'paragraph';

  static Never _unsupported() =>
      throw UnsupportedError('Unsupported ODT shape.');

  /// Where [node] stands. The words for it can be left out in many files, and
  /// new ones come up, so that anything else is a place beside the text.
  PictureAdjust place(XmlElement node) {
    String? say(String name) => _shapes.property(node, name);
    final anchor = anchorOf(node);
    if (anchor == 'as-char') return PictureAdjust();
    final (wrap, side) = switch (say('wrap')) {
      'none' => (PictureWrap.topAndBottom, PictureWrapSide.bothSides),
      'parallel' ||
      'dynamic' => (PictureWrap.square, PictureWrapSide.bothSides),
      'left' => (PictureWrap.square, PictureWrapSide.left),
      'right' => (PictureWrap.square, PictureWrapSide.right),
      'biggest' => (PictureWrap.square, PictureWrapSide.largest),
      _ => (
        say('run-through') == 'background'
            ? PictureWrap.behind
            : PictureWrap.inFront,
        PictureWrapSide.bothSides,
      ),
    };
    final horizontal = say('horizontal-rel');
    final vertical = say('vertical-rel');
    final onLine = vertical == 'line' && anchor != 'page';
    double distance(String side) =>
        wrap == PictureWrap.inFront || wrap == PictureWrap.behind
        ? 0
        : math.max(
            0,
            (OdsShapes.length(say('margin-$side')) ??
                    OdsShapes.length(say('margin')) ??
                    0) *
                _points,
          );
    return PictureAdjust(
      wrap: wrap,
      wrapSide: side,
      horizontalReference: anchor == 'page'
          ? PictureHorizontalReference.page
          : switch (horizontal) {
              'page' => PictureHorizontalReference.page,
              'page-content' => PictureHorizontalReference.margin,
              'page-start-margin' => PictureHorizontalReference.leftMargin,
              'page-end-margin' => PictureHorizontalReference.rightMargin,
              'paragraph-start-margin' =>
                PictureHorizontalReference.paragraphStartMargin,
              'paragraph-end-margin' =>
                PictureHorizontalReference.paragraphEndMargin,
              'char' when anchor == 'char' =>
                PictureHorizontalReference.character,
              _ => PictureHorizontalReference.column,
            },
      verticalReference: anchor == 'page'
          ? PictureVerticalReference.page
          : switch (vertical) {
              'page' => PictureVerticalReference.page,
              'page-content' => PictureVerticalReference.margin,
              'line' => PictureVerticalReference.line,
              _ => PictureVerticalReference.paragraph,
            },
      horizontalAlignment: switch (say('horizontal-pos')) {
        'left' => PictureHorizontalAlignment.left,
        'center' => PictureHorizontalAlignment.center,
        'right' => PictureHorizontalAlignment.right,
        'inside' => PictureHorizontalAlignment.inside,
        'outside' => PictureHorizontalAlignment.outside,
        _ => null,
      },
      // Those of a line count from its lower edge.
      verticalAlignment: switch (say('vertical-pos')) {
        'top' =>
          onLine
              ? PictureVerticalAlignment.bottom
              : PictureVerticalAlignment.top,
        'middle' => PictureVerticalAlignment.center,
        'bottom' =>
          onLine
              ? PictureVerticalAlignment.top
              : PictureVerticalAlignment.bottom,
        _ => null,
      },
      horizontalAlignmentUsesParagraphIndent: horizontal == 'paragraph-content',
      wrapDistL: distance('left'),
      wrapDistT: distance('top'),
      wrapDistR: distance('right'),
      wrapDistB: distance('bottom'),
    );
  }

  /// The single shape in [node], with the paragraphs that [textOf] finds in it.
  WmlFrame frame(
    XmlElement node,
    List<WmlParagraph> Function(XmlElement node, OdsShape shape) textOf,
  ) {
    final shape = _shapes.shapeOf(node);
    if (shape == null) _unsupported();
    final blocks = shape.connector
        ? const <WmlParagraph>[]
        : textOf(node, shape);
    final properties = _properties(shape, 0, 0);
    final look = WordShapeIo.read(
      properties,
      null,
      _package(),
      _owner,
      connector: shape.connector,
      name: shape.name.isEmpty ? null : shape.name,
      description: shape.description.isEmpty ? null : shape.description,
    );
    if (look == null) _unsupported();
    final adjust = place(node);
    final horizontal =
        adjust.horizontalReference ?? PictureHorizontalReference.column;
    final vertical =
        adjust.verticalReference ?? PictureVerticalReference.paragraph;
    final inLine = adjust.wrap == PictureWrap.inline;
    final fromLine = vertical == PictureVerticalReference.line;
    final insets = {
      for (final name in const ['lIns', 'tIns', 'rIns', 'bIns'])
        name: (int.tryParse(shape.body[name] ?? '') ?? 0) / 12700,
    };
    final y = shape.y * _points;
    return WmlFrame(
      shape: look,
      x: inLine || adjust.horizontalAlignment != null ? 0 : shape.x * _points,
      y: inLine || adjust.verticalAlignment != null
          ? 0
          : fromLine && y != 0
          ? -y
          : y,
      width: shape.width * _points,
      height: shape.height * _points,
      anchor: horizontal == PictureHorizontalReference.page
          ? WmlFrameAnchor.page
          : WmlFrameAnchor.margin,
      wrap: switch (adjust.wrap) {
        PictureWrap.square ||
        PictureWrap.tight ||
        PictureWrap.through => WmlFrameWrap.square,
        PictureWrap.inline ||
        PictureWrap.topAndBottom => WmlFrameWrap.topBottom,
        _ => WmlFrameWrap.none,
      },
      place: WordFrameIo.placeFrom(
        adjust,
        horizontal: horizontal.name,
        vertical: vertical.name,
        horizontalAlignment: adjust.horizontalAlignment,
        verticalAlignment: adjust.verticalAlignment,
        blocks: blocks,
      ),
      fillColor: look.fill,
      strokeColor: look.stroke,
      insetLeft: insets['lIns']!,
      insetTop: insets['tIns']!,
      insetRight: insets['rIns']!,
      insetBottom: insets['bIns']!,
      sourceBodyPropertiesXml: _written((w) => _writeBody(w, shape)),
      importedInsets: insets,
      sourceLinePropertiesXml: switch (properties.firstChild('ln')) {
        final line? => XmlDocument(
          root: line.standalone(),
        ).toXmlString(declaration: false),
        null => '',
      },
      importedStrokeColor: look.stroke,
      hasTextBox: blocks.isNotEmpty,
      blocks: blocks.toList(),
    );
  }

  /// The group in [node] as one picture.
  OfficeVisual group(
    XmlElement node,
    List<WmlParagraph> Function(XmlElement node, OdsShape shape) textOf,
  ) {
    final parts = _partsOf(node);
    for (final part in parts) {
      if (part.shape case final shape? when !shape.connector) {
        part.text = textOf(part.node, shape);
      }
    }
    final (left, top, width, height) = _around(parts);
    final texts = _bodies([for (final part in parts) part.text]);
    final xml = _written(
      (w) => _writeGroup(w, parts, [
        for (final text in texts)
          text.isEmpty
              ? null
              : () {
                  for (final paragraph in text) {
                    paragraph.writeTo(w);
                  }
                },
      ]),
    );
    final adjust = place(node);
    for (final child in node.childElements) {
      if (child.namespaceUri != _svg) continue;
      if (child.localName == 'title') adjust.altTitle = child.text.trim();
      if (child.localName == 'desc') adjust.altDescription = child.text.trim();
    }
    final group = WordShapeGroup.read(
      XmlDocument.parse(xml).root!,
      _package(),
      _owner,
      width: width * _points,
      height: height * _points,
      picture: adjust,
    );
    if (group == null) _unsupported();
    // The text has its looks already.
    final written = [
      for (final part in parts)
        if (part.text.isNotEmpty) part.text,
    ];
    for (final (index, (:paragraphs, color: _)) in group.texts.indexed) {
      final own = written.elementAtOrNull(index);
      if (own == null || own.length != paragraphs.length) _unsupported();
      for (final (index, paragraph) in paragraphs.indexed) {
        paragraph
          ..properties = own[index].properties
          ..inlines = own[index].inlines;
      }
    }
    group.settle();
    final inLine = adjust.wrap == PictureWrap.inline;
    final y = top * _points;
    return group.visual
      ..title = node.getAttribute('name', namespaceUri: OdsShapes.draw) ?? ''
      ..offsetX = inLine || adjust.horizontalAlignment != null
          ? 0
          : left * _points
      ..offsetY = inLine || adjust.verticalAlignment != null
          ? 0
          : adjust.verticalReference == PictureVerticalReference.line
          ? -y
          : y;
  }

  /// What is in the group [node], without the text of the shapes.
  List<_Part> _partsOf(XmlElement node) {
    final parts = <_Part>[];
    void visit(XmlElement parent, int depth) {
      if (depth > 32) _unsupported();
      for (final child in parent.childElements) {
        if (child.namespaceUri != OdsShapes.draw) continue;
        if (child.localName == 'g' || child.localName == 'a') {
          visit(child, depth + 1);
          continue;
        }
        if (parts.length >= 1000) _unsupported();
        final image = child.localName == 'frame'
            ? child.firstChild('image', namespaceUri: OdsShapes.draw)
            : null;
        if (image != null) {
          final box = OdsShapes.boxOf(child);
          final path = OdtReaderImages.packagePath(
            image.getAttribute('href', namespaceUri: _xlink),
          );
          parts.add(
            _Part(child, box.x, box.y, box.width, box.height)
              ..degrees = box.degrees
              ..link = _picture(path),
          );
        } else if (_shapes.shapeOf(child) case final shape?) {
          parts.add(
            _Part(child, shape.x, shape.y, shape.width, shape.height)
              ..shape = shape,
          );
        } else if (child.localName != 'glue-point' &&
            child.localName != 'frame') {
          _unsupported();
        }
      }
    }

    visit(node, 0);
    if (parts.isEmpty) _unsupported();
    return parts;
  }

  static (double, double, double, double) _around(List<_Part> parts) {
    final left = parts.map((part) => part.x).reduce(math.min);
    final top = parts.map((part) => part.y).reduce(math.min);
    final width =
        parts.map((part) => part.x + part.width).reduce(math.max) - left;
    final height =
        parts.map((part) => part.y + part.height).reduce(math.max) - top;
    return (left, top, width, height);
  }

  /// Writes `wpg:wgp` with [parts], and what [texts] write in them.
  static void _writeGroup(
    XmlWriter w,
    List<_Part> parts,
    List<void Function()?> texts,
  ) {
    final (left, top, width, height) = _around(parts);
    void a(String name, [Map<String, String>? of, void Function()? body]) {
      w.writeStartElement(name, prefix: 'a');
      of?.forEach(w.writeAttribute);
      body?.call();
      w.writeEndElement();
    }

    w
      ..writeStartElement('wgp', prefix: 'wpg')
      ..writeEmptyElement('cNvGrpSpPr', prefix: 'wpg')
      ..writeStartElement('grpSpPr', prefix: 'wpg');
    a('xfrm', null, () {
      for (final (off, ext) in const [('off', 'ext'), ('chOff', 'chExt')]) {
        a(off, {'x': '0', 'y': '0'});
        a(ext, {'cx': _emu(width), 'cy': _emu(height)});
      }
    });
    w.writeEndElement();
    for (final (index, part) in parts.indexed) {
      final (x, y) = (part.x - left, part.y - top);
      final name =
          part.node.getAttribute('name', namespaceUri: OdsShapes.draw) ?? '';
      final numbered = {'id': '${index + 2}', 'name': name};
      final shape = part.shape;
      if (shape == null) {
        w
          ..writeStartElement('pic', prefix: 'pic')
          ..writeStartElement('nvPicPr', prefix: 'pic')
          ..writeEmptyElement('cNvPr', prefix: 'pic', attributes: numbered)
          ..writeEmptyElement('cNvPicPr', prefix: 'pic')
          ..writeEndElement()
          ..writeStartElement('blipFill', prefix: 'pic');
        a('blip', {'r:embed': part.link!});
        a('stretch', null, () => a('fillRect'));
        w
          ..writeEndElement()
          ..writeStartElement('spPr', prefix: 'pic');
        a(
          'xfrm',
          {if (part.degrees != 0) 'rot': '${(part.degrees * 60000).round()}'},
          () {
            a('off', {'x': _emu(x), 'y': _emu(y)});
            a('ext', {'cx': _emu(part.width), 'cy': _emu(part.height)});
          },
        );
        a('prstGeom', {'prst': 'rect'}, () => a('avLst'));
        w
          ..writeEndElement()
          ..writeEndElement();
        continue;
      }
      _writeShape(w, part, x, y, numbered, texts[index]);
    }
    w.writeEndElement();
  }

  /// The shape, the text box or the group in [node] as `w:drawing`, which goes
  /// into a run of [owner]. What [textOf] writes is the text in a shape. Null
  /// if there is nothing in [node] that can be drawn.
  String? drawing(
    XmlElement node, {
    required int id,
    required void Function(XmlWriter w)? Function(XmlElement node) textOf,
  }) {
    final grouped = isGroup(node);
    final List<_Part> parts;
    if (grouped) {
      parts = _partsOf(node);
    } else {
      final shape = _shapes.shapeOf(node);
      if (shape == null) return null;
      parts = [
        _Part(node, shape.x, shape.y, shape.width, shape.height)..shape = shape,
      ];
    }
    final (left, top, width, height) = _around(parts);
    final adjust = place(node);
    final fromLine = adjust.verticalReference == PictureVerticalReference.line;
    final visual = OfficeVisual(
      kind: OfficeVisualKind.picture,
      width: width * _points,
      height: height * _points,
      offsetX: left * _points,
      offsetY: fromLine ? -top * _points : top * _points,
      picture: adjust,
    );
    String said(String name) =>
        node.firstChild(name, namespaceUri: _svg)?.text.trim() ?? '';
    final w = XmlWriter();
    final texts = [
      for (final part in parts)
        part.shape == null || part.shape!.connector
            ? null
            : switch (textOf(part.node)) {
                null => null,
                final write => () => write(w),
              },
    ];
    w
      ..writeStartElement('AlternateContent', prefix: 'mc')
      ..writeStartElement('Choice', prefix: 'mc')
      ..writeAttribute('Requires', grouped ? 'wpg' : 'wps')
      ..writeStartElement('drawing', prefix: 'w');
    final (cx, cy) = (_emu(width), _emu(height));
    WordDrawingIo.writePlace(w, visual, cx: int.parse(cx), cy: int.parse(cy));
    w
      ..writeEmptyElement(
        'extent',
        prefix: 'wp',
        attributes: {'cx': cx, 'cy': cy},
      )
      ..writeEmptyElement(
        'effectExtent',
        prefix: 'wp',
        attributes: const {'l': '0', 't': '0', 'r': '0', 'b': '0'},
      );
    WordDrawingIo.writeWrap(w, adjust);
    final name = node.getAttribute('name', namespaceUri: OdsShapes.draw) ?? '';
    final (title, description) = (said('title'), said('desc'));
    w
      ..writeEmptyElement(
        'docPr',
        prefix: 'wp',
        attributes: {
          'id': '$id',
          'name': name.isEmpty ? 'Shape $id' : name,
          if (title.isNotEmpty) 'title': title,
          if (description.isNotEmpty) 'descr': description,
        },
      )
      ..writeEmptyElement('cNvGraphicFramePr', prefix: 'wp')
      ..writeStartElement('graphic', prefix: 'a')
      ..writeStartElement('graphicData', prefix: 'a')
      ..writeAttribute(
        'uri',
        grouped ? OfficeNamespaces.wpg : OfficeNamespaces.wps,
      );
    if (grouped) {
      _writeGroup(w, parts, texts);
    } else {
      _writeShape(w, parts.single, 0, 0, null, texts.single);
    }
    for (var open = 0; open < 6; open++) {
      w.writeEndElement();
    }
    return w.toXml();
  }

  /// The relationship of the picture at [path], which is taken over.
  String _picture(String path) {
    if (!_zip.contains(path)) {
      throw const FormatException('Missing embedded ODT picture.');
    }
    final bytes = _zip.read(
      path,
      maxBytes: WordZoteroNoteImageReader.maxImageBytes,
    );
    final media = OfficeMedia.of(bytes);
    if (media == null) _unsupported();
    final package = _package();
    var number = 1;
    String name() =>
        '/word/media/drawing$number${OfficeMedia.partExtension(media.mime)}';
    while (package.getPart(name()) != null) {
      number++;
    }
    package.createPart(name(), media.mime, bytes);
    return package
        .relationshipsFor(owner)
        .add(type: RelationshipTypes.image, target: name().substring(6))
        .id;
  }

  /// The elements that Word would have for the paragraphs in [stories].
  static List<List<XmlElement>> _bodies(List<List<WmlParagraph>> stories) {
    if (stories.every((story) => story.isEmpty)) {
      return [for (final _ in stories) const []];
    }
    final bytes = WordSerializer().writeBytes(
      WmlDocument(
        sections: [
          WmlSection(blocks: [for (final story in stories) ...story]),
        ],
      ),
    );
    final body = XmlDocument.parse(
      OpcPackage.openBytes(bytes).getPart(_owner)!.readText(),
    ).root!.firstChild('body')!;
    final paragraphs = [
      for (final paragraph in body.childrenNamed('p')) paragraph.standalone(),
    ];
    var at = 0;
    return [
      for (final story in stories) paragraphs.sublist(at, at += story.length),
    ];
  }

  static String _emu(double pixels) =>
      '${DrawingmlVisualIo.pixelsToEmu(pixels)}';

  static const _names = {
    'a': OfficeNamespaces.a,
    'r': OfficeNamespaces.r,
    'w': OfficeNamespaces.w,
    'wps': OfficeNamespaces.wps,
    'wpg': OfficeNamespaces.wpg,
    'pic': OfficeNamespaces.pic,
  };

  /// One element, which knows the names in it.
  static String _written(void Function(XmlWriter w) write) {
    final w = XmlWriter();
    write(w);
    final xml = w.toXml();
    final end = xml.indexOf(RegExp(r'[\s/>]'));
    final names = [
      for (final MapEntry(key: prefix, value: uri) in _names.entries)
        ' xmlns:$prefix="$uri"',
    ].join();
    return '${xml.substring(0, end)}$names${xml.substring(end)}';
  }

  static XmlElement _properties(OdsShape shape, double x, double y) =>
      XmlDocument.parse(
        _written((w) => _writeProperties(w, shape, x, y)),
      ).root!;

  /// Writes `wps:wsp` at this place in pixels, with what [text] writes in it.
  static void _writeShape(
    XmlWriter w,
    _Part part,
    double x,
    double y,
    Map<String, String>? numbered,
    void Function()? text,
  ) {
    final shape = part.shape!;
    w.writeStartElement('wsp', prefix: 'wps');
    if (numbered != null) {
      w.writeEmptyElement(
        'cNvPr',
        prefix: 'wps',
        attributes: {
          ...numbered,
          if (shape.description.isNotEmpty) 'descr': shape.description,
        },
      );
    }
    w.writeEmptyElement(shape.connector ? 'cNvCnPr' : 'cNvSpPr', prefix: 'wps');
    _writeProperties(w, shape, x, y);
    if (text != null) {
      w
        ..writeStartElement('txbx', prefix: 'wps')
        ..writeStartElement('txbxContent', prefix: 'w');
      text();
      w
        ..writeEndElement()
        ..writeEndElement();
    }
    _writeBody(w, shape);
    w.writeEndElement();
  }

  /// Writes `wps:spPr` for [shape] at this place in pixels.
  static void _writeProperties(
    XmlWriter w,
    OdsShape shape,
    double x,
    double y,
  ) {
    void a(String name, [Map<String, String>? of, void Function()? body]) {
      w.writeStartElement(name, prefix: 'a');
      of?.forEach(w.writeAttribute);
      body?.call();
      w.writeEndElement();
    }

    w.writeStartElement('spPr', prefix: 'wps');
    a(
      'xfrm',
      {
        if (shape.degrees != 0)
          'rot': '${(shape.degrees % 360 * 60000).round()}',
        if (shape.flipH) 'flipH': '1',
        if (shape.flipV) 'flipV': '1',
      },
      () {
        a('off', {'x': _emu(x), 'y': _emu(y)});
        a('ext', {'cx': _emu(shape.width), 'cy': _emu(shape.height)});
      },
    );
    shape.look(a);
    w.writeEndElement();
  }

  static void _writeBody(XmlWriter w, OdsShape shape) => w.writeEmptyElement(
    'bodyPr',
    prefix: 'wps',
    attributes: {
      // The text would be turned over, too.
      if (shape.flipV) 'rot': '10800000',
      ...shape.body,
    },
  );

  /// The paragraphs that [shape] has with what is seen of them.
  static List<WmlParagraph> plainText(OdsShape shape) => [
    for (final ShapeParagraph(:align, :rightToLeft, :parts) in shape.text)
      WmlParagraph(
        properties: WmlParagraphProps(
          justification: switch (align) {
            'ctr' => WmlJustification.center,
            'r' => WmlJustification.right,
            'just' => WmlJustification.justify,
            _ => WmlJustification.left,
          },
          rightToLeft: rightToLeft ? true : null,
          spacingAfter: 0,
          lineSpacing: 1,
        ),
        inlines: [
          for (final (:text, :font) in parts)
            WmlRun(
              text: text,
              properties: font == null
                  ? null
                  : WmlRunProps(
                      bold: font.bold,
                      italic: font.italic,
                      strike: font.strike,
                      underline: switch (font.underline) {
                        '' => WmlUnderline.none,
                        'double' => WmlUnderline.double,
                        _ => WmlUnderline.single,
                      },
                      color: font.rgb,
                      fontSizeHalfPoints: (font.size * 2).round(),
                      asciiFont: font.family.isEmpty
                          ? 'Liberation Sans'
                          : font.family,
                    ),
            ),
        ],
      ),
  ];
}

/// A shape or a picture in a group, at a place in pixels.
class _Part {
  _Part(this.node, this.x, this.y, this.width, this.height);

  final XmlElement node;
  final double x, y, width, height;
  double degrees = 0;
  OdsShape? shape;
  List<WmlParagraph> text = const [];

  /// The relationship of the picture.
  String? link;
}
