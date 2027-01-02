import 'dart:math' as math;

import '../../sheet/legacy/ods_shapes.dart';
import '../../xml/xml_node.dart';
import '../../xml/xml_reader.dart' show encodeXmlAttribute, encodeXmlText;

const odtOffice = 'urn:oasis:names:tc:opendocument:xmlns:office:1.0';
const odtText = 'urn:oasis:names:tc:opendocument:xmlns:text:1.0';
const odtStyle = 'urn:oasis:names:tc:opendocument:xmlns:style:1.0';
const odtTable = 'urn:oasis:names:tc:opendocument:xmlns:table:1.0';
const odtDraw = 'urn:oasis:names:tc:opendocument:xmlns:drawing:1.0';
const odtSvg = 'urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0';
const odtLoext =
    'urn:org:documentfoundation:names:experimental:office:xmlns:loext:1.0';

/// Word elements by their names. They are written in the order of the schema.
typedef WordProperties = Map<String, String>;

/// The attributes of OpenDocument properties by their local names.
typedef OdtValues = Map<String, String>;

/// One element with the prefix `w`, unless [name] has another one.
String wordElement(
  String name, [
  Map<String, Object?> attributes = const {},
  String body = '',
]) {
  final tag = name.contains(':') ? name : 'w:$name';
  final out = StringBuffer('<$tag');
  attributes.forEach((name, value) {
    if (value == null) return;
    out.write(
      ' ${name.contains(':') ? name : 'w:$name'}='
      '"${encodeXmlAttribute('$value')}"',
    );
  });
  return body.isEmpty ? '$out/>' : '$out>$body</$tag>';
}

/// The element [name] with text in it, whose blanks stay.
String wordText(String name, String text) =>
    '<w:$name xml:space="preserve">${encodeXmlText(text)}</w:$name>';

/// How text looks: what it has of its own, and all that holds for it.
final class OdtTextLook {
  const OdtTextLook(this.own, this.all);

  final WordProperties own;
  final OdtValues all;
}

/// How a paragraph looks.
final class OdtParagraphLook {
  OdtParagraphLook({
    required this.properties,
    required this.text,
    required this.values,
    required this.rightToLeft,
    required this.ownIndent,
    this.master,
    this.list,
  });

  final WordProperties properties;
  final OdtTextLook text;
  final OdtValues values;
  final bool rightToLeft;

  /// Whether it says itself where its lines begin, which goes before a list.
  final bool ownIndent;

  /// The pages that begin with it, and the list that its style is in.
  final String? master, list;
}

/// The styles of an OpenDocument text as those of Word. Anything that Word has
/// no word for is left out; nothing is refused.
final class OdtDocxStyles {
  /// Whether `start` and `end` are the left and the right side of the page also
  /// where text goes from right to left, as LibreOffice means them.
  final bool physical;

  OdtDocxStyles(
    XmlElement content,
    XmlElement? styles, {
    this.physical = false,
  }) {
    for (final (root, inStyles) in [
      (content, false),
      if (styles != null) (styles, true),
    ]) {
      for (final part in root.childElements) {
        switch (part.localName) {
          case 'font-face-decls':
            for (final font in part.childElements) {
              final name = of(font, 'name', odtStyle);
              final family = _family(of(font, 'font-family', odtSvg));
              if (name != null && family != null) fonts[name] ??= family;
            }
          case 'styles':
            _collect(part, _named);
          case 'automatic-styles':
            _collect(part, _automatic[inStyles]!);
          case 'master-styles':
            for (final page in part.childElements) {
              final name = of(page, 'name', odtStyle);
              if (page.localName == 'master-page' && name != null) {
                masters[name] = page;
              }
            }
        }
      }
    }
    for (final family in const ['paragraph', 'text']) {
      for (final MapEntry(:key, value: node) in _named.entries) {
        if (key.startsWith('$family/') && node.localName == 'style') {
          _nameStyle(key, family, node);
        }
      }
    }
  }

  final _named = <String, XmlElement>{};
  final _automatic = {
    false: <String, XmlElement>{},
    true: <String, XmlElement>{},
  };
  final fonts = <String, String>{};
  final masters = <String, XmlElement>{};
  final _ids = <String, String>{};
  final _wordNames = <String, String>{};
  final _resolved = <String, OdtValues>{};

