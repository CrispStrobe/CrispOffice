import '../../slide/model/pml_presentation.dart' show PmlShapePreset;
import '../../visual/office_visual.dart';
import '../../xml/namespaces.dart';
import '../../xml/xml_node.dart';
import '../../xml/xml_reader.dart';
import '../../xml/xml_writer.dart';
import '../layout/word_covered_text.dart';
import '../model/wml_document.dart';
import '../properties/wml_properties.dart';
import 'word_drawing_io.dart';
import 'word_property_io.dart';
import 'word_shape_io.dart';

/// WordprocessingShape + VML fallback for [WmlFrame].
///
/// LibreOffice and Word both honor `wp:anchor` rectangles. The custom
/// `qudsFrame` SDT tag is kept only as a reader for older files.
abstract final class WordFrameIo {
  /// write API.
  static void write(
    XmlWriter w,
    WmlFrame frame, {
    required void Function(XmlWriter w, WmlBlock block) writeBlock,
    void Function(XmlWriter w, WmlParagraphProps properties)?
    writeParagraphProperties,
    void Function(XmlWriter w, WmlOpaqueBlock source)? writeSource,
    required int docPrId,
  }) {
    w.writeStartElement('p', prefix: 'w');
    final host = frame.anchorParagraphProperties;
    if (host != null && writeParagraphProperties != null) {
      final changed = WordPropertyIo.paragraphValues(
        host,
      ).entries.any((entry) => host.importedValues?[entry.key] != entry.value);
      if (host.sourcePropertiesXml != '' || changed) {
        writeParagraphProperties(w, host);
      }
    } else {
      w.writeStartElement('pPr', prefix: 'w');
      w.writeEmptyElement(
        'spacing',
        prefix: 'w',
        attributes: <String, String>{
          'w:before': '0',
          'w:after': '0',
          'w:line': '20',
          'w:lineRule': 'exact',
        },
      );
      w.writeEndElement();
    }
    writeRun(
      w,
      frame,
      writeBlock: writeBlock,
      writeSource: writeSource,
      docPrId: docPrId,
    );
    w.writeEndElement();
  }

  /// The run of a [frame], for the paragraph that it belongs to.
  static void writeRun(
    XmlWriter w,
    WmlFrame frame, {
    required void Function(XmlWriter w, WmlBlock block) writeBlock,
    void Function(XmlWriter w, WmlOpaqueBlock source)? writeSource,
    required int docPrId,
  }) {
    final int cx = _sizeOf(frame.width);
    final int cy = _sizeOf(frame.height);
    final int ox = WordDrawingIo.offsetToEmu(frame.x);
    final int oy = WordDrawingIo.offsetToEmu(frame.y);
    final String relative = frame.anchor == WmlFrameAnchor.margin
        ? 'margin'
        : 'page';
    final bool behind = frame.isBehindText;
    final String fill = _hex(frame.fillColor);
    final String stroke = _hex(frame.strokeColor);
    w.writeStartElement('r', prefix: 'w');
    w.writeStartElement('AlternateContent', prefix: 'mc');
    w.writeStartElement('Choice', prefix: 'mc');
    w.writeAttribute('Requires', 'wps');
    _writeDrawing(
      w,
      frame: frame,
      cx: cx,
      cy: cy,
      ox: ox,
      oy: oy,
      relative: relative,
      behind: behind,
      fill: fill,
      stroke: stroke,
      docPrId: docPrId,
      writeBlock: writeBlock,
      writeSource: writeSource,
    );
    w.writeEndElement();
    w.writeStartElement('Fallback', prefix: 'mc');
    _writeVml(
      w,
      frame: frame,
      fill: fill,
      stroke: stroke,
      behind: behind,
      writeBlock: writeBlock,
    );
    w.writeEndElement();
    w.writeEndElement();
    w.writeEndElement();
  }

