part of 'odt_to_docx.dart';

/// The pages of an OpenDocument text as the sections of Word.
final class _Sections {
  _Sections(this._owner);

  final OdtToDocx _owner;
  final _stories = <String, String>{};
  var _parts = 0;

  /// The color of the pages, or null for white ones.
  String? pageColor;

  /// Whether pages on the left have headers of their own.
  var hasEvenPages = false;

  OdtDocxStyles get _styles => _owner._styles;

  static String? _of(
    XmlElement? node,
    String name, [
    String space = odtStyle,
  ]) => node?.getAttribute(name, namespaceUri: space);

  String get _first {
    if (_styles.masters.containsKey('Standard')) return 'Standard';
    return _styles.masters.keys.firstOrNull ?? '';
  }

  XmlElement? _layoutOf(String master) {
    final name = _of(_styles.masters[master], 'page-layout-name');
    return name == null ? null : _styles.find('page/$name', inStyles: true);
  }

  OdtValues _pageOf(String master) =>
      OdtDocxStyles.valuesOf(_layoutOf(master), 'page-layout');

  /// The body with [blocks], and the properties of its sections.
  String write(List<_Block> blocks) {
    final out = <_Block>[];
    var master = blocks
        .where((block) => block is! _Columns)
        .firstOrNull
        ?.master;
    if (master == null || !_styles.masters.containsKey(master)) master = _first;
    // Word has one color for all of them.
    pageColor = OdtDocxStyles.color(_pageOf(master)['background-color']);
    String? columns;
    int? firstPage;
    var kind = 'nextPage';
    var empty = true;

    void close() {
      final section = _section(master!, columns, kind, firstPage);
      firstPage = null;
      if (out.lastOrNull case final _Paragraph last
          when !last.properties.containsKey('sectPr')) {
        last.properties['sectPr'] = section;
      } else {
        out.add(_Table(OdtToDocx._small(section)));
      }
      empty = true;
    }

    _Block? last;
    for (final block in blocks) {
      if (block is _Columns) {
        if (!empty) {
          close();
          kind = 'continuous';
        }
        columns = block.columns;
        last = null;
        continue;
      }
      var next = block.master;
      if (next != null && !_styles.masters.containsKey(next)) next = null;
      // The pages after the first one of a kind can be of another.
      final follows = _of(_styles.masters[master], 'next-style-name');
      final breaks =
          block is _Paragraph &&
          block.properties.containsKey('pageBreakBefore');
      if (next == null &&
          breaks &&
          follows != null &&
          follows != master &&
          _styles.masters.containsKey(follows) &&
          !_sameSize(master!, follows)) {
        next = follows;
      }
      if (next != null && !empty) {
        close();
        kind = 'nextPage';
      }
      if (next != null) {
        master = next;
        if (block is _Paragraph) block.properties.remove('pageBreakBefore');
      }
      firstPage = block.firstPage ?? firstPage;
      if (block is _Table && last is _Table) {
        out.add(_Table(OdtToDocx._small()));
      }
      out.add(block);
      last = block;
      empty = false;
    }
    if (out.isEmpty || out.last is _Table) out.add(_Paragraph({}, ''));
    // Columns that end with the text end with the document.
    if (empty && out.last is _Paragraph) {
      final end = out.last as _Paragraph;
      final section = end.properties.remove('sectPr');
      if (section != null) {
        return '${out.map((block) => block.xml).join()}$section';
      }
    }
    return '${out.map((block) => block.xml).join()}'
        '${_section(master!, columns, kind, firstPage)}';
  }

  bool _sameSize(String one, String other) {
    final a = _pageOf(one), b = _pageOf(other);
    return const [
      'page-width',
      'page-height',
      'margin-left',
      'margin-right',
      'margin-top',
      'margin-bottom',
    ].every((name) => a[name] == b[name]);
  }

  /// `w:cols` for the columns in [properties], or null for one.
  String? columnsOf(XmlElement? properties) {
    final columns = properties?.firstChild('columns', namespaceUri: odtStyle);
    final count = int.tryParse(columns?.getAttribute('column-count') ?? '');
    if (columns == null || count == null || count < 2 || count > 45) {
      return null;
    }
    final gap = OdtDocxStyles.twips(columns.getAttribute('column-gap'));
    final own = columns
        .childrenNamed('column', namespaceUri: odtStyle)
        .toList();
    final line = columns.firstChild('column-sep', namespaceUri: odtStyle);
    final gaps = [
      for (var n = 0; n + 1 < own.length; n++)
        (OdtDocxStyles.twips(own[n].getAttribute('end-indent')) ?? 0) +
            (OdtDocxStyles.twips(own[n + 1].getAttribute('start-indent')) ?? 0),
    ];
    return wordElement('cols', {
      'num': count,
      'space': gap ?? gaps.firstOrNull ?? 0,
      if (line != null && _of(line, 'style') != 'none') 'sep': 1,
    });
  }

