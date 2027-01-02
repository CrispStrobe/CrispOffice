part of 'odt_to_docx.dart';

/// A place in a list: its definition, its number in Word and its level.
final class _ListPlace {
  _ListPlace(this.style, this.holder, this.level, {this.numbered = true});

  final XmlElement? style;

  /// The number in Word, which changes where the list begins anew.
  final List<int> holder;

  /// From 0.
  final int level;

  /// Whether the next paragraph has a number, or is one more of its item.
  final bool numbered;

  _ListPlace after() => _ListPlace(style, holder, level, numbered: false);
  _ListPlace item() => _ListPlace(style, holder, level);
}

/// The lists of an OpenDocument text as those of Word.
final class _Lists {
  _Lists(this._styles);

  final OdtDocxStyles _styles;
  final _definitions = Map<XmlElement, int>.identity();
  final _abstracts = StringBuffer(), _numbers = StringBuffer();
  final _last = <int, List<int>>{};
  final _named = <String, List<int>>{};
  var _count = 0;

  static String? _of(XmlElement node, String name, [String space = odtText]) =>
      node.getAttribute(name, namespaceUri: space);

  String write() => '$_abstracts$_numbers';

  static XmlElement? _levelOf(XmlElement? style, int level) => style
      ?.childElements
      .where((one) => _of(one, 'level') == '${level + 1}')
      .firstOrNull;

  int _definition(XmlElement style) => _definitions.putIfAbsent(style, () {
    final id = _definitions.length + 1;
    _abstracts.write(
      wordElement(
        'abstractNum',
        {'abstractNumId': id},
        [
          '<w:multiLevelType w:val="multilevel"/>',
          for (var level = 0; level < 9; level++)
            _level(_levelOf(style, level), level),
        ].join(),
      ),
    );
    return id;
  });

  int _number(int definition, {int? level, int? start}) {
    final id = ++_count;
    _numbers.write(
      wordElement(
        'num',
        {'numId': id},
        [
          wordElement('abstractNumId', {'val': definition}),
          if (start != null)
            wordElement('lvlOverride', {
              'ilvl': level ?? 0,
            }, wordElement('startOverride', {'val': start})),
        ].join(),
      ),
    );
    return id;
  }

  static int _startOf(XmlElement? level) =>
      int.tryParse(level == null ? '' : _of(level, 'start-value') ?? '') ?? 1;

  /// The place in the list [node], which is in another one or not.
  _ListPlace enter(
    XmlElement node,
    _ListPlace? around, {
    required bool inStyles,
  }) {
    final name = _of(node, 'style-name');
    final own = name == null
        ? null
        : _styles.find('list/$name', inStyles: inStyles);
    if (around != null) {
      final level = math.min(around.level + 1, 8);
      if (own == null || identical(own, around.style)) {
        return _ListPlace(around.style, around.holder, level);
      }
      return _ListPlace(own, [_number(_definition(own))], level);
    }
    if (own == null) return _ListPlace(null, [0], 0);
    final definition = _definition(own);
    final before = _of(node, 'continue-list');
    final goesOn = before != null
        ? _named[before]
        : _of(node, 'continue-numbering') == 'true'
        ? _last[definition]
        : null;
    final holder =
        goesOn ??
        [
          _last.containsKey(definition)
              ? _number(definition, level: 0, start: _startOf(_levelOf(own, 0)))
              : _number(definition),
        ];
    _last[definition] = holder;
    final id = node.getAttribute('id');
    if (id != null) _named[id] = holder;
    return _ListPlace(own, holder, 0);
  }