  /// The attribute [name] of [node].
  static String? of(XmlElement node, String name, String namespace) =>
      node.getAttribute(name, namespaceUri: namespace);

  static void _collect(XmlElement parent, Map<String, XmlElement> into) {
    for (final node in parent.childElements) {
      final name = of(node, 'name', odtStyle);
      final key = switch (node.localName) {
        'style' when name != null => '${of(node, 'family', odtStyle)}/$name',
        'default-style' => '${of(node, 'family', odtStyle)}/',
        'list-style' when name != null => 'list/$name',
        'outline-style' => 'outline/',
        'page-layout' when name != null => 'page/$name',
        'notes-configuration' => 'notes/${of(node, 'note-class', odtText)}',
        _ => null,
      };
      if (key != null) into[key] = node;
    }
  }

  /// The styles for shapes in the text, or in headers if [inStyles].
  Map<String, XmlElement> drawingStyles({required bool inStyles}) => {
    for (final source in [_named, _automatic[inStyles]!])
      for (final MapEntry(:key, :value) in source.entries)
        key.replaceFirst('/', ':'): value,
  };

  XmlElement? find(String key, {bool inStyles = false}) =>
      _automatic[inStyles]![key] ?? _named[key];

  // Names of Word ------------------------------------------------------------

  static const _wordStyles = {
    'Standard': ('Normal', 'Normal'),
    'Text body': ('BodyText', 'Body Text'),
    'Title': ('Title', 'Title'),
    'Subtitle': ('Subtitle', 'Subtitle'),
    'Header': ('Header', 'header'),
    'Footer': ('Footer', 'footer'),
    'Footnote': ('FootnoteText', 'footnote text'),
    'Endnote': ('EndnoteText', 'endnote text'),
    'Caption': ('Caption', 'caption'),
    'caption': ('Caption', 'caption'),
    'Quotations': ('Quote', 'Quote'),
    'Internet link': ('Hyperlink', 'Hyperlink'),
    'Footnote anchor': ('FootnoteReference', 'footnote reference'),
    'Endnote anchor': ('EndnoteReference', 'endnote reference'),
    'Strong Emphasis': ('Strong', 'Strong'),
    'Emphasis': ('Emphasis', 'Emphasis'),
  };
  static final _heading = RegExp(r'^Heading ([1-9])$');
  static final _contents = RegExp(r'^Contents ([1-9])$');

  static String _decoded(String name) =>
      name.replaceAllMapped(RegExp('_([0-9a-f]{1,6})_'), (match) {
        final code = int.parse(match[1]!, radix: 16);
        return code > 0 && code <= 0x10ffff && (code < 0xd800 || code > 0xdfff)
            ? String.fromCharCode(code)
            : match[0]!;
      });

