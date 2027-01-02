import '../../opc/opc_archive.dart';
import '../../opc/relationships.dart';
import '../../slide/model/pml_presentation.dart';
import '../../slide/shapes/drawingml.dart';
import '../../visual/office_drawing.dart';
import '../../visual/office_visual.dart';
import '../../xml/namespaces.dart';
import '../../xml/xml_node.dart';
import '../../xml/xml_reader.dart';
import '../../xml/xml_writer.dart';
import '../model/wml_document.dart';
import '../model/wml_shape.dart';
import '../model/word_page_numbers.dart';
import '../properties/wml_properties.dart';
import 'word_opaque_io.dart';
import 'word_shape_io.dart';

/// Shapes that a Word file has as one: groups (`wpg:wgp`) and canvases
/// (`wpc:wpc`), and single ones where there are only pictures. They are seen as
/// one picture, and stay in the file as they are.
final class WordShapeGroup {
  WordShapeGroup._(this.visual, this._texts, this._pageNumbers);

  /// The picture. Its shapes have no text before [settle].
  final OfficeVisual visual;

  final List<({PmlShape shape, List<WmlParagraph> paragraphs, String? color})>
  _texts;

  /// The runs that are numbers of pages, with the instructions of their fields.
  final Map<WmlRun, String> _pageNumbers;

  /// The paragraphs in the shapes, whose styles are still to be applied, and
  /// the color of the shape for them.
  Iterable<({List<WmlParagraph> paragraphs, String? color})> get texts =>
      _texts.map((text) => (paragraphs: text.paragraphs, color: text.color));

  static XmlElement? _placeOf(XmlElement shape) =>
      (shape.firstChild('grpSpPr') ?? shape.firstChild('spPr'))?.firstChild(
        'xfrm',
      );

  /// Whether [element] is a group.
  static bool isGroup(XmlPullReader element) => switch (element.localName) {
    'wgp' => element.namespaceUri == OfficeNamespaces.wpg,
    'wpc' => element.namespaceUri == OfficeNamespaces.wpc,
    _ => false,
  };