  /// read API.
  static WmlFrame? read(
    XmlPullReader reader, {
    required WmlParagraph Function(XmlPullReader reader) readParagraph,
  }) {
    if (reader.localName != 'drawing') {
      return null;
    }
    var x = 0.0;
    var y = 0.0;
    var width = 200.0;
    var height = 120.0;
    var verticalPos = false;
    var sawShape = false;
    var inSolidFill = false;
    var inLine = false;
    String? fill;
    String? stroke;
    var anchor = WmlFrameAnchor.page;
    var wrap = WmlFrameWrap.none;
    final List<WmlBlock> blocks = <WmlBlock>[];
    if (!reader.isEmptyElement) {
      final int depth = reader.depth;
      while (reader.next() && reader.depth >= depth) {
        if (reader.eventType != XmlEventType.startElement) {
          continue;
        }
        if (reader.localName == 'wsp' ||
            reader.localName == 'txbx' ||
            reader.localName == 'txbxContent') {
          sawShape = true;
        }
        if (reader.localName == 'pic' || reader.localName == 'chart') {
          return null;
        }
        if (reader.localName == 'positionH') {
          verticalPos = false;
          final String? from = reader.getAttribute('relativeFrom');
          if (from == 'margin') {
            anchor = WmlFrameAnchor.margin;
          }
        } else if (reader.localName == 'positionV') {
          verticalPos = true;
        } else if (reader.localName == 'posOffset') {
          final int? emu = int.tryParse(_elementText(reader));
          if (emu != null) {
            final double points = WordDrawingIo.emuToPoints(emu);
            if (verticalPos) {
              y = points;
            } else {
              x = points;
            }
          }
        } else if (reader.localName == 'extent' || reader.localName == 'ext') {
          final int? cx = int.tryParse(reader.getAttribute('cx') ?? '');
          final int? cy = int.tryParse(reader.getAttribute('cy') ?? '');
          if (cx != null && (cx > 0 || cx == 0 && (cy ?? 0) > 0)) {
            width = WordDrawingIo.emuToPoints(cx);
          }
          if (cy != null && (cy > 0 || cy == 0 && (cx ?? 0) > 0)) {
            height = WordDrawingIo.emuToPoints(cy);
          }
        } else if (reader.localName == 'wrapTopAndBottom') {
          wrap = WmlFrameWrap.topBottom;
        } else if (reader.localName == 'wrapSquare' ||
            reader.localName == 'wrapTight') {
          wrap = WmlFrameWrap.square;
        } else if (reader.localName == 'solidFill') {
          inSolidFill = true;
        } else if (reader.localName == 'ln') {
          inLine = true;
        } else if (reader.localName == 'srgbClr') {
          final String? val = reader.getAttribute('val');
          if (val != null && val.isNotEmpty) {
            if (inLine) {
              stroke = val.toUpperCase();
            } else if (inSolidFill) {
              fill = val.toUpperCase();
            }
          }
        } else if (reader.localName == 'p' &&
            reader.namespaceUri == OfficeNamespaces.w) {
          blocks.add(readParagraph(reader));
        }
        if (reader.eventType == XmlEventType.endElement) {
          if (reader.localName == 'solidFill') {
            inSolidFill = false;
          } else if (reader.localName == 'ln') {
            inLine = false;
          }
        }
      }
    }
    if (!sawShape) {
      return null;
    }
    return WmlFrame(
      x: x,
      y: y,
      width: width,
      height: height,
      anchor: anchor,
      wrap: wrap,
      fillColor: fill,
      strokeColor: stroke,
      blocks: blocks,
    );
  }

  /// A level line has no height, and an upright one no width.
  static int _sizeOf(double points) =>
      points == 0 ? 0 : WordDrawingIo.sizeToEmu(points);

  /// A frame in the line is one that text goes above and below of, until it is
  /// moved or gets another wrapping.
  static OfficeVisual _placeOf(WmlFrame frame, OfficeVisual place) {
    if (frame.place!.wrap == PictureWrap.inline &&
        frame.wrap == WmlFrameWrap.topBottom &&
        frame.x == 0 &&
        frame.y == 0) {
      place.picture.wrap = PictureWrap.inline;
    }
    return place;
  }

