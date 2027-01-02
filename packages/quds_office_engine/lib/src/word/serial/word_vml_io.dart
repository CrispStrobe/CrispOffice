import 'dart:math' as math;

import '../../xml/namespaces.dart';
import '../../xml/xml_node.dart';
import '../../xml/xml_reader.dart' show encodeXmlAttribute, encodeXmlText;
import 'word_object_io.dart';
import 'word_vml_path.dart';

/// Shapes, text boxes and groups as Word wrote them before 2007 (`w:pict`),
/// which the parser of old `.doc` files writes, too.
final class WordVmlIo {
  static const _v = OfficeNamespaces.v;
  static const _w10 = 'urn:schemas-microsoft-com:office:word';
  static const _emu = 12700.0;

  /// The templates (`v:shapetype`) of the part that is read. Shapes may use
  /// those of shapes before them.
  final _types = <String, XmlElement>{};

  /// Text boxes in which the text of others goes on. They stay as they are
  /// together with those.
  final _linked = <String>{};

  /// Forgets what other files had.
  void clear() {
    _types.clear();
    _linked.clear();
  }

  /// [pict] as the `w:drawing` that Word writes now, or null if it has
  /// something that would be lost. Such a one stays in the file as it is.
  String? drawingOf(XmlElement pict) {
    XmlElement? shape;
    var others = false;
    for (final child in pict.childElements) {
      if (child.namespaceUri != _v) {
        others = true;
      } else if (child.localName == 'shapetype') {
        final id = child.getAttribute('id');
        if (id != null) _types[id] = child;
      } else if (shape == null) {
        shape = child;
      } else {
        others = true;
      }
    }
    if (shape == null || others || _cannotBe(shape)) return null;
    try {
      return _drawing(shape);
    } on FormatException {
      return null;
    }
  }

  /// Whether [shape] has something that the drawings read here don't have.
  bool _cannotBe(XmlElement shape) {
    bool yes(String? value) =>
        const {'t', 'true', '1', 'on'}.contains(value?.toLowerCase());
    if (yes(_office(shape, 'hr')) ||
        _office(shape, 'dgmlayout') != null ||
        _office(shape, 'ole') != null ||
        _linked.contains(shape.getAttribute('id')) ||
        _goesOn(shape, shape)) {
      return true;
    }
    for (final child in shape.childElements) {
      switch ((child.namespaceUri, child.localName)) {
        case (_v, 'textpath'):
        case (OfficeNamespaces.o, 'ink' || 'signatureline' || 'diagram'):
          return true;
        case (_v, 'fill')
            when child.attributes.any(
              (one) => one.namespaceUri == OfficeNamespaces.r,
            ):
          return true;
        case (OfficeNamespaces.o, 'extrusion')
            when yes(child.getAttribute('on')):
          return true;
        case (_v, 'textbox'):
          if (_goesOn(child, shape)) return true;
        case (_v, _) when _cannotBe(child):
          return true;
      }
    }
    return false;
  }

  /// Whether the text in [box] of [shape] goes on in another one. Word also
  /// writes the shape itself there, which means that it does not.
  bool _goesOn(XmlElement box, XmlElement shape) {
    final next = WordObjectIo.styleOf(
      box,
    )['mso-next-textbox']?.replaceFirst('#', '');
    if (next == null || next.isEmpty || next == shape.getAttribute('id')) {
      return false;
    }
    _linked.add(next);
    return true;
  }

  static String? _office(XmlElement shape, String name) =>
      shape.getAttribute(name, namespaceUri: OfficeNamespaces.o);

