import 'dart:typed_data';

import '../../builders/office_markup.dart';
import '../../opc/opc_archive.dart';
import '../../opc/relationships.dart';
import '../../visual/office_visual.dart';
import '../../xml/namespaces.dart';
import '../../xml/xml_node.dart';
import '../model/wml_document.dart';
import 'word_opaque_io.dart';

/// Embedded objects (`w:object`), as equations and tables of other programs
/// are, and pictures of old documents (`w:pict`). Both are seen as a picture
/// in the line, which has the element of the file with it.
abstract final class WordObjectIo {
  static const _v = OfficeNamespaces.v;

  /// The picture of [element], or null if it has none that is in the line.
  static OfficeVisual? read(
    XmlElement element,
    OpcPackage package,
    String owner,
  ) {
    final images = <(XmlElement, XmlElement)>[];
    var others = false;
    void look(XmlElement parent) {
      for (final child in parent.childElements) {
        if (child.namespaceUri == _v && child.localName == 'imagedata') {
          images.add((parent, child));
        } else if (child.namespaceUri == _v &&
            const {'textbox', 'textpath', 'group'}.contains(child.localName)) {
          others = true;
        } else if (child.localName != 'shapetype') {
          look(child);
        }
      }
    }

    look(element);
    if (others || images.length != 1) return null;
    final (shape, image) = images.single;
    if (shape.parent != element && shape.parent?.parent != element) return null;
    final style = _style(shape);
    if (const {'absolute', 'relative'}.contains(style['position'])) return null;
    final id = image.getAttribute('id', namespaceUri: OfficeNamespaces.r);
    final relationships = package.relationshipsFor(owner);
    final relationship = id == null ? null : relationships.byId(id);
    if (relationship == null ||
        relationship.targetMode == RelationshipTargetMode.external) {
      return null;
    }
    final bytes = package
        .getPart(relationships.resolve(relationship))
        ?.bytesView;
    if (bytes == null || bytes.isEmpty) return null;
    final width = _points(style['width']) ?? _twips(element, 'dxaOrig');
    final height = _points(style['height']) ?? _twips(element, 'dyaOrig');
    if (width == null || height == null || width <= 0 || height <= 0) {
      return null;
    }
    final WmlOpaqueBlock content;
    try {
      content = WordOpaqueIo.of(element, package, owner);
    } on FormatException {
      return null;
    }
    final rotation = double.tryParse(style['rotation'] ?? '');
    final border = _readBorder(shape);
    final picture = PictureAdjust(
      cropLeft: _part(image.getAttribute('cropleft')),
      cropTop: _part(image.getAttribute('croptop')),
      cropRight: _part(image.getAttribute('cropright')),
      cropBottom: _part(image.getAttribute('cropbottom')),
      rotationDeg: rotation != null && rotation.isFinite ? rotation % 360 : 0,
      borderColor: border.color,
      borderWidth: border.width,
      altDescription: shape.getAttribute('alt') ?? '',
    );
    return OfficeVisual(
      kind: OfficeVisualKind.picture,
      title: shape.getAttribute('alt') ?? '',
      imageBytes: bytes,
      width: width,
      height: height,
      picture: picture,
      object: OfficeVisualObject(
        content,
        bytes,
        width: width,
        height: height,
        picture: picture.copy(),
      ),
    );
  }

  /// What to write for [visual] in place of a picture. Null if it is only a
  /// picture, has got another one, or if [package] lacks parts of its object.
  /// An old picture that has got a look which it can't have becomes a new one.
  /// An object keeps its embedded data and updates the modeled properties of
  /// its VML preview.
  static WmlOpaqueBlock? contentOf(OfficeVisual visual, OpcPackage package) {
    final object = visual.object;
    if (object == null ||
        !_same(object.preview, visual.imageBytes) ||
        !WordOpaqueIo.fits(object.content, package)) {
      return null;
    }
    final look = visual.picture, old = object.picture;
    final sized =
        (visual.width - object.width).abs() >= .01 ||
        (visual.height - object.height).abs() >= .01;
    final cropped =
        look.cropLeft != old.cropLeft ||
        look.cropTop != old.cropTop ||
        look.cropRight != old.cropRight ||
        look.cropBottom != old.cropBottom;
    final named = look.altDescription != old.altDescription;
    final root = XmlDocument.parse(object.content.xml).root!;
    if (root.localName == 'pict' && !_sameLook(look, old)) return null;
    final rotated =
        look.rotationDeg.isFinite && look.rotationDeg != old.rotationDeg;
    final borderChanged =
        look.borderColor != old.borderColor ||
        look.borderWidth != old.borderWidth;
    if (!sized && !cropped && !named && !rotated && !borderChanged) {
      return object.content;
    }
    void change(XmlElement shape) {
      final image = shape.firstChild('imagedata', namespaceUri: _v);
      if (image == null) {
        shape.childElements.forEach(change);
        return;
      }
      if (sized || rotated) {
        final style = _style(shape);
        if (sized) {
          style['width'] = '${_number(visual.width)}pt';
          style['height'] = '${_number(visual.height)}pt';
        }
        if (rotated) style['rotation'] = _number(look.rotationDeg % 360);
        shape.setAttribute(
          'style',
          style.entries.map((part) => '${part.key}:${part.value}').join(';'),
        );
      }
      if (borderChanged) _writeBorder(shape, look);
      if (named) shape.setAttribute('alt', look.altDescription);
      if (cropped) {
        for (final (name, part) in [
          ('cropleft', look.cropLeft),
          ('croptop', look.cropTop),
          ('cropright', look.cropRight),
          ('cropbottom', look.cropBottom),
        ]) {
          image.setAttribute(name, '${(part * 65536).round()}f');
        }
      }
    }

    change(root);
    return WmlOpaqueBlock(
      xml: XmlDocument(root: root).toXmlString(declaration: false),
      sourcePartUri: object.content.sourcePartUri,
      relationships: object.content.relationships,
    );
  }