  /// The place that the frame of a file has, or null if its anchor, offsets
  /// and wrapping say all of it.
  static PictureAdjust? placeFrom(
    PictureAdjust picture, {
    required String? horizontal,
    required String? vertical,
    required PictureHorizontalAlignment? horizontalAlignment,
    required PictureVerticalAlignment? verticalAlignment,
    required List<WmlBlock> blocks,
  }) {
    final wrap = picture.wrap;
    if (wrap != PictureWrap.inline &&
        horizontalAlignment == null &&
        verticalAlignment == null &&
        horizontal == vertical &&
        (horizontal == 'page' || horizontal == 'margin') &&
        (wrap == PictureWrap.behind) == blocks.every(_isBlankBlock) &&
        wrap != PictureWrap.tight &&
        wrap != PictureWrap.through &&
        picture.wrapSide == PictureWrapSide.bothSides &&
        picture.wrapDistT == 0 &&
        picture.wrapDistB == 0 &&
        picture.wrapDistL == 0 &&
        picture.wrapDistR == 0) {
      return null;
    }
    return picture.copy()
      ..horizontalReference =
          PictureHorizontalReference.values.asNameMap()[horizontal] ??
          PictureHorizontalReference.column
      ..verticalReference = switch (vertical) {
        'topMargin' ||
        'insideMargin' ||
        'outsideMargin' => PictureVerticalReference.page,
        'bottomMargin' => PictureVerticalReference.margin,
        _ =>
          PictureVerticalReference.values.asNameMap()[vertical] ??
              PictureVerticalReference.paragraph,
      }
      ..horizontalAlignment = horizontalAlignment
      ..verticalAlignment = verticalAlignment;
  }

  static void _writePagePlace(
    XmlWriter w, {
    required int ox,
    required int oy,
    required String relative,
    required bool behind,
  }) {
    w.writeStartElement('anchor', prefix: 'wp');
    w.writeAttribute('distT', '0');
    w.writeAttribute('distB', '0');
    w.writeAttribute('distL', '0');
    w.writeAttribute('distR', '0');
    w.writeAttribute('simplePos', '0');
    w.writeAttribute('relativeHeight', behind ? '0' : '251659264');
    w.writeAttribute('behindDoc', behind ? '1' : '0');
    w.writeAttribute('locked', '0');
    w.writeAttribute('layoutInCell', '1');
    w.writeAttribute('allowOverlap', '1');
    w.writeEmptyElement(
      'simplePos',
      prefix: 'wp',
      attributes: <String, String>{'x': '0', 'y': '0'},
    );
    w.writeStartElement('positionH', prefix: 'wp');
    w.writeAttribute('relativeFrom', relative);
    w.writeStartElement('posOffset', prefix: 'wp');
    w.writeText('$ox');
    w.writeEndElement();
    w.writeEndElement();
    w.writeStartElement('positionV', prefix: 'wp');
    w.writeAttribute('relativeFrom', relative);
    w.writeStartElement('posOffset', prefix: 'wp');
    w.writeText('$oy');
    w.writeEndElement();
    w.writeEndElement();
  }