  /// The group or the shape in [element], with this size, or null if it can't
  /// be kept.
  static WordShapeGroup? read(
    XmlElement element,
    OpcPackage package,
    String owner, {
    required double width,
    required double height,
    required PictureAdjust picture,
  }) {
    final WmlOpaqueBlock content;
    try {
      content = WordOpaqueIo.of(element, package, owner);
    } on FormatException {
      return null;
    }
    final outer = _placeOf(element);
    int number(String child, String name) =>
        int.tryParse(outer?.firstChild(child)?.getAttribute(name) ?? '') ?? 0;
    // The picture is turned as a whole.
    picture.rotationDeg =
        (int.tryParse(outer?.getAttribute('rot') ?? '') ?? 0) / 60000;
    final sources = <int, XmlElement>{};
    final tree = _slideShape(element, sources);
    if (tree == null) return null;
    _placeOf(tree)?.removeAttribute('rot');
    final theme = WordShapeIo.themeOf(package);
    final List<PmlShape> shapes;
    try {
      final xml = XmlDocument(root: tree).toXmlString(declaration: false);
      shapes = parseSlideShapes(
        '<sld xmlns="${OfficeNamespaces.p}"><cSld><spTree>$xml</spTree></cSld>'
        '</sld>',
        colors: theme.colors,
      );
    } on XmlParseException {
      return null;
    } on FormatException {
      return null;
    }
    final (left, top) = (number('off', 'x'), number('off', 'y'));
    final relationships = package.relationshipsFor(owner);
    final texts =
        <({PmlShape shape, List<WmlParagraph> paragraphs, String? color})>[];
    final seen = <PmlShape>[];
    final pageNumbers = Map<WmlRun, String>.identity();
    for (final shape in shapes) {
      final place = shape.transform;
      if (left != 0 || top != 0) {
        shape.transform = PmlTransform(
          x: place.x - left,
          y: place.y - top,
          cx: place.cx,
          cy: place.cy,
          rot: place.rot,
          flipH: place.flipH,
          flipV: place.flipV,
        );
      }
      if (shape.visual case final visual?) {
        final link = relationships.byId(shape.embedRelId ?? '');
        visual.imageBytes =
            link == null || link.targetMode == RelationshipTargetMode.external
            ? null
            : package.getPart(relationships.resolve(link))?.bytesView;
        if (visual.imageBytes != null) seen.add(shape);
        continue;
      }
      final source = sources[shape.id];
      if (source == null) continue;
      final properties = source.firstChild('spPr');
      if (int.tryParse(properties?.firstChild('ln')?.getAttribute('w') ?? '') ==
          null) {
        final line = source.firstChild('style')?.firstChild('lnRef');
        shape.strokeWidth = theme.lineWidth(
          int.tryParse(line?.getAttribute('idx') ?? '') ?? 0,
        );
      }
      final color = shape.textColor.toUpperCase();
      shape.textColor = '';
      final paragraphs = <WmlParagraph>[
        for (final box in source.childrenNamed('txbx'))
          for (final story in box.childrenNamed('txbxContent'))
            ..._paragraphs(story, pageNumbers),
      ];
      if (paragraphs.isNotEmpty) {
        final body = source.firstChild('bodyPr');
        final space = WmlShape.textSpaceOf(
          properties?.firstChild('prstGeom')?.getAttribute('prst') ?? '',
          shape.guides,
          place.widthPoints,
          place.heightPoints,
        );
        double inset(String name, int other) =>
            (int.tryParse(body?.getAttribute(name) ?? '') ?? other) / 12700;
        shape
          ..textInsets = PmlTextInsets(
            left: inset('lIns', 91440) + space.left,
            top: inset('tIns', 45720) + space.top,
            right: inset('rIns', 91440) + space.right,
            bottom: inset('bIns', 45720) + space.bottom,
          )
          ..textWrap = body?.getAttribute('wrap') != 'none';
        texts.add((
          shape: shape,
          paragraphs: paragraphs,
          color: color.isEmpty || color == '000000' ? null : color,
        ));
      }
      if (paragraphs.isNotEmpty ||
          shape.fillColor.isNotEmpty ||
          shape.gradient != null ||
          shape.strokeColor.isNotEmpty) {
        seen.add(shape);
      }
    }
    final (across, down) = (number('ext', 'cx'), number('ext', 'cy'));
    return WordShapeGroup._(
      OfficeVisual(
        kind: OfficeVisualKind.picture,
        width: width,
        height: height,
        picture: picture,
        object: OfficeVisualObject(
          content,
          null,
          width: width,
          height: height,
          picture: picture.copy(),
          drawing: OfficeDrawing(
            width: across > 0 ? across / 12700 : width,
            height: down > 0 ? down / 12700 : height,
            shapes: List.unmodifiable(seen),
          ),
        ),
      ),
      texts,
      pageNumbers,
    );
  }

  /// Gives the shapes their text, after the styles have been applied to it.
  void settle() {
    for (final (:shape, :paragraphs, color: _) in _texts) {
      shape
        ..text = paragraphs.map((paragraph) => paragraph.text).join('\n')
        ..richText = [for (final paragraph in paragraphs) _richText(paragraph)];
    }
  }

  PmlTextParagraph _richText(WmlParagraph paragraph) {
    final look = paragraph.properties;
    final fixed = look.lineSpacingRule != WmlLineSpacingRule.auto;
    final runs = paragraph.inlines.whereType<WmlRun>().toList();
    PmlTextRun written(WmlRun run) {
      final look = run.properties;
      final result = PmlTextRun(
        text: look.allCaps ? run.text.toUpperCase() : run.text,
        fontSizePt: look.fontSizePoints,
        bold: look.bold,
        italic: look.italic,
        underline: look.underline != WmlUnderline.none,
        strike: look.strike,
        color: look.color,
        baseline: switch (look.vertAlign) {
          WmlVertAlign.superscript => .3,
          WmlVertAlign.subscript => -.25,
          _ => 0,
        },
        fontFamily: look.asciiFont,
      );
      if (_pageNumbers[run] case final code?) {
        visual.object?.drawing?.fields[result] = code;
      }
      return result;
    }

    return PmlTextParagraph(
      align: switch (look.justification) {
        WmlJustification.center => PmlTextAlign.center,
        WmlJustification.right => PmlTextAlign.right,
        WmlJustification.justify => PmlTextAlign.justify,
        _ => PmlTextAlign.left,
      },
      marginLeftPt: look.indent.left,
      marginRightPt: look.indent.right,
      indentPt: look.indent.firstLine - look.indent.hanging,
      lineSpacing: fixed ? 1 : look.lineSpacing,
      lineSpacingPt: look.lineSpacingRule == WmlLineSpacingRule.exact
          ? look.lineSpacing
          : null,
      spaceBeforePt: look.spacingBefore,
      spaceAfterPt: look.spacingAfter,
      rightToLeft: look.rightToLeft ?? false,
      bullet: look.listLabel?.trim(),
      defaultFontSizePt: runs.firstOrNull?.properties.fontSizePoints ?? 11,
      runs: [for (final run in runs) written(run)],
    );
  }