  String _drawing(XmlElement shape) {
    final style = WordObjectIo.styleOf(shape);
    if (style['visibility'] == 'hidden') throw const FormatException('hidden');
    final place = _Box.of(shape, style);
    final part = {
      for (final side in const ['width', 'height'])
        side: (double.tryParse(style['mso-$side-percent'] ?? '') ?? 0) / 1000,
    };
    final size = _element('wp:extent', {
      'cx': _whole(place.width * _emu),
      'cy': _whole(place.height * _emu),
    });
    final name = shape.getAttribute('id') ?? '';
    final about =
        '${_element('wp:docPr', {'id': '1', 'name': name.startsWith('_') ? '' : name, 'descr': shape.getAttribute('alt')})}'
        '<wp:cNvGraphicFramePr/>';
    final isGroup = shape.localName == 'group';
    final graphic =
        '<a:graphic><a:graphicData uri="'
        '${isGroup ? OfficeNamespaces.wpg : OfficeNamespaces.wps}">'
        '${_shape(shape, style, place.scaled(_emu), outer: true)}'
        '</a:graphicData></a:graphic>';
    final root =
        '<w:drawing xmlns:w="${OfficeNamespaces.w}" '
        'xmlns:r="${OfficeNamespaces.r}" xmlns:a="${OfficeNamespaces.a}" '
        'xmlns:wp="${OfficeNamespaces.wp}" xmlns:wps="${OfficeNamespaces.wps}" '
        'xmlns:wpg="${OfficeNamespaces.wpg}" '
        'xmlns:wp14="${OfficeNamespaces.wp14}" '
        'xmlns:pic="${OfficeNamespaces.pic}">';
    if (style['position'] != 'absolute') {
      return '$root<wp:inline distT="0" distB="0" distL="0" distR="0">'
          '$size$about$graphic</wp:inline></w:drawing>';
    }
    final wrap = shape.firstChild('wrap', namespaceUri: _w10);
    String distance(String side, double other) {
      final own = WordObjectIo.points(style['mso-wrap-distance-$side']);
      return _whole(math.max(0, own ?? other) * _emu);
    }

    String position(
      String tag,
      String direction,
      double offset,
      Map<String, String> bases,
      String? anchor,
    ) {
      final align = style['mso-position-$direction'];
      return _element(
        'wp:$tag',
        {
          'relativeFrom':
              bases[style['mso-position-$direction-relative'] ?? anchor] ??
              bases['text'],
        },
        align == null || align == 'absolute'
            ? '<wp:posOffset>${_whole(offset * _emu)}</wp:posOffset>'
            : '<wp:align>${encodeXmlText(align)}</wp:align>',
      );
    }

    final layer = int.tryParse(style['z-index'] ?? '') ?? 0;
    final side = switch (wrap?.getAttribute('side')) {
      'left' => 'left',
      'right' => 'right',
      'largest' => 'largest',
      _ => 'bothSides',
    };
    return '$root${_element('wp:anchor', {
          'distT': distance('top', 0),
          'distB': distance('bottom', 0),
          'distL': distance('left', 9),
          'distR': distance('right', 9),
          'simplePos': '0',
          'relativeHeight': '${layer.abs().clamp(0, 0x7fffffff)}',
          'behindDoc': layer < 0 ? '1' : '0',
          'locked': '0',
          'layoutInCell': const {'f', 'false', '0'}.contains(_office(shape, 'allowincell')) ? '0' : '1',
          'allowOverlap': '1',
        }, '<wp:simplePos x="0" y="0"/>'
            '${position('positionH', 'horizontal', place.left, const {
              ...{'page': 'page', 'margin': 'margin', 'text': 'column'},
              ...{'char': 'character', 'left-margin-area': 'leftMargin'},
              'right-margin-area': 'rightMargin',
              'inner-margin-area': 'insideMargin',
              'outer-margin-area': 'outsideMargin',
            }, wrap?.getAttribute('anchorx'))}'
            '${position('positionV', 'vertical', place.top, const {
              ...{'page': 'page', 'margin': 'margin', 'text': 'paragraph'},
              ...{'line': 'line', 'top-margin-area': 'topMargin'},
              'bottom-margin-area': 'bottomMargin',
              'inner-margin-area': 'insideMargin',
              'outer-margin-area': 'outsideMargin',
            }, wrap?.getAttribute('anchory'))}'
            '$size<wp:effectExtent l="0" t="0" r="0" b="0"/>'
            '${switch (wrap?.getAttribute('type')) {
              'square' => '<wp:wrapSquare wrapText="$side"/>',
              // Without an outline of its own, its box counts.
              'tight' || 'through' => '<wp:wrapSquare wrapText="$side"/>',
              'topAndBottom' => '<wp:wrapTopAndBottom/>',
              _ => '<wp:wrapNone/>',
            }}'
            '$about$graphic'
            '${_relative('H', 'Width', part['width']!, style['mso-width-relative'])}'
            '${_relative('V', 'Height', part['height']!, style['mso-height-relative'])}')}'
        '</w:drawing>';
  }

  static String _relative(
    String tag,
    String side,
    double part,
    String? relative,
  ) {
    if (part <= 0) return '';
    final of = switch (relative) {
      'page' => 'page',
      'left-margin-area' => 'leftMargin',
      'right-margin-area' => 'rightMargin',
      'top-margin-area' => 'topMargin',
      'bottom-margin-area' => 'bottomMargin',
      'inner-margin-area' => 'insideMargin',
      'outer-margin-area' => 'outsideMargin',
      _ => 'margin',
    };
    return '<wp14:sizeRel$tag relativeFrom="$of"><wp14:pct$side>'
        '${(part * 100000).round()}</wp14:pct$side></wp14:sizeRel$tag>';
  }

  /// [shape] at [place], which has the units of what it is in.
  String _shape(
    XmlElement shape,
    Map<String, String> style,
    _Box place, {
    bool outer = false,
  }) {
    final type =
        _types[shape.getAttribute('type')?.replaceFirst('#', '') ?? ''];
    String? value(String name) =>
        shape.getAttribute(name) ?? type?.getAttribute(name);
    XmlElement? part(String name) => shape.firstChild(name, namespaceUri: _v);

    final flip = style['flip'] ?? '';
    final flipH = flip.contains('x') != place.flipH;
    final flipV = flip.contains('y') != place.flipV;
    final turn = _degrees(style['rotation']);
    final at = {
      'rot': turn == 0 ? null : '${((turn % 360) * 60000).round()}',
      'flipH': flipH ? '1' : null,
      'flipV': flipV ? '1' : null,
    };
    final spot =
        '${_element('a:off', outer ? const {'x': '0', 'y': '0'} : {'x': _whole(place.left), 'y': _whole(place.top)})}'
        '${_element('a:ext', {'cx': _whole(place.width), 'cy': _whole(place.height)})}';
    final name = {
      'id': '1',
      'name': shape.getAttribute('id') ?? '',
      'descr': shape.getAttribute('alt'),
    };

    if (shape.localName == 'group') {
      final (left, top) = _pair(shape.getAttribute('coordorigin'), 0);
      final (width, height) = _pair(shape.getAttribute('coordsize'), 1000);
      if (width <= 0 || height <= 0) throw const FormatException('VML group.');
      final children = StringBuffer();
      for (final child in shape.childElements) {
        if (child.namespaceUri != _v) continue;
        final look = WordObjectIo.styleOf(child);
        if (child.localName == 'shapetype') {
          final id = child.getAttribute('id');
          if (id != null) _types[id] = child;
          continue;
        }
        final isPicture = child.getAttribute('type') == '#_x0000_t75';
        // A canvas has its own ground as a picture without one.
        if (look['visibility'] == 'hidden' ||
            isPicture && child.firstChild('imagedata') == null) {
          continue;
        }
        children.write(_shape(child, look, _Box.within(child, look)));
      }
      if (children.isEmpty) throw const FormatException('Empty VML group.');
      final inner =
          '${outer ? '' : _element('wpg:cNvPr', name)}<wpg:cNvGrpSpPr/>'
          '<wpg:grpSpPr>${_element('a:xfrm', at, '$spot'
              '${_element('a:chOff', {'x': _whole(left), 'y': _whole(top)})}'
              '${_element('a:chExt', {'cx': _whole(width), 'cy': _whole(height)})}')}'
          '</wpg:grpSpPr>$children';
      return outer
          ? '<wpg:wgp>$inner</wpg:wgp>'
          : '<wpg:grpSp>$inner</wpg:grpSp>';
    }

    if (part('imagedata') case final image?) {
      final id = image.getAttribute('id', namespaceUri: OfficeNamespaces.r);
      // Alone, it is read as a picture.
      if (id == null || outer) throw const FormatException('VML picture.');
      return '<pic:pic><pic:nvPicPr>${_element('pic:cNvPr', name)}'
          '<pic:cNvPicPr/></pic:nvPicPr><pic:blipFill>'
          '${_element('a:blip', {'r:embed': id})}'
          '${_element('a:srcRect', {
            for (final (to, from) in const [('l', 'cropleft'), ('t', 'croptop'), ('r', 'cropright'), ('b', 'cropbottom')]) to: '${(WordObjectIo.partOf(image.getAttribute(from)) * 100000).round()}',
          })}'
          '<a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr>'
          '${_element('a:xfrm', at, spot)}'
          '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>'
          '</pic:pic>';
    }

    final form = _form(shape, type, value, place);
    final box = part('textbox');
    final content = box?.firstChild(
      'txbxContent',
      namespaceUri: OfficeNamespaces.w,
    );
    final text = content == null
        ? ''
        : '<wps:txbx>'
              '${XmlDocument(root: content.standalone()).toXmlString(declaration: false)}'
              '</wps:txbx>';
    return '<wps:wsp>${outer ? '' : _element('wps:cNvPr', name)}'
        '${form.line ? '<wps:cNvCnPr/>' : '<wps:cNvSpPr/>'}<wps:spPr>'
        '${_element('a:xfrm', at, spot)}${form.xml}'
        '${form.line ? '<a:noFill/>' : _fill(value, part('fill'), type?.firstChild('fill'))}'
        '${_line(value, part('stroke'), type?.firstChild('stroke'))}'
        '${_shadow(part('shadow'))}</wps:spPr>$text'
        '${_body(style, box, text: content != null)}</wps:wsp>';
  }

  static String _body(
    Map<String, String> style,
    XmlElement? box, {
    required bool text,
  }) {
    if (!text) return '<wps:bodyPr/>';
    final own = WordObjectIo.styleOf(box!);
    final insets = (box.getAttribute('inset') ?? '').split(',');
    String? inset(int side) => switch (side < insets.length
        ? WordObjectIo.points(insets[side].trim())
        : null) {
      final value? => _whole(value * _emu),
      null => null,
    };
    final anchor = own['v-text-anchor'] ?? style['v-text-anchor'] ?? 'top';
    final flow = own['layout-flow'] ?? style['layout-flow'] ?? '';
    final other = own['mso-layout-flow-alt'] ?? style['mso-layout-flow-alt'];
    return _element(
      'wps:bodyPr',
      {
        'rot': '0',
        'vert': other == 'bottom-to-top'
            ? 'vert270'
            : flow == 'vertical-ideographic'
            ? 'eaVert'
            : flow == 'vertical'
            ? 'vert'
            : 'horz',
        'wrap': style['mso-wrap-style'] == 'none' ? 'none' : 'square',
        'lIns': inset(0) ?? '91440',
        'tIns': inset(1) ?? '45720',
        'rIns': inset(2) ?? '91440',
        'bIns': inset(3) ?? '45720',
        'anchor': anchor.startsWith('middle')
            ? 'ctr'
            : anchor.startsWith('bottom')
            ? 'b'
            : 't',
        'anchorCtr': anchor.contains('center') ? '1' : '0',
      },
      const {'t', 'true'}.contains(own['mso-fit-shape-to-text'])
          ? '<a:spAutoFit/>'
          : '<a:noAutofit/>',
    );
  }

  static bool _off(String? value) =>
      const {'f', 'false', '0'}.contains(value?.toLowerCase());

  static String _fill(
    String? Function(String name) value,
    XmlElement? own,
    XmlElement? other,
  ) {
    String? of(String name) =>
        own?.getAttribute(name) ?? other?.getAttribute(name);
    if (_off(value('filled')) || _off(of('on'))) return '<a:noFill/>';
    final color = own?.getAttribute('color') ?? value('fillcolor');
    final first = _color(color, 'FFFFFF');
    final firstPart = of('opacity');
    final kind = of('type') ?? 'solid';
    if (kind != 'gradient' && kind != 'gradientradial') {
      return _solid(first, firstPart);
    }
    final second = _color(of('color2'), 'FFFFFF', base: first);
    final secondPart =
        own?.getAttribute('opacity2', namespaceUri: OfficeNamespaces.o) ??
        own?.getAttribute('opacity2');
    final focus = (WordObjectIo.partOf(of('focus'), whole: true)).clamp(-1, 1);
    String stop(double at, {required bool last}) => _element('a:gs', {
      'pos': '${(at * 100000).round()}',
    }, last ? _ink(second, secondPart) : _ink(first, firstPart));
    final List<String> stops;
    if (focus == 0) {
      stops = [stop(0, last: false), stop(1, last: true)];
    } else if (focus.abs() == 1) {
      stops = [stop(0, last: true), stop(1, last: false)];
    } else if (focus > 0) {
      // From one side to the other color and back.
      final at = focus.toDouble();
      stops = [
        stop(0, last: false),
        stop(at, last: true),
        stop(1, last: false),
      ];
    } else {
      final at = -focus.toDouble();
      stops = [stop(0, last: true), stop(at, last: false), stop(1, last: true)];
    }
    if (kind == 'gradientradial') {
      return '<a:gradFill rotWithShape="1"><a:gsLst>${stops.join()}</a:gsLst>'
          '<a:path path="circle"><a:fillToRect l="50000" t="50000" r="50000" '
          'b="50000"/></a:path></a:gradFill>';
    }
    // Here it is counted from below and to the left, there from the left and
    // to the right.
    final angle = (270 - _degrees(of('angle'))) % 360;
    return '<a:gradFill rotWithShape="1"><a:gsLst>${stops.join()}</a:gsLst>'
        '<a:lin ang="${(angle * 60000).round()}" scaled="1"/></a:gradFill>';
  }

  static String _solid(String color, String? part) =>
      '<a:solidFill>${_ink(color, part)}</a:solidFill>';

  static String _ink(String color, String? part) {
    final alpha = part == null ? 1.0 : WordObjectIo.partOf(part, whole: true);
    return _element('a:srgbClr', {
      'val': color,
    }, alpha >= 1 ? '' : '<a:alpha val="${(alpha * 100000).round()}"/>');
  }

  static String _line(
    String? Function(String name) value,
    XmlElement? own,
    XmlElement? other,
  ) {
    String? of(String name) =>
        own?.getAttribute(name) ?? other?.getAttribute(name);
    if (_off(value('stroked')) || _off(of('on'))) {
      return '<a:ln><a:noFill/></a:ln>';
    }
    final weight = own?.getAttribute('weight') ?? value('strokeweight');
    // A number alone means thousandths of a millimeter in old files.
    final width = weight == null
        ? .75
        : double.tryParse(weight) == null
        ? WordObjectIo.points(weight) ?? .75
        : double.parse(weight) / _emu;
    String end(String tag, String name) {
      final kind = switch (of('${name}arrow')) {
        'block' => 'triangle',
        'classic' => 'stealth',
        'diamond' => 'diamond',
        'oval' => 'oval',
        'open' => 'arrow',
        _ => null,
      };
      if (kind == null) return '';
      return _element('a:$tag', {
        'type': kind,
        'w': switch (of('${name}arrowwidth')) {
          'narrow' => 'sm',
          'wide' => 'lg',
          _ => 'med',
        },
        'len': switch (of('${name}arrowlength')) {
          'short' => 'sm',
          'long' => 'lg',
          _ => 'med',
        },
      });
    }

    final dash = switch (of('dashstyle')) {
      'shortdash' || '3 1' => 'sysDash',
      'shortdot' || '1 1' => 'sysDot',
      'shortdashdot' || '3 1 1 1' => 'sysDashDot',
      'shortdashdotdot' || '3 1 1 1 1 1' => 'sysDashDotDot',
      'dot' || '1 3' => 'dot',
      'dash' || '4 3' => 'dash',
      'longdash' || '8 3' => 'lgDash',
      'dashdot' || '4 3 1 3' => 'dashDot',
      'longdashdot' || '8 3 1 3' => 'lgDashDot',
      'longdashdotdot' || '8 3 1 3 1 3' => 'lgDashDotDot',
      null || 'solid' || '' => null,
      _ => 'dash',
    };
    return _element(
      'a:ln',
      {
        'w': _whole(width.clamp(0, 1584) * _emu),
        'cap': switch (of('endcap')) {
          'round' => 'rnd',
          'square' => 'sq',
          _ => null,
        },
        'cmpd': switch (of('linestyle')) {
          'thinthin' || 'thinThin' => 'dbl',
          'thinthick' || 'thinThick' => 'thinThick',
          'thickthin' || 'thickThin' => 'thickThin',
          'thickbetweenthin' || 'thickBetweenThin' => 'tri',
          _ => null,
        },
      },
      '${_solid(_color(own?.getAttribute('color') ?? value('strokecolor'), '000000'), of('opacity'))}'
          '${dash == null ? '' : '<a:prstDash val="$dash"/>'}'
          '${switch (of('joinstyle')) {
            'miter' => '<a:miter lim="800000"/>',
            'bevel' => '<a:bevel/>',
            _ => '<a:round/>',
          }}'
          '${end('headEnd', 'start')}${end('tailEnd', 'end')}',
    );
  }

  static String _shadow(XmlElement? shadow) {
    if (shadow == null ||
        !const {'t', 'true', '1'}.contains(shadow.getAttribute('on')) ||
        (shadow.getAttribute('type') ?? 'single') != 'single') {
      return '';
    }
    final parts = (shadow.getAttribute('offset') ?? '').split(',');
    double away(int at) =>
        (at < parts.length ? WordObjectIo.points(parts[at].trim()) : null) ?? 2;
    final (x, y) = (away(0), away(1));
    return _element(
      'a:effectLst',
      const {},
      _element(
        'a:outerShdw',
        {
          'dist': _whole(math.sqrt(x * x + y * y) * _emu),
          'dir':
              '${((math.atan2(y, x) * 180 / math.pi) % 360 * 60000).round()}',
          'algn': 'ctr',
          'rotWithShape': '0',
        },
        _ink(
          _color(shadow.getAttribute('color'), '808080'),
          shadow.getAttribute('opacity'),
        ),
      ),
    );
  }

  ({String xml, bool line}) _form(
    XmlElement shape,
    XmlElement? type,
    String? Function(String name) value,
    _Box place,
  ) {
    String preset(String name, [String guides = '']) =>
        '<a:prstGeom prst="$name"><a:avLst>$guides</a:avLst></a:prstGeom>';
    switch (shape.localName) {
      case 'rect':
        return (xml: preset('rect'), line: false);
      case 'oval':
        return (xml: preset('ellipse'), line: false);
      case 'line':
        return (xml: preset('line'), line: true);
      case 'roundrect':
        final part = WordObjectIo.partOf(
          shape.getAttribute('arcsize') ?? '.2',
          whole: true,
        );
        final size = (part * 100000).round().clamp(0, 50000);
        return (
          xml: preset('roundRect', '<a:gd name="adj" fmla="val $size"/>'),
          line: false,
        );
      case 'shape' || 'polyline':
        break;
      default:
        throw const FormatException('VML shape.');
    }
    final number =
        int.tryParse(
          RegExp(
                r'_x0000_t(\d+)$',
              ).firstMatch(shape.getAttribute('type') ?? '')?[1] ??
              (type == null ? null : _office(type, 'spt')) ??
              '',
        ) ??
        0;
    final own = shape.getAttribute('path');
    final changed = (shape.getAttribute('adj') ?? '').split(',');
    final adjusted = changed.any((one) => one.isNotEmpty);
    if (own == null && shape.localName == 'shape') {
      if (_simple[number] case final name?) {
        return (xml: preset(name), line: number == 20 || number == 32);
      }
      if (_adjusted(number, changed, place) case (final name, final values)?) {
        return (
          xml: preset(
            name,
            [
              for (final (index, value) in values.indexed)
                '<a:gd name="adj${values.length == 1 ? '' : index + 1}" '
                    'fmla="val ${_whole(math.max(0, value) * 100000)}"/>',
            ].join(),
          ),
          line: false,
        );
      }
    }
    final String path;
    var (left, top) = _pair(value('coordorigin'), 0);
    var (width, height) = _pair(value('coordsize'), 1000);
    if (shape.localName == 'polyline') {
      final points = [
        for (final part in (shape.getAttribute('points') ?? '').split(
          RegExp(r'[\s,]+'),
        ))
          if (part.isNotEmpty) ?WordObjectIo.points(part),
      ];
      if (points.length < 4 || points.length.isOdd) {
        throw const FormatException('VML points.');
      }
      (left, top) = (place.left, place.top);
      (width, height) = (place.width, place.height);
      // The box of these points is in EMU here if it is not in a group.
      final unit = place.unit;
      path =
          'm${[for (final (index, point) in points.indexed) '${(point * unit).round()}${index == 1 ? 'l' : ','}'].join()}e';
    } else {
      final drawn = own ?? type?.getAttribute('path');
      if (drawn == null || drawn.isEmpty) {
        final name = _presets[number];
        if (name == null || adjusted) throw const FormatException('VML form.');
        return (xml: preset(name), line: false);
      }
      path = drawn;
    }
    if (width <= 0 || height <= 0) throw const FormatException('VML form.');
    final more =
        shape.firstChild('path', namespaceUri: _v) ??
        type?.firstChild('path', namespaceUri: _v);
    final limit = more?.getAttribute('limo');
    final usual = (type?.getAttribute('adj') ?? '').split(',');
    final outline = WordVmlPath(
      path,
      left: left,
      top: top,
      width: width,
      height: height,
      formulas: [
        for (final one
            in (shape.firstChild('formulas', namespaceUri: _v) ??
                        type?.firstChild('formulas', namespaceUri: _v))
                    ?.childElements ??
                const <XmlElement>[])
          one.getAttribute('eqn') ?? '',
      ],
      adjustments: [
        for (var i = 0; i < math.max(changed.length, usual.length); i++)
          double.tryParse(i < changed.length ? changed[i].trim() : '') ??
              double.tryParse(i < usual.length ? usual[i].trim() : '') ??
              0,
      ],
      limit: limit == null ? null : _pair(limit, 0),
      aspect: place.height > 0 && place.width > 0
          ? place.width / place.height
          : 1,
    );
    final drawing = outline.toDrawing();
    if (drawing.isEmpty) throw const FormatException('VML path.');
    final space = more?.getAttribute('textboxrect');
    final List<double> rect;
    if (space == null || space.isEmpty) {
      rect = [0, 0, outline.width, outline.height];
    } else {
      rect = outline.rect(space);
    }
    // The rectangle counts in the units of the shape, not in those of a path.
    String side(double value, double of, double size) =>
        _whole(value / of * size);
    return (
      xml:
          '<a:custGeom><a:avLst/><a:gdLst/><a:ahLst/><a:cxnLst/>'
          '${_element('a:rect', {'l': side(rect[0], outline.width, place.width), 't': side(rect[1], outline.height, place.height), 'r': side(rect[2], outline.width, place.width), 'b': side(rect[3], outline.height, place.height)})}'
          '<a:pathLst>$drawing</a:pathLst></a:custGeom>',
      line: false,
    );
  }

  /// The form for the old [number] with its values as parts, if they can be
  /// told from the [changed] ones, which count in 21600 to a side.
  static (String, List<double>)? _adjusted(
    int number,
    List<String> changed,
    _Box place,
  ) {
    final (width, height) = (place.width, place.height);
    final short = math.min(width, height);
    if (short <= 0) return null;
    double at(int index, int usual) =>
        (index < changed.length
            ? double.tryParse(changed[index].trim()) ?? usual.toDouble()
            : usual.toDouble()) /
        21600;
    // Today's values are parts of the shorter side.
    final (wide, high) = (width / short, height / short);
    return switch (number) {
      2 => ('roundRect', [at(0, 3600)]),
      5 => ('triangle', [at(0, 10800)]),
      7 => ('parallelogram', [at(0, 5400) * wide]),
      13 => ('rightArrow', [1 - 2 * at(1, 5400), (1 - at(0, 16200)) * wide]),
      15 => ('homePlate', [(1 - at(0, 16200)) * wide]),
      16 => ('cube', [at(0, 5400)]),
      22 => ('can', [at(0, 5400) * high]),
      55 => ('chevron', [(1 - at(0, 16200)) * wide]),
      66 => ('leftArrow', [1 - 2 * at(1, 5400), at(0, 5400) * wide]),
      67 => ('downArrow', [1 - 2 * at(1, 5400), (1 - at(0, 16200)) * high]),
      68 => ('upArrow', [1 - 2 * at(1, 5400), at(0, 5400) * high]),
      69 => ('leftRightArrow', [1 - 2 * at(1, 5400), at(0, 4320) * wide]),
      70 => ('upDownArrow', [1 - 2 * at(0, 5400), at(1, 4320) * high]),
      _ => null,
    };
  }

  /// The forms that are the same in every size, by their old numbers.
  static const _simple = {
    ...{0: 'rect', 1: 'rect', 3: 'ellipse', 4: 'diamond', 6: 'rtTriangle'},
    ...{20: 'line', 32: 'straightConnector1', 202: 'rect'},
    ...{109: 'flowChartProcess', 110: 'flowChartDecision'},
    ...{111: 'flowChartInputOutput', 112: 'flowChartPredefinedProcess'},
    ...{113: 'flowChartInternalStorage', 114: 'flowChartDocument'},
    ...{115: 'flowChartMultidocument', 116: 'flowChartTerminator'},
    ...{117: 'flowChartPreparation', 118: 'flowChartManualInput'},
    ...{119: 'flowChartManualOperation', 120: 'flowChartConnector'},
    ...{121: 'flowChartPunchedCard', 122: 'flowChartPunchedTape'},
    ...{123: 'flowChartSummingJunction', 124: 'flowChartOr'},
    ...{125: 'flowChartCollate', 126: 'flowChartSort'},
    ...{127: 'flowChartExtract', 128: 'flowChartMerge'},
    ...{130: 'flowChartOnlineStorage', 131: 'flowChartMagneticTape'},
    ...{132: 'flowChartMagneticDisk', 133: 'flowChartMagneticDrum'},
    ...{134: 'flowChartDisplay', 135: 'flowChartDelay'},
    ...{177: 'flowChartOffpageConnector'},
  };

  /// Forms to use when a file does not say how these numbers are drawn.
  static const _presets = {
    ...{9: 'hexagon', 10: 'octagon', 11: 'plus', 12: 'star5', 21: 'plaque'},
    ...{23: 'donut', 56: 'pentagon', 57: 'noSmoking', 58: 'star8'},
    ...{59: 'star16', 60: 'star32', 61: 'wedgeRectCallout'},
    ...{62: 'wedgeRoundRectCallout', 63: 'wedgeEllipseCallout', 64: 'wave'},
    ...{65: 'foldedCorner', 71: 'irregularSeal1', 72: 'irregularSeal2'},
    ...{73: 'lightningBolt', 74: 'heart'},
    ...{76: 'quadArrow', 84: 'bevel', 85: 'leftBracket', 86: 'rightBracket'},
    ...{87: 'leftBrace', 88: 'rightBrace', 92: 'star24'},
    ...{93: 'stripedRightArrow', 94: 'notchedRightArrow', 95: 'blockArc'},
    ...{96: 'smileyFace', 97: 'verticalScroll', 98: 'horizontalScroll'},
    ...{106: 'cloudCallout', 176: 'flowChartAlternateProcess', 183: 'sun'},
    ...{184: 'moon', 185: 'bracketPair', 186: 'bracePair', 187: 'star4'},
  };

  /// The element [tag], whose attributes are the ones that have a value.
  static String _element(
    String tag,
    Map<String, String?> attributes, [
    String body = '',
  ]) {
    final start = [
      '<$tag',
      for (final MapEntry(:key, :value) in attributes.entries)
        if (value != null) ' $key="${encodeXmlAttribute(value)}"',
    ].join();
    return body.isEmpty ? '$start/>' : '$start>$body</$tag>';
  }

  static String _whole(double value) {
    if (!value.isFinite || value.abs() > 0x7fffffff) {
      throw const FormatException('VML size.');
    }
    return '${value.round()}';
  }

  static (double, double) _pair(String? text, double other) {
    final parts = (text ?? '').split(',');
    double at(int index) => index < parts.length
        ? double.tryParse(parts[index].trim()) ?? (text == null ? other : 0)
        : other;
    return (at(0), at(1));
  }

  /// An angle, as `45`, or as `2949120f` in parts of a degree.
  static double _degrees(String? text) {
    final match = RegExp(
      r'^(-?[\d.]+)\s*(fd|f|deg)?$',
    ).firstMatch((text ?? '').trim());
    final value = double.tryParse(match?[1] ?? '') ?? 0;
    return match?[2]?.startsWith('f') ?? false ? value / 65536 : value;
  }

  /// A color as RRGGBB. [base] is the one that `fill` means.
  static String _color(String? text, String other, {String? base}) {
    final name = (text ?? '').trim().toLowerCase().split(RegExp(r'\s')).first;
    final hex = RegExp(r'^#([0-9a-f]{3}|[0-9a-f]{6})$').firstMatch(name)?[1];
    if (hex != null) {
      return (hex.length == 6
              ? hex
              : [for (final c in hex.split('')) '$c$c'].join())
          .toUpperCase();
    }
    if (name == 'fill' && base != null) {
      final change = RegExp(
        r'(darken|lighten)\((\d+)\)',
      ).firstMatch(text!.toLowerCase());
      final part = (int.tryParse(change?[2] ?? '') ?? 255).clamp(0, 255) / 255;
      return [
        for (var i = 0; i < 6; i += 2)
          switch (int.parse(base.substring(i, i + 2), radix: 16)) {
            final one when change?[1] == 'lighten' =>
              (255 - (255 - one) * part).round(),
            final one => (one * part).round(),
          }.toRadixString(16).padLeft(2, '0'),
      ].join().toUpperCase();
    }
    return _names[name] ?? other;
  }

  static const _names = {
    ...{'black': '000000', 'white': 'FFFFFF', 'red': 'FF0000'},
    ...{'green': '008000', 'blue': '0000FF', 'yellow': 'FFFF00'},
    ...{'aqua': '00FFFF', 'fuchsia': 'FF00FF', 'gray': '808080'},
    ...{'silver': 'C0C0C0', 'maroon': '800000', 'navy': '000080'},
    ...{'olive': '808000', 'purple': '800080', 'teal': '008080'},
    ...{'lime': '00FF00', 'window': 'FFFFFF', 'windowtext': '000000'},
    ...{'orange': 'FFA500', 'buttonface': 'F0F0F0', 'infobackground': 'FFFFE1'},
  };
}