  static void _writeDrawing(
    XmlWriter w, {
    required WmlFrame frame,
    required int cx,
    required int cy,
    required int ox,
    required int oy,
    required String relative,
    required bool behind,
    required String fill,
    required String stroke,
    required int docPrId,
    required void Function(XmlWriter w, WmlBlock block) writeBlock,
    required void Function(XmlWriter w, WmlOpaqueBlock source)? writeSource,
  }) {
    final shape = writeSource == null ? null : frame.shape;
    w.writeStartElement('drawing', prefix: 'w');
    final place = frame.placeholder;
    if (place != null) {
      WordDrawingIo.writePlace(w, _placeOf(frame, place), cx: cx, cy: cy);
    } else {
      _writePagePlace(w, ox: ox, oy: oy, relative: relative, behind: behind);
    }
    w.writeEmptyElement(
      'extent',
      prefix: 'wp',
      attributes: <String, String>{'cx': '$cx', 'cy': '$cy'},
    );
    w.writeEmptyElement(
      'effectExtent',
      prefix: 'wp',
      attributes: <String, String>{'l': '0', 't': '0', 'r': '0', 'b': '0'},
    );
    if (place != null) {
      WordDrawingIo.writeWrap(w, _placeOf(frame, place).picture);
    } else if (frame.wrap == WmlFrameWrap.square) {
      w.writeEmptyElement(
        'wrapSquare',
        prefix: 'wp',
        attributes: <String, String>{'wrapText': 'bothSides'},
      );
    } else if (frame.wrap == WmlFrameWrap.topBottom) {
      w.writeEmptyElement('wrapTopAndBottom', prefix: 'wp');
    } else {
      w.writeEmptyElement('wrapNone', prefix: 'wp');
    }
    w.writeStartElement('docPr', prefix: 'wp');
    w.writeAttribute('id', '$docPrId');
    w.writeAttribute('name', shape?.name ?? 'Frame $docPrId');
    if (shape?.description case final description?) {
      w.writeAttribute('descr', description);
    }
    w.writeEndElement();
    w.writeStartElement('cNvGraphicFramePr', prefix: 'wp');
    w.writeEmptyElement('graphicFrameLocks', prefix: 'a');
    w.writeEndElement();
    w.writeStartElement('graphic', prefix: 'a');
    w.writeStartElement('graphicData', prefix: 'a');
    w.writeAttribute('uri', OfficeNamespaces.wps);
    w.writeStartElement('wsp', prefix: 'wps');
    if (shape != null) {
      if (shape.connector) {
        w.writeEmptyElement('cNvCnPr', prefix: 'wps');
      } else {
        w.writeEmptyElement(
          'cNvSpPr',
          prefix: 'wps',
          attributes: {if (frame.hasTextBox && shape.isPlain) 'txBox': '1'},
        );
      }
      WordShapeIo.write(
        w,
        frame,
        cx: cx,
        cy: cy,
        fill: fill,
        stroke: stroke,
        writeLine: (line) => _writeLineProperties(line, frame, stroke),
        writeSource: writeSource!,
      );
    } else {
      _writeShape(w, frame, cx: cx, cy: cy, fill: fill, stroke: stroke);
    }
    if (_writesTextBox(frame)) {
      w.writeStartElement('txbx', prefix: 'wps');
      w.writeStartElement('txbxContent', prefix: 'w');
      _writeContent(w, frame, writeBlock);
      w.writeEndElement();
      w.writeEndElement();
    }
    _writeBodyProperties(w, frame);
    w.writeEndElement(); // wps:wsp
    w.writeEndElement(); // a:graphicData
    w.writeEndElement(); // a:graphic
    if (frame.place case final place?) {
      WordDrawingIo.writeRelativeSize(w, place, frame.width, frame.height);
    }
    w.writeEndElement(); // wp:anchor
    w.writeEndElement(); // w:drawing
  }

  /// A box with these colors.
  static void _writeShape(
    XmlWriter w,
    WmlFrame frame, {
    required int cx,
    required int cy,
    required String fill,
    required String stroke,
  }) {
    w.writeEmptyElement(
      'cNvSpPr',
      prefix: 'wps',
      attributes: <String, String>{'txBox': '1'},
    );
    w.writeStartElement('spPr', prefix: 'wps');
    w.writeStartElement('xfrm', prefix: 'a');
    w.writeEmptyElement(
      'off',
      prefix: 'a',
      attributes: <String, String>{'x': '0', 'y': '0'},
    );
    w.writeEmptyElement(
      'ext',
      prefix: 'a',
      attributes: <String, String>{'cx': '$cx', 'cy': '$cy'},
    );
    w.writeEndElement();
    w.writeStartElement('prstGeom', prefix: 'a');
    w.writeAttribute('prst', 'rect');
    w.writeEmptyElement('avLst', prefix: 'a');
    w.writeEndElement();
    if (fill.isNotEmpty) {
      w.writeStartElement('solidFill', prefix: 'a');
      w.writeEmptyElement(
        'srgbClr',
        prefix: 'a',
        attributes: <String, String>{'val': fill},
      );
      w.writeEndElement();
    } else {
      w.writeEmptyElement('noFill', prefix: 'a');
    }
    _writeLineProperties(w, frame, stroke);
    w.writeEndElement();
  }