  /// What to write for [visual] if it is a group, or null for a picture, and
  /// if [package] lacks parts of the group.
  static WmlOpaqueBlock? contentOf(OfficeVisual visual, OpcPackage package) {
    final object = visual.object;
    if (visual.drawing == null ||
        !WordOpaqueIo.fits(object!.content, package)) {
      return null;
    }
    final turned = visual.picture.rotationDeg != object.picture.rotationDeg;
    final sized =
        (visual.width - object.width).abs() >= .01 ||
        (visual.height - object.height).abs() >= .01;
    if (!turned && !sized) return object.content;
    final root = XmlDocument.parse(object.content.xml).root!;
    if (_placeOf(root) case final place?) {
      if (turned) {
        final units = (visual.picture.rotationDeg % 360 * 60000).round();
        place.removeAttribute('rot');
        if (units != 0) place.setAttribute('rot', '$units');
      }
      final size = place.firstChild('ext');
      void scale(String name, double factor) {
        final old = int.tryParse(size?.getAttribute(name) ?? '');
        if (old != null) size!.setAttribute(name, '${(old * factor).round()}');
      }

      if (sized && object.width > 0 && object.height > 0) {
        scale('cx', visual.width / object.width);
        scale('cy', visual.height / object.height);
      }
    }
    return WmlOpaqueBlock(
      xml: XmlDocument(root: root).toXmlString(declaration: false),
      sourcePartUri: object.content.sourcePartUri,
      relationships: object.content.relationships,
    );
  }

  /// Writes `a:graphicData` for the group in [content].
  static void write(
    XmlWriter writer,
    WmlOpaqueBlock content,
    OpcPackage package,
    String owner,
  ) {
    writer
      ..writeStartElement('graphicData', prefix: 'a')
      ..writeAttribute(
        'uri',
        OfficeNamespaces.prefixToUri[requirementOf(content)]!,
      );
    WordOpaqueIo.write(writer, content, package, owner);
    writer.writeEndElement();
  }

  /// The prefix of what a program must know to show [content].
  static String requirementOf(WmlOpaqueBlock content) =>
      switch (XmlDocument.parse(content.xml).root?.localName) {
        'wpc' => 'wpc',
        'wsp' => 'wps',
        _ => 'wpg',
      };

  /// [element] as it would be on a slide, or null if that has nothing like it.
  /// The shapes get new numbers, by which [sources] has their origin.
  static XmlElement? _slideShape(
    XmlElement element,
    Map<int, XmlElement> sources,
  ) {
    XmlElement numbered(String name) => XmlElement(localName: name)
      ..addChild(
        XmlElement(localName: 'cNvPr')
          ..setAttribute('id', '${sources.length + 2}')
          ..setAttribute('name', ''),
      );
    switch (element.localName) {
      case 'wgp' || 'grpSp' || 'wpc':
        final group = XmlElement(localName: 'grpSp');
        if (element.firstChild('grpSpPr') case final properties?) {
          group.addChild(properties.standalone());
        }
        for (final child in _choices(element)) {
          final shape = _slideShape(child, sources);
          if (shape != null) group.addChild(shape);
        }
        return group;
      case 'wsp':
        final hidden = element.firstChild('cNvPr')?.getAttribute('hidden');
        if (hidden == '1' || hidden == 'true') return null;
        final shape = XmlElement(
          localName: element.firstChild('cNvCnPr') == null ? 'sp' : 'cxnSp',
        )..addChild(numbered('nvSpPr'));
        for (final name in const ['spPr', 'style', 'bodyPr']) {
          if (element.firstChild(name) case final part?) {
            shape.addChild(part.standalone());
          }
        }
        sources[sources.length + 2] = element;
        return shape;
      case 'pic':
        final picture = XmlElement(localName: 'pic')
          ..addChild(numbered('nvPicPr'));
        for (final name in const ['blipFill', 'spPr']) {
          if (element.firstChild(name) case final part?) {
            picture.addChild(part.standalone());
          }
        }
        sources[sources.length + 2] = element;
        return picture;
      default:
        return null;
    }
  }