/// Where a shape is, in points, EMU, or the units of its group.
final class _Box {
  const _Box(
    this.left,
    this.top,
    this.width,
    this.height, {
    this.flipH = false,
    this.flipV = false,
    this.unit = 1,
  });

  /// The box of a shape on the page.
  factory _Box.of(XmlElement shape, Map<String, String> style) =>
      _ends(shape, WordObjectIo.points) ??
      _Box(
        WordObjectIo.points(style['margin-left'] ?? style['left']) ?? 0,
        WordObjectIo.points(style['margin-top'] ?? style['top']) ?? 0,
        _size(WordObjectIo.points(style['width'])),
        _size(WordObjectIo.points(style['height'])),
      );

  /// The box of a shape in a group.
  factory _Box.within(XmlElement shape, Map<String, String> style) {
    double? number(String? text) => double.tryParse(
      RegExp(r'^-?[\d.]+').firstMatch((text ?? '').trim())?[0] ?? '',
    );
    return _ends(shape, number) ??
        _Box(
          number(style['left'] ?? style['margin-left']) ?? 0,
          number(style['top'] ?? style['margin-top']) ?? 0,
          _size(number(style['width'])),
          _size(number(style['height'])),
        );
  }

  final double left;
  final double top;
  final double width;
  final double height;
  final bool flipH;
  final bool flipV;