  static void _writeVml(
    XmlWriter w, {
    required WmlFrame frame,
    required String fill,
    required String stroke,
    required bool behind,
    required void Function(XmlWriter w, WmlBlock block) writeBlock,
  }) {
    final String left = _fmt(frame.x);
    final String top = _fmt(frame.y);
    final String width = _fmt(frame.width);
    final String height = _fmt(frame.height);
    final String relative = frame.anchor == WmlFrameAnchor.margin
        ? 'margin'
        : 'page';
    w.writeStartElement('pict', prefix: 'w');
    // The forms that old programs have, too. A line leads between corners.
    final form = switch (frame.drawn?.preset) {
      PmlShapePreset.ellipse => 'oval',
      PmlShapePreset.roundRect => 'roundrect',
      PmlShapePreset.connector => 'line',
      _ => 'rect',
    };
    w.writeStartElement(form, prefix: 'v');
    w.writeAttribute(
      'style',
      frame.place == null
          ? 'position:absolute;left:${left}pt;top:${top}pt;'
                'width:${width}pt;height:${height}pt;z-index:${behind ? -1 : 251659264};'
                'mso-position-horizontal-relative:$relative;'
                'mso-position-vertical-relative:$relative;'
                'mso-wrap-style:${frame.wrap == WmlFrameWrap.square ? 'square' : 'none'}'
          : _vmlPlace(_placeOf(frame, frame.placeholder!), behind),
    );
    if (form == 'line') {
      final flipH = frame.drawn!.transform.flipH;
      final flipV = frame.drawn!.transform.flipV;
      final (left, right) = flipH ? (frame.width, 0.0) : (0.0, frame.width);
      final (top, bottom) = flipV ? (frame.height, 0.0) : (0.0, frame.height);
      w.writeAttribute('from', '${_fmt(left)}pt,${_fmt(top)}pt');
      w.writeAttribute('to', '${_fmt(right)}pt,${_fmt(bottom)}pt');
    }
    if (fill.isEmpty) {
      w.writeAttribute('filled', 'f');
    } else {
      w.writeAttribute('fillcolor', '#$fill');
    }
    if (stroke.isEmpty) {
      w.writeAttribute('stroked', 'f');
    } else {
      w.writeAttribute('strokecolor', '#$stroke');
      final source = frame.sourceLinePropertiesXml;
      final width = source == null
          ? '12700'
          : source.isEmpty
          ? null
          : XmlDocument.parse(source).root!.getAttribute('w');
      final emu = int.tryParse(width ?? '');
      if (emu != null) {
        w.writeAttribute('strokeweight', '${_fmt(emu / 12700)}pt');
      }
    }
    final wrapType = switch (frame.wrap) {
      WmlFrameWrap.topBottom => 'topAndBottom',
      WmlFrameWrap.square when frame.place != null => 'square',
      _ => null,
    };
    if (wrapType != null) {
      w.writeEmptyElement(
        'wrap',
        prefix: 'w10',
        namespaceUri: 'urn:schemas-microsoft-com:office:word',
        attributes: {'type': wrapType},
      );
    }
    if (_writesTextBox(frame)) {
      w.writeStartElement('textbox', prefix: 'v');
      w.writeAttribute(
        'inset',
        '${_fmt(frame.insetLeft)}pt,${_fmt(frame.insetTop)}pt,'
            '${_fmt(frame.insetRight)}pt,${_fmt(frame.insetBottom)}pt',
      );
      w.writeStartElement('txbxContent', prefix: 'w');
      _writeContent(w, frame, writeBlock);
      w.writeEndElement();
      w.writeEndElement();
    }
    w.writeEndElement();
    w.writeEndElement();
  }

  static String _vmlPlace(OfficeVisual place, bool behind) {
    final size = 'width:${_fmt(place.width)}pt;height:${_fmt(place.height)}pt';
    final picture = place.picture;
    if (picture.wrap == PictureWrap.inline) return size;
    final horizontal = switch (picture.horizontalReference) {
      PictureHorizontalReference.page => 'page',
      PictureHorizontalReference.margin => 'margin',
      PictureHorizontalReference.leftMargin => 'left-margin-area',
      PictureHorizontalReference.rightMargin => 'right-margin-area',
      PictureHorizontalReference.insideMargin => 'inner-margin-area',
      PictureHorizontalReference.outsideMargin => 'outer-margin-area',
      PictureHorizontalReference.character => 'char',
      _ => 'text',
    };
    final vertical = switch (picture.verticalReference) {
      PictureVerticalReference.page => 'page',
      PictureVerticalReference.margin => 'margin',
      PictureVerticalReference.line => 'line',
      _ => 'text',
    };
    return [
      'position:absolute',
      'margin-left:${_fmt(place.offsetX)}pt',
      'margin-top:${_fmt(place.offsetY)}pt',
      size,
      'z-index:${behind ? -1 : 251659264}',
      if (picture.horizontalAlignment case final alignment?)
        'mso-position-horizontal:${alignment.name}',
      'mso-position-horizontal-relative:$horizontal',
      if (picture.verticalAlignment case final alignment?)
        'mso-position-vertical:${alignment.name}',
      'mso-position-vertical-relative:$vertical',
      'mso-wrap-distance-left:${_fmt(picture.wrapDistL)}pt',
      'mso-wrap-distance-top:${_fmt(picture.wrapDistT)}pt',
      'mso-wrap-distance-right:${_fmt(picture.wrapDistR)}pt',
      'mso-wrap-distance-bottom:${_fmt(picture.wrapDistB)}pt',
    ].join(';');
  }