  /// The place of the next [item] in the list at [place].
  ///
  /// One item can look like those of another list, and still be counted here.
  /// For Word it is in that list, which then begins with this number.
  _ListPlace item(_ListPlace place, XmlElement item, {required bool inStyles}) {
    final style = place.style;
    if (style == null) return place.item();
    final counts = _counts.putIfAbsent(place.holder, () => {});
    final said = int.tryParse(_of(item, 'start-value') ?? '');
    final count =
        said ??
        (counts[place.level] ?? _startOf(_levelOf(style, place.level)) - 1) + 1;
    counts
      ..[place.level] = count
      ..removeWhere((level, _) => level > place.level);
    final name = _of(item, 'style-override');
    final other = name == null
        ? null
        : _styles.find('list/$name', inStyles: inStyles);
    if (other != null && !identical(other, style)) {
      final before = _foreign[place.holder];
      final holder = before != null && identical(before.$1, other)
          ? before.$2
          : [_number(_definition(other), level: place.level, start: count)];
      _foreign[place.holder] = (other, holder);
      return _ListPlace(other, holder, place.level);
    }
    if (said != null || _foreign.remove(place.holder) != null) {
      place.holder[0] = _number(
        _definition(style),
        level: place.level,
        start: math.max(0, count),
      );
    }
    return place.item();
  }

  final _counts = Map<List<int>, Map<int, int>>.identity();
  final _foreign = Map<List<int>, (XmlElement, List<int>)>.identity();

  static String _reference(int number, int level) =>
      '<w:numPr><w:ilvl w:val="$level"/><w:numId w:val="$number"/></w:numPr>';

  /// Puts the paragraph with [properties] at [place].
  void place(
    _ListPlace place,
    WordProperties properties, {
    required bool ownIndent,
  }) {
    if (place.numbered && place.holder[0] > 0) {
      properties['numPr'] = _reference(place.holder[0], place.level);
      return;
    }
    // One more paragraph of an item begins where its text does. Its style can
    // be in a list, which this one is not.
    properties['numPr'] = _reference(0, 0);
    if (ownIndent) return;
    final level = _levelOf(place.style, place.level);
    final (left, _) = _indentOf(level, place.level);
    properties['ind'] = wordElement('ind', {'left': left, 'firstLine': 0});
  }

  /// `w:numPr` for a heading of this [level], from 1, if they are numbered and
  /// its [style] does not say so already.
  String? ofOutline(int level, String? style) {
    final outline = _styles.find('outline/');
    final own = _levelOf(outline, level - 1);
    if (outline == null || own == null || !_shows(own)) return null;
    return _reference(_outline ??= _number(_definition(outline)), level - 1);
  }

  int? _outline;
  static bool _shows(XmlElement level) =>
      (_of(level, 'num-format', odtStyle) ?? '').isNotEmpty;

  /// `w:numPr` for the paragraph style [name] with a list of its own.
  String? ofStyle(String name) {
    String? list;
    for (final node in _styles.chain('paragraph', name)) {
      list = node.getAttribute('list-style-name', namespaceUri: odtStyle);
    }
    if (list == null) return null;
    final style = _styles.find('list/$list');
    if (style == null) return null;
    final level = (_styles.outlineOf(name) ?? 1) - 1;
    return _reference(_ofStyles[list] ??= _number(_definition(style)), level);
  }

  final _ofStyles = <String, int>{};

  /// Where the text begins, and how far before it its number, in twips.
  static (int, int) _indentOf(XmlElement? level, int number) {
    final properties = level?.firstChild(
      'list-level-properties',
      namespaceUri: odtStyle,
    );
    final label = properties?.firstChild(
      'list-level-label-alignment',
      namespaceUri: odtStyle,
    );
    if (label != null) {
      final left = OdtDocxStyles.twips(label.getAttribute('margin-left')) ?? 0;
      final first = OdtDocxStyles.twips(label.getAttribute('text-indent')) ?? 0;
      return (left, -first);
    }
    if (properties == null) return (360 * (number + 1), 360);
    final before = OdtDocxStyles.twips(_of(properties, 'space-before')) ?? 0;
    final width = OdtDocxStyles.twips(_of(properties, 'min-label-width')) ?? 0;
    return (before + width, width);
  }