  /// How many of these units the file has for one of its own.
  final double unit;

  _Box scaled(double by) => _Box(
    left * by,
    top * by,
    width * by,
    height * by,
    flipH: flipH,
    flipV: flipV,
    unit: by,
  );

  static double _size(double? value) {
    if (value == null || value < 0) throw const FormatException('VML size.');
    return value;
  }

  /// The box of a line or of points, which have no size of their own.
  static _Box? _ends(XmlElement shape, double? Function(String text) read) {
    final text = switch (shape.localName) {
      'line' =>
        '${shape.getAttribute('from') ?? '0,0'},'
            '${shape.getAttribute('to') ?? '10,10'}',
      'polyline' => shape.getAttribute('points') ?? '',
      _ => null,
    };
    if (text == null) return null;
    final values = [
      for (final part in text.split(RegExp(r'[\s,]+')))
        if (part.isNotEmpty) read(part) ?? 0,
    ];
    if (values.length < 4) throw const FormatException('VML line.');
    final across = [for (var i = 0; i + 1 < values.length; i += 2) values[i]];
    final down = [for (var i = 1; i < values.length; i += 2) values[i]];
    final (left, top) = (across.reduce(math.min), down.reduce(math.min));
    final line = shape.localName == 'line';
    return _Box(
      left,
      top,
      across.reduce(math.max) - left,
      down.reduce(math.max) - top,
      flipH: line && across[1] < across[0],
      flipV: line && down[1] < down[0],
    );
  }
}