  /// A shape imported without a text box stays without one until content
  /// is added to it.
  static bool _writesTextBox(WmlFrame frame) =>
      frame.hasTextBox || frame.blocks.isNotEmpty;

  static void _writeContent(
    XmlWriter w,
    WmlFrame frame,
    void Function(XmlWriter w, WmlBlock block) writeBlock,
  ) {
    if (frame.blocks.every(_isBlankBlock)) {
      w.writeStartElement('p', prefix: 'w');
      w.writeEndElement();
      return;
    }
    for (final child in frame.blocks) {
      writeBlock(w, child);
    }
    // A box ends with a paragraph.
    if (frame.blocks.last is! WmlParagraph) {
      w.writeEmptyElement('p', prefix: 'w');
    }
  }

  static void _writeBodyProperties(XmlWriter writer, WmlFrame frame) {
    final source = frame.sourceBodyPropertiesXml;
    final properties = source == null
        ? (XmlElement(localName: 'bodyPr', prefix: 'wps')
            ..setAttribute('wrap', 'square')
            ..setAttribute('anchor', 't'))
        : XmlDocument.parse(source).root!;
    final insets = {
      'lIns': frame.insetLeft,
      'tIns': frame.insetTop,
      'rIns': frame.insetRight,
      'bIns': frame.insetBottom,
    };
    for (final entry in insets.entries) {
      if (source == null || frame.importedInsets?[entry.key] != entry.value) {
        properties.setAttribute(
          entry.key,
          '${WordDrawingIo.offsetToEmu(entry.value)}',
        );
      }
    }
    properties.writeTo(writer);
  }

  static void _writeLineProperties(
    XmlWriter writer,
    WmlFrame frame,
    String stroke,
  ) {
    final source = frame.sourceLinePropertiesXml;
    if (source != null && stroke == _hex(frame.importedStrokeColor)) {
      if (source.isNotEmpty) XmlDocument.parse(source).root!.writeTo(writer);
      return;
    }
    final line = source == null || source.isEmpty
        ? XmlElement(localName: 'ln', prefix: 'a')
        : XmlDocument.parse(source).root!;
    if (source == null && stroke.isNotEmpty) line.setAttribute('w', '12700');
    // Color edits own the fill choice only; native width, cap, dash and join
    // properties stay intact, including an omitted width.
    line.children.removeWhere(
      (child) =>
          child is XmlElement &&
          const {
            'noFill',
            'solidFill',
            'gradFill',
            'pattFill',
          }.contains(child.localName),
    );
    final fill = XmlElement(
      localName: stroke.isEmpty ? 'noFill' : 'solidFill',
      prefix: 'a',
    );
    if (stroke.isNotEmpty) {
      fill.children.add(
        XmlElement(localName: 'srgbClr', prefix: 'a')
          ..setAttribute('val', stroke),
      );
    }
    line.children.insert(0, fill);
    line.writeTo(writer);
  }

  static bool _isBlankBlock(WmlBlock block) {
    return block is WmlParagraph && block.text.trim().isEmpty;
  }

  static String _hex(String? color) {
    if (color == null || color.isEmpty) {
      return '';
    }
    return color.startsWith('#')
        ? color.substring(1).toUpperCase()
        : color.toUpperCase();
  }

  static String _fmt(double value) {
    if (value == value.roundToDouble()) {
      return '${value.round()}';
    }
    return value.toStringAsFixed(2);
  }

  static String _elementText(XmlPullReader reader) {
    if (reader.isEmptyElement) {
      return '';
    }
    final StringBuffer buffer = StringBuffer();
    final int depth = reader.depth;
    while (reader.next() && reader.depth >= depth) {
      if (reader.eventType == XmlEventType.characters ||
          reader.eventType == XmlEventType.cdata) {
        buffer.write(reader.text);
      }
    }
    return buffer.toString();
  }
}
