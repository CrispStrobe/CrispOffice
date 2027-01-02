part of 'odt_to_docx.dart';

/// Tables of an OpenDocument text as those of Word.
extension _Tables on OdtToDocx {
  static const _maxCells = 200000;

  static int _count(XmlElement node, String name) => math.max(
    1,
    int.tryParse(node.getAttribute(name, namespaceUri: odtTable) ?? '1') ?? 1,
  );

  XmlElement? _tableStyle(String family, XmlElement node, _Story story) =>
      _styles
          .chain(
            family,
            node.getAttribute('style-name', namespaceUri: odtTable),
            inStyles: story.inStyles,
          )
          .lastOrNull;

  _Table _table(XmlElement node, _Story story) {
    final style = _tableStyle('table', node, story);
    final values = OdtDocxStyles.valuesOf(style, 'table');
    final master = style?.getAttribute(
      'master-page-name',
      namespaceUri: odtStyle,
    );
    if (values['break-before'] == 'page') _breaks = true;
    final widths = <int>[], parts = <double>[];
    final rows = <(XmlElement, bool)>[];
    void visit(XmlElement parent, bool header) {
      for (final child in parent.childElements) {
        if (child.namespaceUri != odtTable) continue;
        switch (child.localName) {
          case 'table-columns' ||
              'table-column-group' ||
              'table-header-columns' ||
              'table-rows' ||
              'table-row-group':
            visit(child, header);
          case 'table-header-rows':
            visit(child, true);
          case 'table-column':
            final own = OdtDocxStyles.valuesOf(
              _tableStyle('table-column', child, story),
              'table-column',
            );
            final width = OdtDocxStyles.twips(own['column-width']) ?? 0;
            final part = double.tryParse(
              (own['rel-column-width'] ?? '').replaceFirst('*', ''),
            );
            final count = _count(child, 'number-columns-repeated');
            for (var n = 0; n < count && widths.length < 1024; n++) {
              widths.add(width);
              parts.add(part ?? 0);
            }
          case 'table-row':
            rows.add((child, header));
        }
      }
    }

    visit(node, false);
    final whole =
        OdtDocxStyles.twips(values['width']) ?? (story.width * 20).round();
    if (widths.every((width) => width <= 0) && widths.isNotEmpty) {
      final sum = parts.fold(0.0, (sum, part) => sum + part);
      for (var n = 0; n < widths.length; n++) {
        widths[n] = sum > 0
            ? (whole * parts[n] / sum).round()
            : whole ~/ widths.length;
      }
    }
    final covered = <int, _Covered>{};
    final body = StringBuffer();
    for (final (row, header) in rows) {
      final texts = row.text.trim().isNotEmpty;
      var count = _count(row, 'number-rows-repeated');
      if (count > 100 && !texts) count = 1;
      for (var n = 0; n < count && _cells < _maxCells; n++) {
        body.write(_row(row, header, widths, covered, story));
      }
    }
    final align = values['align'];
    final part = OdtDocxStyles.percent(values['rel-width']);
    final sum = widths.fold(0, (sum, width) => sum + width);
    final left = OdtDocxStyles.twips(values['margin-left']) ?? 0;
    final rightToLeft = OdtDocxStyles.isRightToLeft(values);
    if (values['break-after'] == 'page') _breaks = true;
    return _Table(
        wordElement(
          'tbl',
          {},
          [
            wordElement(
              'tblPr',
              {},
              [
                if (rightToLeft) '<w:bidiVisual/>',
                if (part != null && align != 'left' && part > 0)
                  wordElement('tblW', {
                    'w': (part * 5000).round(),
                    'type': 'pct',
                  })
                else
                  wordElement('tblW', {'w': sum, 'type': 'dxa'}),
                if (align == 'center' || align == 'right')
                  wordElement('jc', {'val': align})
                else
                  wordElement('tblInd', {'w': left, 'type': 'dxa'}),
                '<w:tblLayout w:type="fixed"/>',
                '<w:tblCellMar>${[
                  for (final side in const ['top', 'left', 'bottom', 'right']) wordElement(side, {'w': 0, 'type': 'dxa'}),
                ].join()}</w:tblCellMar>',
              ].join(),
            ),
            wordElement(
              'tblGrid',
              {},
              [
                for (final width in widths)
                  wordElement('gridCol', {'w': width}),
              ].join(),
            ),
            '$body',
          ].join(),
        ),
      )
      ..master = master
      ..firstPage = int.tryParse(values['page-number'] ?? '');
  }

  String _row(
    XmlElement node,
    bool header,
    List<int> widths,
    Map<int, _Covered> covered,
    _Story story,
  ) {
    final values = OdtDocxStyles.valuesOf(
      _tableStyle('table-row', node, story),
      'table-row',
    );
    final least = OdtDocxStyles.twips(values['min-row-height']);
    final exact = OdtDocxStyles.twips(values['row-height']);
    final cells = StringBuffer();
    var column = 0;

    int widthOf(int from, int count) {
      var sum = 0;
      for (var n = from; n < from + count && n < widths.length; n++) {
        sum += widths[n];
      }
      return sum;
    }

    /// Writes the cell here if it goes on from rows above, and [cell] is what
    /// stands in it, unseen.
    bool goOn([XmlElement? cell]) {
      final above = covered[column];
      if (above == null) return false;
      final columns = above.columns;
      final width = widthOf(column, columns);
      cells.write(
        wordElement(
          'tc',
          {},
          [
            wordElement(
              'tcPr',
              {},
              [
                wordElement('tcW', {'w': width, 'type': 'dxa'}),
                if (columns > 1) wordElement('gridSpan', {'val': columns}),
                '<w:vMerge/>',
                above.look,
              ].join(),
            ),
            OdtToDocx._written(
              _blocks(
                cell?.childElements ?? const [],
                story.inTable(width / 20),
              ),
            ),
          ].join(),
        ),
      );
      if (--above.rows <= 0) covered.remove(column);
      column += columns;
      return true;
    }

    // A cell across several columns is followed by those that it covers; those
    // below it are in the rows that come.
    var skip = 0;
    for (final cell in node.childElements) {
      if (cell.namespaceUri != odtTable) continue;
      final repeated = math.min(_count(cell, 'number-columns-repeated'), 1024);
      if (cell.localName == 'covered-table-cell') {
        for (var n = 0; n < repeated; n++) {
          final before = column;
          if (skip == 0 && goOn(cell)) {
            skip = column - before - 1;
            continue;
          }
          if (skip > 0) skip--;
          if (cell.text.trim().isNotEmpty) leftOut.add('cells');
        }
        continue;
      }
      if (cell.localName != 'table-cell') continue;
      while (goOn()) {}
      final columns = _count(cell, 'number-columns-spanned');
      final rows = _count(cell, 'number-rows-spanned');
      for (var n = 0; n < repeated && _cells < _maxCells; n++) {
        _cells++;
        final span = math.min(columns, math.max(1, widths.length - column));
        final width = widthOf(column, span);
        final (look, frame, ground) = _cellLook(cell, story, width);
        cells.write(
          wordElement(
            'tc',
            {},
            [
              wordElement(
                'tcPr',
                {},
                [
                  wordElement('tcW', {'w': width, 'type': 'dxa'}),
                  if (span > 1) wordElement('gridSpan', {'val': span}),
                  if (rows > 1) '<w:vMerge w:val="restart"/>',
                  look,
                ].join(),
              ),
              OdtToDocx._written(
                _blocks(
                  cell.childElements,
                  story.inTable(width / 20, ground: ground),
                ),
              ),
            ].join(),
          ),
        );
        if (rows > 1) {
          covered[column] = _Covered(rows - 1, span, frame);
        }
        column += span;
        skip = columns - 1;
      }
    }
    while (goOn()) {}
    if (cells.isEmpty) cells.write('<w:tc><w:p/></w:tc>');
    final keeps = values['keep-together'] == 'always';
    return wordElement(
      'tr',
      {},
      [
        wordElement(
          'trPr',
          {},
          [
            if (keeps) '<w:cantSplit/>',
            if ((exact ?? least) case final height? when height > 0)
              wordElement('trHeight', {
                'val': height,
                'hRule': exact == null ? 'atLeast' : 'exact',
              }),
            if (header) '<w:tblHeader/>',
          ].join(),
        ),
        '$cells',
      ].join(),
    );
  }

  /// The properties of [cell] after its width, and those for the cells below it
  /// that it covers, and its ground.
  (String, String, String?) _cellLook(
    XmlElement cell,
    _Story story,
    int width,
  ) {
    final values = OdtDocxStyles.valuesOf(
      _tableStyle('table-cell', cell, story),
      'table-cell',
    );
    const sides = ['top', 'left', 'bottom', 'right'];
    final borders = wordElement(
      'tcBorders',
      {},
      [
        for (final side in sides)
          OdtDocxStyles.border(
            side,
            values['border-$side'],
            widths:
                values['border-line-width-$side'] ??
                values['border-line-width'],
          ),
      ].join(),
    );
    final ground = OdtDocxStyles.color(values['background-color']);
    final shade = ground == null
        ? ''
        : wordElement('shd', {'val': 'clear', 'color': 'auto', 'fill': ground});
    return (
      [
        borders,
        shade,
        wordElement(
          'tcMar',
          {},
          [
            for (final side in sides)
              wordElement(side, {
                'w': math.max(
                  0,
                  OdtDocxStyles.twips(values['padding-$side']) ?? 0,
                ),
                'type': 'dxa',
              }),
          ].join(),
        ),
        if ((values['writing-mode'] ?? '').startsWith('tb'))
          '<w:textDirection w:val="tbRl"/>',
        switch (values['vertical-align']) {
          'middle' => '<w:vAlign w:val="center"/>',
          'bottom' => '<w:vAlign w:val="bottom"/>',
          _ => '',
        },
      ].join(),
      '$borders$shade',
      shade.isEmpty ? null : shade,
    );
  }
}

/// The part of a cell across several rows that is below the first one.
final class _Covered {
  _Covered(this.rows, this.columns, this.look);

  /// How many rows are still to come.
  int rows;
  final int columns;
  final String look;
}