  static ({String color, double width}) _readBorder(XmlElement shape) {
    final stroke = shape.firstChild('stroke', namespaceUri: _v);
    final enabled = shape.getAttribute('stroked')?.toLowerCase();
    final on = stroke?.getAttribute('on')?.toLowerCase();
    const off = {'f', 'false', '0'};
    if (off.contains(enabled) || off.contains(on)) return (color: '', width: 0);

    final color =
        stroke?.getAttribute('color') ?? shape.getAttribute('strokecolor');
    final weight =
        stroke?.getAttribute('weight') ?? shape.getAttribute('strokeweight');
    // Picture shapetypes commonly suppress the outline. Only project a border
    // when the preview explicitly enables or styles its stroke.
    if (enabled == null && on == null && color == null && weight == null) {
      return (color: '', width: 0);
    }
    final rgb = _borderColor(color ?? '000000');
    final width = weight == null ? 1.0 : _points(weight);
    if (rgb == null || width == null || !width.isFinite || width <= 0) {
      return (color: '', width: 0);
    }
    return (color: rgb, width: width);
  }

  static final _rgb = RegExp(r'^#?(?:[a-fA-F0-9]{3}|[a-fA-F0-9]{6})$');

  static String? _borderColor(String color) {
    final value = color.trim();
    if (value.toLowerCase() == 'black') return '000000';
    if (value.toLowerCase() == 'white') return 'FFFFFF';
    return _rgb.hasMatch(value) ? OfficeMarkup.srgb(value) : null;
  }

  static void _writeBorder(XmlElement shape, PictureAdjust picture) {
    final stroke = shape.firstChild('stroke', namespaceUri: _v);
    final color = _borderColor(picture.borderColor);
    final width = picture.borderWidth;
    final enabled = color != null && width.isFinite && width > 0;
    shape.setAttribute('stroked', enabled ? 't' : 'f');
    stroke?.setAttribute('on', enabled ? 't' : 'f');
    if (enabled) {
      final weight = '${_number(width)}pt';
      shape.setAttribute('strokecolor', '#$color');
      shape.setAttribute('strokeweight', weight);
      stroke?.setAttribute('color', '#$color');
      stroke?.setAttribute('weight', weight);
    }
  }

  static bool _sameLook(PictureAdjust a, PictureAdjust b) =>
      a.rotationDeg == b.rotationDeg &&
      a.brightness == b.brightness &&
      a.contrast == b.contrast &&
      a.transparency == b.transparency &&
      a.borderColor == b.borderColor &&
      a.borderWidth == b.borderWidth &&
      a.flipH == b.flipH &&
      a.flipV == b.flipV &&
      a.wrap == b.wrap &&
      a.shadow == b.shadow &&
      a.outerShadow == b.outerShadow;

  static bool _same(Uint8List a, Uint8List? b) {
    if (identical(a, b)) return true;
    if (b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static Map<String, String> _style(XmlElement shape) => {
    for (final part in (shape.getAttribute('style') ?? '').split(';'))
      if (part.indexOf(':') case final colon when colon > 0)
        part.substring(0, colon).trim(): part.substring(colon + 1).trim(),
  };

  static double? _twips(XmlElement element, String name) {
    final value = double.tryParse(
      element.getAttribute(name, namespaceUri: OfficeNamespaces.w) ?? '',
    );
    return value == null ? null : value / 20;
  }

  static double? _points(String? text) {
    final match = RegExp(r'^(-?[\d.]+)\s*([a-z]*)$').firstMatch(text ?? '');
    final value = double.tryParse(match?[1] ?? '');
    final unit = switch (match?[2]) {
      'pt' => 1.0,
      'in' => 72.0,
      'cm' => 72 / 2.54,
      'mm' => 72 / 25.4,
      'pc' => 12.0,
      'px' || '' => .75,
      _ => null,
    };
    return value == null || unit == null ? null : value * unit;
  }

  /// A part of a side, which is written as `16384f`, `.25` or `25%`.
  static double _part(String? text) {
    if (text == null) return 0;
    final (number, unit) = text.endsWith('f')
        ? (text.substring(0, text.length - 1), 65536)
        : text.endsWith('%')
        ? (text.substring(0, text.length - 1), 100)
        : (text, 1);
    final value = (double.tryParse(number) ?? 0) / unit;
    return value.abs() < 1 ? value : 0;
  }

  static String _number(double value) =>
      value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}