  /// The elements in [parent], the first choice of each that has several.
  static Iterable<XmlElement> _choices(XmlElement parent) sync* {
    for (final child in parent.childElements) {
      if (child.localName != 'AlternateContent') {
        yield child;
      } else if (child.firstChild('Choice') case final choice?) {
        yield* _choices(choice);
      }
    }
  }

  /// Any numbers, to see which fields have them.
  static const _numbers = WordPageNumbers(number: 1, pages: 1);

  /// The paragraphs in [story], with the sources of their looks.
  static Iterable<WmlParagraph> _paragraphs(
    XmlElement story,
    Map<WmlRun, String> pageNumbers,
  ) sync* {
    for (final child in story.childElements) {
      if (child.localName == 'p') {
        yield _paragraph(child, pageNumbers);
      } else if (const {
        ...{'tbl', 'tr', 'tc', 'sdt', 'sdtContent', 'customXml', 'ins'},
      }.contains(child.localName)) {
        yield* _paragraphs(child, pageNumbers);
      }
    }
  }

  static WmlParagraph _paragraph(
    XmlElement element,
    Map<WmlRun, String> pageNumbers,
  ) {
    final paragraph = WmlParagraph();
    final properties = element.firstChild('pPr');
    paragraph.properties
      ..sourcePropertiesXml = _source(properties)
      ..styleId = _value(properties, 'pStyle');
    // The fields around the text: their instructions, and whether their
    // results have begun and are written.
    final fields = <({StringBuffer code, List<bool> state})>[];
    String attribute(XmlElement element, String name) =>
        element.getAttribute(name, namespaceUri: OfficeNamespaces.w) ?? '';
    void read(XmlElement parent) {
      for (final child in parent.childElements) {
        switch (child.localName) {
          case 'r':
            final text = StringBuffer();
            for (final part in child.childElements) {
              if (part.localName == 'instrText') {
                fields.lastOrNull?.code.write(part.text);
              } else if (part.localName == 'fldChar') {
                switch (attribute(part, 'fldCharType')) {
                  case 'begin':
                    fields.add((code: StringBuffer(), state: [false, false]));
                  case 'separate':
                    fields.lastOrNull?.state[0] = true;
                  case 'end':
                    if (fields.isNotEmpty) fields.removeLast();
                }
              }
              text.write(switch (part.localName) {
                't' => part.text,
                'tab' => '\t',
                'br' || 'cr' => '\n',
                'noBreakHyphen' => '\u2011',
                _ => '',
              });
            }
            if (text.isEmpty) continue;
            final look = child.firstChild('rPr');
            final run = WmlRun(text: '$text');
            run.properties
              ..sourcePropertiesXml = _source(look)
              ..styleId = _value(look, 'rStyle');
            // A number has one run, whatever the last program made of it.
            final number = fields
                .where(
                  (field) =>
                      field.state[0] &&
                      _numbers.valueOf('${field.code}') != null,
                )
                .firstOrNull;
            if (number != null) {
              if (number.state[1]) continue;
              number.state[1] = true;
              pageNumbers[run] = '${number.code}';
            }
            paragraph.inlines.add(run);
          case 'fldSimple':
            fields.add((
              code: StringBuffer(attribute(child, 'instr')),
              state: [true, false],
            ));
            read(child);
            fields.removeLast();
          case 'hyperlink' ||
              'ins' ||
              'moveTo' ||
              'smartTag' ||
              'sdt' ||
              'sdtContent':
            read(child);
        }
      }
    }

    read(element);
    return paragraph;
  }

  static String _source(XmlElement? element) => element == null
      ? ''
      : XmlDocument(root: element.standalone()).toXmlString(declaration: false);

  static String? _value(XmlElement? properties, String name) => properties
      ?.firstChild(name)
      ?.getAttribute('val', namespaceUri: OfficeNamespaces.w);
}