  void _nameStyle(String key, String family, XmlElement node) {
    final name =
        of(node, 'display-name', odtStyle) ??
        _decoded(key.substring(family.length + 1));
    final heading = _heading.firstMatch(name)?[1];
    final contents = _contents.firstMatch(name)?[1];
    final (id, word) = family == 'paragraph' && heading != null
        ? ('Heading$heading', 'heading $heading')
        : family == 'paragraph' && contents != null
        ? ('TOC$contents', 'toc $contents')
        : _wordStyles[name] ??
              (
                name.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), ''),
                name,
              );
    String free(String wish, Iterable<String> taken) {
      final used = {for (final one in taken) one.toLowerCase()};
      var result = wish;
      for (var n = 2; used.contains(result.toLowerCase()); n++) {
        result = '$wish$n';
      }
      return result;
    }

    _ids[key] = free(id.isEmpty ? 'Style' : id, _ids.values);
    _wordNames[key] = free(word, _wordNames.values);
  }

  /// The Word style for the style [name] of a [family].
  String? idOf(String family, String name) => _ids['$family/$name'];

  // Values -------------------------------------------------------------------

  static const _sides = ['top', 'left', 'bottom', 'right'];

  /// The attributes of the properties for a [kind] in the style [node], where
  /// those for all sides are said of each.
  static OdtValues valuesOf(XmlElement? node, String kind) {
    final properties = node?.firstChild(
      '$kind-properties',
      namespaceUri: odtStyle,
    );
    final result = <String, String>{};
    if (properties == null) return result;
    for (final attribute in properties.attributes) {
      if (attribute.prefix == 'xmlns') continue;
      if (attribute.namespaceUri == odtLoext) {
        result.putIfAbsent(attribute.localName, () => attribute.value);
      } else {
        result[attribute.localName] = attribute.value;
      }
    }
    for (final all in const ['margin', 'padding', 'border']) {
      final value = result.remove(all);
      if (value == null) continue;
      for (final side in _sides) {
        result.putIfAbsent('$all-$side', () => value);
      }
    }
    return result;
  }

  /// The style nodes from the one that [name] is based on to itself. Names
  /// that are missing end the chain.
  List<XmlElement> chain(String family, String? name, {bool inStyles = false}) {
    final nodes = <XmlElement>[];
    final seen = <XmlElement>{};
    var next = name;
    while (next != null && next.isNotEmpty) {
      final node = find('$family/$next', inStyles: inStyles);
      if (node == null || !seen.add(node)) break;
      nodes.add(node);
      next = of(node, 'parent-style-name', odtStyle);
    }
    return nodes.reversed.toList();
  }

  bool _isNamed(String family, XmlElement node) =>
      identical(_named['$family/${of(node, 'name', odtStyle)}'], node);

  /// All that holds for the style [name], also by default.
  OdtValues resolved(
    String family,
    String? name,
    String kind, {
    bool inStyles = false,
  }) => _resolved.putIfAbsent('$family/$name/$kind/$inStyles', () {
    var result = valuesOf(_named['$family/'], kind);
    for (final node in chain(family, name, inStyles: inStyles)) {
      result = _merged(result, valuesOf(node, kind), kind);
    }
    return result;
  });

  static OdtValues _merged(OdtValues base, OdtValues own, String kind) {
    if (own.isEmpty) return base;
    final result = {...base, ...own};
    if (kind != 'text') return result;
    for (final suffix in const ['', '-asian', '-complex']) {
      final name = 'font-size$suffix';
      final size = own[name];
      if (size != null && size.endsWith('%')) {
        final part = percent(size) ?? 1;
        result[name] = '${(points(base[name]) ?? 12) * part}pt';
      }
      // One of both says what the letters are.
      if (own.containsKey('font-name$suffix') &&
          !own.containsKey('font-family$suffix')) {
        result.remove('font-family$suffix');
      } else if (own.containsKey('font-family$suffix') &&
          !own.containsKey('font-name$suffix')) {
        result.remove('font-name$suffix');
      }
    }
    return result;
  }

  // Measures -----------------------------------------------------------------

  /// A length in points.
  static double? points(String? value) {
    final pixels = OdsShapes.length(value);
    return pixels == null || !pixels.isFinite ? null : pixels * 72 / 96;
  }

  /// A length in twentieths of a point.
  static int? twips(String? value) {
    final length = points(value);
    return length == null || length.abs() > 50000
        ? null
        : (length * 20).round();
  }

  /// `50%` as a part of one.
  static double? percent(String? value) {
    if (value == null || !value.trim().endsWith('%')) return null;
    final number = double.tryParse(value.trim().replaceFirst('%', ''));
    return number == null || !number.isFinite ? null : number / 100;
  }

  /// A color as Word has it.
  static String? color(String? value) {
    final match = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(value ?? '');
    return match?[1]!.toUpperCase();
  }

  static String? _family(String? value) {
    final first = (value ?? '').split(',').first.trim();
    final name = first.replaceAll(RegExp(r'''^["']|["']$'''), '').trim();
    return name.isEmpty ? null : name;
  }

  static const _lines = {
    'solid': 'single',
    'double': 'double',
    'double-thin': 'double',
    'dotted': 'dotted',
    'dashed': 'dashed',
    'fine-dashed': 'dashSmallGap',
    'dash-dot': 'dotDash',
    'dash-dot-dot': 'dotDotDash',
    'groove': 'threeDEngrave',
    'ridge': 'threeDEmboss',
    'inset': 'inset',
    'outset': 'outset',
  };

  /// How thick the line [value] is, in twips, if it is one.
  static int? borderWidth(String? value) {
    final parts = (value ?? '').trim().split(RegExp(r'\s+'));
    return parts.any(_lines.containsKey)
        ? parts.map(twips).nonNulls.firstOrNull
        : null;
  }

  /// The line [value] as the border of a [side].
  static String border(String side, String? value, {String? widths, int? gap}) {
    var (style, size, ink) = ('none', 4, 'auto');
    for (final part in (value ?? '').trim().split(RegExp(r'\s+'))) {
      if (_lines[part] case final line?) {
        style = line;
      } else if (color(part) case final rgb?) {
        ink = rgb;
      } else if (points(part) case final width?) {
        size = (width * 8).round().clamp(2, 96);
      }
    }
    if (style == 'none') return wordElement(side, {'val': 'nil'});
    if (style == 'double') {
      // Word has the width of one of the two lines.
      final one = points((widths ?? '').trim().split(RegExp(r'\s+')).first);
      size = (one == null ? size / 3 : one * 8).round().clamp(2, 96);
    }
    return wordElement(side, {
      'val': style,
      'sz': size,
      'space': gap ?? 0,
      'color': ink,
    });
  }

  // Text ---------------------------------------------------------------------

  static const _textOrder = [
    ...['rStyle', 'rFonts', 'b', 'bCs', 'i', 'iCs', 'caps', 'smallCaps'],
    ...['strike', 'dstrike', 'outline', 'shadow', 'emboss', 'imprint'],
    ...['noProof', 'vanish', 'color', 'spacing', 'w', 'kern', 'position'],
    ...['sz', 'szCs', 'highlight', 'u', 'shd', 'vertAlign', 'rtl', 'cs'],
    ...['em', 'lang'],
  ];

  static String _ordered(WordProperties properties, List<String> order) =>
      [for (final name in order) ?properties[name]].join();

  /// `w:rPr` with [properties], or nothing without any.
  static String runProperties(WordProperties properties) {
    final body = _ordered(properties, _textOrder);
    return body.isEmpty ? '' : '<w:rPr>$body</w:rPr>';
  }

  static String _onOff(String name, bool value) =>
      wordElement(name, {if (!value) 'val': '0'});

  static bool isBold(String? value) =>
      value == 'bold' || (int.tryParse(value ?? '') ?? 400) >= 600;
  static bool isItalic(String? value) =>
      value == 'italic' || value == 'oblique';

  /// What the values [own] of a style are for Word, where [all] hold.
  WordProperties textProperties(OdtValues own, OdtValues all) {
    final result = <String, String>{};
    String? font(String suffix) {
      final name = own['font-name$suffix'];
      if (name != null && name.isNotEmpty) return fonts[name] ?? name;
      return _family(own['font-family$suffix']);
    }

    final (western, asian, complex) = (
      font(''),
      font('-asian'),
      font('-complex'),
    );
    if (western != null || asian != null || complex != null) {
      result['rFonts'] = wordElement('rFonts', {
        'ascii': western,
        'hAnsi': western,
        'eastAsia': asian,
        'cs': complex,
      });
    }
    void flag(String from, String to, bool Function(String) test) {
      final value = own[from];
      if (value != null) result[to] = _onOff(to, test(value));
    }

    flag('font-weight', 'b', isBold);
    flag('font-weight-complex', 'bCs', isBold);
    flag('font-style', 'i', isItalic);
    flag('font-style-complex', 'iCs', isItalic);
    flag('text-transform', 'caps', (value) => value == 'uppercase');
    flag('font-variant', 'smallCaps', (value) => value == 'small-caps');
    flag('text-outline', 'outline', (value) => value == 'true');
    flag('text-shadow', 'shadow', (value) => value != 'none');
    flag('display', 'vanish', (value) => value == 'none');
    if (own['font-relief'] case final relief?) {
      result['emboss'] = _onOff('emboss', relief == 'embossed');
      result['imprint'] = _onOff('imprint', relief == 'engraved');
    }
    final through = own['text-line-through-style'];
    final kind = own['text-line-through-type'];
    if (through != null || kind != null) {
      final on = (through ?? kind) != 'none' && kind != 'none';
      result['strike'] = _onOff('strike', on && kind != 'double');
      if (on && kind == 'double') result['dstrike'] = '<w:dstrike/>';
    }
    final window = own['use-window-font-color'] == 'true';
    final ink = window ? 'auto' : color(own['color']);
    if (ink != null) result['color'] = wordElement('color', {'val': ink});
    if (own['letter-spacing'] case final spacing?) {
      final value = spacing == 'normal' ? 0 : twips(spacing);
      if (value != null) {
        result['spacing'] = wordElement('spacing', {'val': value});
      }
    }
    if (percent(own['text-scale']) case final scale?) {
      result['w'] = wordElement('w', {
        'val': (scale * 100).round().clamp(1, 600),
      });
    }
    if (own['letter-kerning'] case final kerning?) {
      result['kern'] = wordElement('kern', {'val': kerning == 'true' ? 1 : 0});
    }
    int? size(String suffix) => own.containsKey('font-size$suffix')
        ? switch (points(all['font-size$suffix'])) {
            final value? => (value * 2).round().clamp(2, 3276),
            null => null,
          }
        : null;
    if (size('') case final value?) {
      result['sz'] = wordElement('sz', {'val': value});
    }
    if (size('-complex') case final value?) {
      result['szCs'] = wordElement('szCs', {'val': value});
    }
    if (_underline(own, all) case final line?) result['u'] = line;
    if (own['background-color'] case final ground?) {
      result['shd'] = wordElement('shd', {
        'val': 'clear',
        'color': 'auto',
        'fill': color(ground) ?? 'auto',
      });
    }
    if (own['text-position'] case final position?) {
      result.addAll(_position(position, points(all['font-size']) ?? 12));
    }
    if (own['text-emphasize'] case final mark?) {
      final word = mark.split(' ').first;
      result['em'] = wordElement('em', {
        'val': switch (word) {
          'none' => 'none',
          'circle' || 'disc' => 'circle',
          'accent' => 'comma',
          _ => mark.contains('below') ? 'underDot' : 'dot',
        },
      });
    }
    String? language(String suffix) {
      if (own['rfc-language-tag$suffix'] case final tag?) return tag;
      final language = own['language$suffix'];
      if (language == null || language == 'none' || language == 'zxx') {
        return null;
      }
      final country = all['country$suffix'];
      return country == null || country == 'none'
          ? language
          : '$language-$country';
    }

    final languages = {
      'val': language(''),
      'eastAsia': language('-asian'),
      'bidi': language('-complex'),
    };
    if (languages.values.any((value) => value != null)) {
      result['lang'] = wordElement('lang', languages);
    }
    return result;
  }

  static String? _underline(OdtValues own, OdtValues all) {
    final style = own['text-underline-style'];
    if (style == null) return null;
    final doubled = own['text-underline-type'] == 'double';
    final heavy = const {'bold', 'thick'}.contains(own['text-underline-width']);
    final words = all['text-underline-mode'] == 'skip-white-space';
    return wordElement('u', {
      'val': switch (style) {
        'none' => 'none',
        'dotted' => heavy ? 'dottedHeavy' : 'dotted',
        'dash' => heavy ? 'dashedHeavy' : 'dash',
        'long-dash' => heavy ? 'dashLongHeavy' : 'dashLong',
        'dot-dash' => heavy ? 'dashDotHeavy' : 'dotDash',
        'dot-dot-dash' => heavy ? 'dashDotDotHeavy' : 'dotDotDash',
        'wave' =>
          doubled
              ? 'wavyDouble'
              : heavy
              ? 'wavyHeavy'
              : 'wave',
        _ =>
          doubled
              ? 'double'
              : heavy
              ? 'thick'
              : words
              ? 'words'
              : 'single',
      },
      'color': style == 'none' ? null : color(own['text-underline-color']),
    });
  }

  static WordProperties _position(String value, double size) {
    final parts = value.trim().split(RegExp(r'\s+'));
    final up = switch (parts.first) {
      'super' => 0.33,
      'sub' => -0.33,
      final number => percent(number) ?? 0,
    };
    final small = parts.length > 1 && (percent(parts[1]) ?? 1) < 0.95;
    if (up == 0) {
      return {'vertAlign': '<w:vertAlign w:val="baseline"/>'};
    }
    if (small || parts.length == 1) {
      return {
        'vertAlign': wordElement('vertAlign', {
          'val': up > 0 ? 'superscript' : 'subscript',
        }),
      };
    }
    return {
      'position': wordElement('position', {'val': (up * size * 2).round()}),
    };
  }

  /// The look of the text style [name] within [around].
  OdtTextLook text(String? name, OdtTextLook around, {bool inStyles = false}) {
    final nodes = chain('text', name, inStyles: inStyles);
    if (nodes.isEmpty) return around;
    final own = {...around.own};
    var all = around.all;
    var direct = false;
    for (final node in nodes) {
      final values = valuesOf(node, 'text');
      all = _merged(all, values, 'text');
      if (_isNamed('text', node)) {
        final id = idOf('text', of(node, 'name', odtStyle)!);
        // Word has one style only. What another one says is said again. Bold
        // and italic of two styles would take each other away.
        final said = textProperties(values, all);
        if (around.own.containsKey('rStyle')) own.addAll(said);
        for (final name in const ['b', 'bCs', 'i', 'iCs', 'caps']) {
          if (said[name] case final value?) own[name] = value;
        }
        own['rStyle'] = wordElement('rStyle', {'val': id});
      } else {
        direct = true;
        own.addAll(textProperties(values, all));
      }
    }
    return OdtTextLook(direct || own.isNotEmpty ? own : around.own, all);
  }

  // Paragraphs ---------------------------------------------------------------

  static const _paragraphOrder = [
    ...['pStyle', 'keepNext', 'keepLines', 'pageBreakBefore', 'widowControl'],
    ...['numPr', 'pBdr', 'shd', 'tabs', 'suppressAutoHyphens', 'bidi'],
    ...['spacing', 'ind', 'contextualSpacing', 'jc', 'outlineLvl', 'rPr'],
    'sectPr',
  ];

  /// `w:pPr` with [properties], or nothing without any.
  static String paragraphProperties(WordProperties properties) {
    final body = _ordered(properties, _paragraphOrder);
    return body.isEmpty ? '' : '<w:pPr>$body</w:pPr>';
  }

  /// What the values [own] of a style are for Word, where [all] hold.
  WordProperties _paragraph(
    OdtValues own,
    OdtValues all, {
    XmlElement? tabs,
    List<XmlElement> olderTabs = const [],
  }) {
    final result = <String, String>{};
    final rightToLeft = isRightToLeft(all);
    void flag(String from, String to, bool Function(String) test) {
      final value = own[from];
      if (value != null) result[to] = _onOff(to, test(value));
    }

    flag('keep-with-next', 'keepNext', (value) => value == 'always');
    flag('keep-together', 'keepLines', (value) => value == 'always');
    flag('break-before', 'pageBreakBefore', (value) => value == 'page');
    flag('contextual-spacing', 'contextualSpacing', (value) => value == 'true');
    if (own['widows'] ?? own['orphans'] case final lines?) {
      result['widowControl'] = _onOff(
        'widowControl',
        (int.tryParse(lines) ?? 2) >= 2,
      );
    }
    if (own['writing-mode'] case final mode? when mode != 'page') {
      result['bidi'] = _onOff('bidi', rightToLeft);
    }
    if (_sides.any(
      (side) =>
          own.containsKey('border-$side') || own.containsKey('padding-$side'),
    )) {
      final borders = [
        for (final side in _sides)
          if (all['border-$side'] case final line? when line != 'none')
            border(
              side,
              line,
              widths:
                  all['border-line-width-$side'] ?? all['border-line-width'],
              gap: (points(all['padding-$side']) ?? 0).round().clamp(0, 31),
            ),
      ];
      if (borders.isNotEmpty) {
        result['pBdr'] = wordElement('pBdr', {}, borders.join());
      } else if (_sides.any((side) => own.containsKey('border-$side'))) {
        result['pBdr'] = wordElement(
          'pBdr',
          {},
          [
            for (final side in _sides) wordElement(side, {'val': 'nil'}),
          ].join(),
        );
      }
    }
    if (own['background-color'] case final ground?) {
      result['shd'] = wordElement('shd', {
        'val': 'clear',
        'color': 'auto',
        'fill': color(ground) ?? 'auto',
      });
    }
    if (tabs != null) {
      final positions = <int, String>{};
      for (final old in olderTabs) {
        for (final stop in old.childElements) {
          final at = twips(of(stop, 'position', odtStyle));
          if (at != null) {
            positions[at] = wordElement('tab', {'val': 'clear', 'pos': at});
          }
        }
      }
      for (final stop in tabs.childElements) {
        final at = twips(of(stop, 'position', odtStyle));
        if (at == null) continue;
        final leader = of(stop, 'leader-text', odtStyle);
        final line = of(stop, 'leader-style', odtStyle) ?? 'none';
        positions[at] = wordElement('tab', {
          'val': switch (of(stop, 'type', odtStyle)) {
            'center' => 'center',
            'right' => 'right',
            'char' => 'decimal',
            _ => 'left',
          },
          'leader': switch ((line, leader)) {
            ('none', _) => null,
            (_, '-') => 'hyphen',
            (_, '_') => 'underscore',
            (_, '·') => 'middleDot',
            ('solid', null) => 'underscore',
            _ => 'dot',
          },
          'pos': at,
        });
      }
      final sorted = positions.keys.toList()..sort();
      if (sorted.isNotEmpty) {
        result['tabs'] = wordElement(
          'tabs',
          {},
          [for (final at in sorted) positions[at]!].join(),
        );
      }
    }
    int? distance(String name) => own.containsKey(name)
        ? switch (twips(own[name])) {
            final value? => math.max(0, value),
            null => null,
          }
        : null;
    final height = own['line-height'];
    final least = twips(own['line-height-at-least']);
    final (line, rule) = switch ((height, least)) {
      (_, final least?) when least > 0 => (least, 'atLeast'),
      (null, _) => (null, null),
      ('normal', _) => (240, 'auto'),
      (final height?, _) => switch ((percent(height), twips(height))) {
        (final part?, _) when part > 0 => ((part * 240).round(), 'auto'),
        (_, final exact?) when exact > 0 => (exact, 'exact'),
        _ => (null, null),
      },
    };
    final (before, after) = (distance('margin-top'), distance('margin-bottom'));
    if (before != null || after != null || line != null) {
      result['spacing'] = wordElement('spacing', {
        'before': before,
        'after': after,
        'line': line,
        'lineRule': rule,
      });
    }
    final left = twips(own['margin-left']), right = twips(own['margin-right']);
    final first = twips(own['text-indent']);
    if (left != null || right != null || first != null) {
      result['ind'] = wordElement('ind', {
        // Both sides are those before and after the text, as in Word.
        'left': left,
        'right': right,
        'firstLine': first != null && first >= 0 ? first : null,
        'hanging': first != null && first < 0 ? -first : null,
      });
    }
    final align = own.containsKey('writing-mode') || own['text-align'] != null
        ? all['text-align'] ?? (rightToLeft && physical ? 'start' : null)
        : null;
    if (align != null) {
      result['jc'] = wordElement('jc', {
        'val': switch (align) {
          'center' => 'center',
          'justify' => 'both',
          // LibreOffice means the sides of the page by these, too.
          'end' when !physical => 'right',
          'start' when !physical => 'left',
          'right' || 'end' => rightToLeft ? 'left' : 'right',
          _ => rightToLeft ? 'right' : 'left',
        },
      });
    }
    return result;
  }

  static bool isRightToLeft(OdtValues all) =>
      (all['writing-mode'] ?? '').startsWith('rl');

  static XmlElement? _tabs(XmlElement node) => node
      .firstChild('paragraph-properties', namespaceUri: odtStyle)
      ?.firstChild('tab-stops', namespaceUri: odtStyle);

  /// The look of the paragraph style [name].
  OdtParagraphLook paragraph(String? name, {bool inStyles = false}) {
    final nodes = chain('paragraph', name, inStyles: inStyles);
    final all = resolved('paragraph', name, 'paragraph', inStyles: inStyles);
    final text = resolved('paragraph', name, 'text', inStyles: inStyles);
    final properties = <String, String>{};
    final letters = <String, String>{};
    String? master, list;
    var ownIndent = false;
    final olderTabs = <XmlElement>[];
    for (final node in nodes) {
      master = of(node, 'master-page-name', odtStyle) ?? master;
      list = of(node, 'list-style-name', odtStyle) ?? list;
      final tabs = _tabs(node);
      if (_isNamed('paragraph', node)) {
        final id = idOf('paragraph', of(node, 'name', odtStyle)!);
        properties['pStyle'] = wordElement('pStyle', {'val': id});
      } else {
        final own = valuesOf(node, 'paragraph');
        ownIndent |=
            own.containsKey('margin-left') || own.containsKey('text-indent');
        properties.addAll(
          _paragraph(own, all, tabs: tabs, olderTabs: olderTabs),
        );
        letters.addAll(textProperties(valuesOf(node, 'text'), text));
      }
      if (tabs != null) olderTabs.add(tabs);
    }
    return OdtParagraphLook(
      properties: properties,
      text: OdtTextLook(letters, text),
      values: all,
      rightToLeft: isRightToLeft(all),
      ownIndent: ownIndent,
      master: master,
      list: list,
    );
  }

  /// The outline level that the style [name] has, from 1.
  int? outlineOf(String? name, {bool inStyles = false}) {
    int? level;
    for (final node in chain('paragraph', name, inStyles: inStyles)) {
      final own = of(node, 'default-outline-level', odtStyle);
      if (own != null) level = int.tryParse(own);
    }
    return level != null && level >= 1 && level <= 9 ? level : null;
  }

  // The part for Word ---------------------------------------------------------

  /// The body of `w:styles`, where [numberingOf] gives `w:numPr` for the style
  /// of a paragraph that is in a list.
  String write(String? Function(String style) numberingOf) {
    final text = valuesOf(_named['paragraph/'], 'text');
    final paragraph = valuesOf(_named['paragraph/'], 'paragraph');
    final defaults = _paragraph(paragraph, paragraph);
    // What goes without saying is another thing in Word.
    if (!defaults.containsKey('spacing')) {
      defaults['spacing'] =
          '<w:spacing w:before="0" w:after="0" w:line="240" '
          'w:lineRule="auto"/>';
    }
    final letters = textProperties(text, text);
    letters['sz'] ??= '<w:sz w:val="24"/>';
    final out = StringBuffer(
      '<w:docDefaults><w:rPrDefault>${runProperties(letters)}</w:rPrDefault>'
      '<w:pPrDefault>${paragraphProperties(defaults)}</w:pPrDefault>'
      '</w:docDefaults>',
    );
    for (final MapEntry(:key, value: id) in _ids.entries) {
      final node = _named[key]!;
      final family = key.substring(0, key.indexOf('/'));
      final name = key.substring(family.length + 1);
      final parent = of(node, 'parent-style-name', odtStyle);
      final next = of(node, 'next-style-name', odtStyle);
      final inParagraph = family == 'paragraph';
      final look = <String, String>{};
      if (inParagraph) {
        final older = [for (final one in chain(family, parent)) ?_tabs(one)];
        look.addAll(
          _paragraph(
            valuesOf(node, 'paragraph'),
            resolved(family, name, 'paragraph'),
            tabs: _tabs(node),
            olderTabs: older,
          ),
        );
        final level = of(node, 'default-outline-level', odtStyle);
        if (level != null) {
          final number = int.tryParse(level) ?? 0;
          look['outlineLvl'] = wordElement('outlineLvl', {
            'val': number >= 1 && number <= 9 ? number - 1 : 9,
          });
        }
        if (numberingOf(name) case final numbering?) look['numPr'] = numbering;
      }
      out.write(
        wordElement(
          'style',
          {
            'type': inParagraph ? 'paragraph' : 'character',
            if (key == 'paragraph/Standard') 'default': 1,
            'styleId': id,
          },
          [
            wordElement('name', {'val': _wordNames[key]}),
            if (parent != null)
              if (idOf(family, parent) case final base? when base != id)
                wordElement('basedOn', {'val': base}),
            if (next != null)
              if (idOf(family, next) case final other?)
                wordElement('next', {'val': other}),
            '<w:qFormat/>',
            paragraphProperties(look),
            runProperties(
              textProperties(
                valuesOf(node, 'text'),
                resolved(family, name, 'text'),
              ),
            ),
          ].join(),
        ),
      );
    }
    return '$out';
  }
}