  String _level(XmlElement? node, int level) {
    final (left, hanging) = _indentOf(node, level);
    final bullet = node?.localName == 'list-level-style-bullet';
    final picture = node?.localName == 'list-level-style-image';
    final format = node == null ? '' : _of(node, 'num-format', odtStyle) ?? '';
    final String kind, text;
    if (bullet || picture) {
      kind = 'bullet';
      final sign = node == null ? null : _of(node, 'bullet-char');
      text = sign == null || sign.isEmpty ? '•' : sign;
    } else {
      final shown = math.min(
        int.tryParse(node == null ? '' : _of(node, 'display-levels') ?? '') ??
            1,
        level + 1,
      );
      final template = node?.getAttribute(
        'num-list-format',
        namespaceUri: odtLoext,
      );
      kind = switch (format) {
        '' => 'none',
        'i' => 'lowerRoman',
        'I' => 'upperRoman',
        'a' => 'lowerLetter',
        'A' => 'upperLetter',
        '1st' => 'ordinal',
        _ when format.startsWith('א, י') || format.startsWith('א') => 'hebrew1',
        _ when format.startsWith('أ, ب, ج') => 'arabicAbjad',
        _ when format.startsWith('أ') => 'arabicAlpha',
        _ when format.startsWith('А') => 'russianUpper',
        _ when format.startsWith('а') => 'russianLower',
        _ when format.startsWith('一') => 'chineseCounting',
        _ => 'decimal',
      };
      if (node == null) {
        text = '';
      } else if (template != null) {
        text = template.replaceAllMapped(
          RegExp('%([0-9]{1,2})%'),
          (match) => '%${match[1]}',
        );
      } else {
        text = [
          _of(node, 'num-prefix', odtStyle) ?? '',
          if (format.isNotEmpty)
            [
              for (var n = level + 2 - shown; n <= level + 1; n++) '%$n',
            ].join('.'),
          _of(node, 'num-suffix', odtStyle) ?? '',
        ].join();
      }
    }
    final label = node
        ?.firstChild('list-level-properties', namespaceUri: odtStyle)
        ?.firstChild('list-level-label-alignment', namespaceUri: odtStyle);
    final follows = label == null ? null : _of(label, 'label-followed-by');
    final tab = label == null
        ? null
        : OdtDocxStyles.twips(_of(label, 'list-tab-stop-position'));
    final align = node
        ?.firstChild('list-level-properties', namespaceUri: odtStyle)
        ?.getAttribute('text-align');
    final look = node == null
        ? OdtToDocx._plain
        : _styles.text(_of(node, 'style-name'), OdtToDocx._plain);
    final values = OdtDocxStyles.valuesOf(node, 'text');
    final letters = {...look.own, ..._styles.textProperties(values, values)}
      ..remove('rStyle');
    return wordElement(
      'lvl',
      {'ilvl': level},
      [
        wordElement('start', {'val': _startOf(node)}),
        wordElement('numFmt', {'val': kind}),
        if (follows == 'space') '<w:suff w:val="space"/>',
        if (follows == 'nothing') '<w:suff w:val="nothing"/>',
        wordElement('lvlText', {'val': text}),
        wordElement('lvlJc', {
          'val': switch (align) {
            'end' || 'right' => 'right',
            'center' => 'center',
            _ => 'left',
          },
        }),
        wordElement(
          'pPr',
          {},
          [
            if (tab != null && follows == 'listtab')
              '<w:tabs>${wordElement('tab', {'val': 'num', 'pos': tab})}</w:tabs>',
            wordElement('ind', {
              'left': left,
              'hanging': hanging >= 0 ? hanging : null,
              'firstLine': hanging < 0 ? -hanging : null,
            }),
          ].join(),
        ),
        OdtDocxStyles.runProperties(letters),
      ].join(),
    );
  }
}