  String _section(String name, String? columns, String kind, int? firstPage) {
    final master = _styles.masters[name];
    final layout = _layoutOf(name);
    final page = _pageOf(name);
    int length(String name, int otherwise) =>
        OdtDocxStyles.twips(page[name]) ?? otherwise;
    final width = length('page-width', 11906);
    final height = length('page-height', 16838);

    /// A frame around the page, and what it keeps free, are in the margin.
    int side(String name) =>
        length('margin-$name', 1134) +
        length('padding-$name', 0) +
        (OdtDocxStyles.borderWidth(page['border-$name']) ?? 0);
    final (top, bottom) = (side('top'), side('bottom'));
    final (left, right) = (side('left'), side('right'));

    XmlElement? story(XmlElement? of, String kind) {
      final node = of?.firstChild(kind, namespaceUri: odtStyle);
      return node == null || _of(node, 'display') == 'false' ? null : node;
    }

    // The first page can be of another kind than those that follow.
    final next = _of(master, 'next-style-name');
    final after = next == null || next == name ? null : _styles.masters[next];
    final then = after != null && _sameSize(name, next!) ? after : null;
    final references = StringBuffer();
    var ownFirst = false;
    for (final (kind, type) in const [
      ('header', 'header'),
      ('footer', 'footer'),
    ]) {
      final usual = story(then ?? master, kind);
      final even =
          story(then ?? master, '$kind-left') ??
          (then ?? master)?.firstChild('$kind-left', namespaceUri: odtLoext);
      final first = then != null
          ? story(master, kind)
          : master?.firstChild('$kind-first', namespaceUri: odtStyle) ??
                master?.firstChild('$kind-first', namespaceUri: odtLoext);
      if (then != null || first != null) ownFirst = true;
      if (even != null && usual != null) hasEvenPages = true;
      for (final (node, use) in [
        (usual, 'default'),
        (even ?? usual, 'even'),
        (first, 'first'),
      ]) {
        if (node == null) continue;
        final id = _story(node, type, (width - left - right) / 20);
        references.write(
          wordElement('${type}Reference', {'type': use, 'r:id': id}),
        );
      }
    }

    /// How much of the page the header or footer takes from the text.
    int? room(String kind) {
      final shown = [
        for (final of in [master, then]) ?story(of, kind),
      ];
      if (shown.isEmpty) return null;
      final values = OdtDocxStyles.valuesOf(
        layout?.firstChild('$kind-style', namespaceUri: odtStyle),
        'header-footer',
      );
      final gap = values[kind == 'header' ? 'margin-bottom' : 'margin-top'];
      return OdtDocxStyles.twips(values['min-height']) ??
          switch (OdtDocxStyles.twips(values['height'])) {
            final height? => height + (OdtDocxStyles.twips(gap) ?? 0),
            null => null,
          } ??
          300;
    }

    final (header, footer) = (room('header'), room('footer'));
    final format = switch (page['num-format']) {
      'i' => 'lowerRoman',
      'I' => 'upperRoman',
      'a' => 'lowerLetter',
      'A' => 'upperLetter',
      _ => null,
    };
    return wordElement(
      'sectPr',
      {},
      [
        '$references',
        for (final (note, usual) in const [('footnote', '1'), ('endnote', 'i')])
          _notes(note, usual),
        wordElement('type', {'val': kind}),
        wordElement('pgSz', {
          'w': width,
          'h': height,
          if (width > height) 'orient': 'landscape',
        }),
        wordElement('pgMar', {
          'top': top + (header ?? 0),
          'right': right,
          'bottom': bottom + (footer ?? 0),
          'left': left,
          'header': header == null ? math.min(top, 708) : top,
          'footer': footer == null ? math.min(bottom, 708) : bottom,
          'gutter': 0,
        }),
        if (format != null || firstPage != null)
          wordElement('pgNumType', {'fmt': format, 'start': firstPage}),
        columns ??
            columnsOf(
              layout?.firstChild(
                'page-layout-properties',
                namespaceUri: odtStyle,
              ),
            ) ??
            '<w:cols w:space="708"/>',
        if (ownFirst) '<w:titlePg/>',
        if (OdtDocxStyles.isRightToLeft(page)) '<w:bidi/>',
      ].join(),
    );
  }

  String _notes(String kind, String usual) {
    final notes = _styles.find('notes/$kind');
    final format = _of(notes, 'num-format') ?? usual;
    // LibreOffice counts from 0 here.
    final said = int.tryParse(_of(notes, 'start-value', odtText) ?? '');
    final start = said == null ? null : said + (_styles.physical ? 1 : 0);
    return wordElement(
      '${kind}Pr',
      {},
      [
        wordElement('numFmt', {
          'val': switch (format) {
            'i' => 'lowerRoman',
            'I' => 'upperRoman',
            'a' => 'lowerLetter',
            'A' => 'upperLetter',
            _ => 'decimal',
          },
        }),
        if (start != null && start > 1) wordElement('numStart', {'val': start}),
        switch (_of(notes, 'start-numbering-at', odtText)) {
          'page' when kind == 'footnote' => '<w:numRestart w:val="eachPage"/>',
          'chapter' => '<w:numRestart w:val="eachSect"/>',
          _ => '',
        },
      ].join(),
    );
  }

  /// The relationship of the part with the header or footer in [node].
  String _story(XmlElement node, String kind, double width) =>
      _stories.putIfAbsent('${identityHashCode(node)}', () {
        final name = '$kind${++_parts}';
        final blocks = _owner._blocks(
          node.childElements,
          _Story('/word/$name.xml', inStyles: true, still: true, width: width),
        );
        _owner._breaks = false;
        final id = 'rId${name[0].toUpperCase()}${name.substring(1)}';
        _owner._part(
          name,
          kind == 'header' ? 'hdr' : 'ftr',
          kind == 'header'
              ? OfficeContentTypes.wordHeader
              : OfficeContentTypes.wordFooter,
          kind == 'header'
              ? RelationshipTypes.header
              : RelationshipTypes.footer,
          OdtToDocx._written(blocks),
          id: id,
        );
        return id;
      });
}
