import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

WmlParagraph _p(String text, {bool bold = false}) => WmlParagraph(
  inlines: [
    WmlRun(
      text: text,
      properties: WmlRunProps(bold: bold),
    ),
  ],
);

WmlTable _table(List<List<WmlBlock>> cells, {double width = 150}) => WmlTable(
  grid: [for (final _ in cells) width],
  rows: [
    WmlTableRow(
      cells: [for (final blocks in cells) WmlTableCell(blocks: blocks)],
    ),
  ],
);

List<WmlParagraph> _story(List<WmlBlock> blocks) => [
  for (final block in blocks)
    if (block is WmlTable)
      ...WordStory.paragraphsOf(block)
    else
      block as WmlParagraph,
];

WmlDocument _document({
  List<WmlParagraph>? header,
  List<WmlParagraph>? footer,
  int paragraphs = 1,
}) => WmlDocument(
  sections: [
    WmlSection(
      header: header,
      footer: footer,
      blocks: [for (var i = 0; i < paragraphs; i++) _p('Body $i')],
    ),
  ],
);

List<LaidOutPage> _pages(WmlDocument document) =>
    WordLayoutEngine(font: null).layout(document).pages;

Iterable<LaidOutLine> _chrome(LaidOutPage page) => [
  ...page.header,
  ...page.footer,
];

String _text(LaidOutLine line) => line.text;

Iterable<LaidOutLine> _body(LaidOutPage page) =>
    page.lines.where((line) => line.text.startsWith('Body'));

WmlDocument _saved(WmlDocument document) =>
    WordDeserializer().readBytes(WordSerializer().writeBytes(document));

void main() {
  group('tables of headers', () {
    WmlDocument document() => _document(
      header: _story([
        _p('Before'),
        _table([
          [_p('Left', bold: true), _p('below')],
          [_p('Right')],
        ]),
        _p('After'),
      ]),
    );

    test('are kept in DOCX files', () {
      var read = document();
      for (var save = 0; save < 2; save++) {
        read = _saved(read);
        final header = read.sections.single.header;
        expect(header.map((p) => p.text), [
          'Before',
          'Left',
          'below',
          'Right',
          'After',
        ]);
        final table = WordStory.tablesOf(header).single;
        expect(table.grid, [150, 150]);
        expect(table.rows.single.cells, hasLength(2));
      }
    });

    test('have the changes of their paragraphs when they are saved', () {
      final changed = _saved(document());
      final header = changed.sections.single.header;
      (header[3].inlines.first as WmlRun).text = 'Changed';
      header.removeAt(2);
      final table =
          WordStory.blocks(_saved(changed).sections.single.header)[1]
              as WmlTable;
      expect(
        [
          for (final cell in table.rows.single.cells)
            WordTree.paragraphs(cell.blocks).map((p) => p.text).join('|'),
        ],
        ['Left', 'Changed'],
      );
    });

    test('are kept in ODT files', () async {
      final read = await OdtDocumentReader.openBytes(
        OdtDocumentWriter.writeBytes(document()),
      );
      final blocks = WordStory.blocks(read.sections.single.header);
      expect(blocks.whereType<WmlTable>(), hasLength(1));
      final table = blocks.whereType<WmlTable>().single;
      expect(table.rows.single.cells, hasLength(2));
      expect(
        read.sections.single.header.map((p) => p.text).join(' ').trim(),
        'Before Left below Right After',
      );
    });

    test('have their cells beside each other on the page', () {
      final lines = {
        for (final line in _chrome(_pages(document()).single))
          _text(line): line,
      };
      expect(lines['Right']!.x - lines['Left']!.x, closeTo(150, .1));
      expect(lines['Right']!.y, closeTo(lines['Left']!.y, 1));
      expect(lines['below']!.y, greaterThan(lines['Left']!.y + 5));
      expect(lines['After']!.y, greaterThan(lines['below']!.y + 5));
    });

    test('keep page numbers counting in their cells', () {
      final field = WmlParagraph(
        inlines: [
          WmlRun(text: 'Page '),
          WmlRun(text: '1', fieldInstruction: 'PAGE'),
        ],
      );
      final pages = _pages(
        _document(
          header: _story([
            _table([
              [_p('Name')],
              [field],
            ]),
          ]),
          paragraphs: 120,
        ),
      );
      expect(pages.length, greaterThan(1));
      expect(
        [
          for (final page in pages)
            _chrome(page).map(_text).singleWhere((text) => text != 'Name'),
        ],
        [for (var page = 1; page <= pages.length; page++) 'Page $page'],
      );
    });
  });

  test('header lines are broken like those of the page', () {
    final page = _pages(
      _document(header: [_p(List.filled(40, 'header').join(' '))]),
    ).single;
    final lines = _chrome(page).toList();
    expect(lines.length, greaterThan(1));
    final bottom = lines.last.y + lines.last.height;
    expect(_body(page).first.y, greaterThanOrEqualTo(bottom - .1));
  });

  group('the text ends above its footer', () {
    List<WmlParagraph> lines(int count) => [
      for (var i = 0; i < count; i++) _p('Foot $i'),
    ];

    void expectApart(List<LaidOutPage> pages) {
      for (final page in pages) {
        if (page.footer.isEmpty) continue;
        final end = _body(
          page,
        ).map((line) => line.y + line.height).reduce((a, b) => a > b ? a : b);
        expect(end, lessThanOrEqualTo(page.footer.first.y + .1));
      }
    }

    test('if that is higher than the margin', () {
      final low = _pages(_document(footer: lines(1), paragraphs: 150));
      final high = _pages(_document(footer: lines(12), paragraphs: 150));
      expect(high.length, greaterThan(low.length));
      expectApart(low);
      expectApart(high);
    });

    test('also for the first page and even ones', () {
      final document = _document(footer: lines(1), paragraphs: 150);
      document.sections.single
        ..differentFirstPage = true
        ..firstFooter = lines(14)
        ..differentOddEven = true
        ..evenFooter = lines(9);
      final pages = _pages(document);
      expectApart(pages);
      expect(_body(pages[0]).length, lessThan(_body(pages[1]).length));
      expect(_body(pages[1]).length, lessThan(_body(pages[2]).length));
    });

    test('unless the margin is exact', () {
      WmlDocument exact(int count) {
        final document = _document(footer: lines(count), paragraphs: 150);
        final margins = document.sections.single.margins;
        document.sections.single.margins = WmlPageMargins(
          top: margins.top,
          bottom: -margins.bottom,
          left: margins.left,
          right: margins.right,
          header: margins.header,
          footer: margins.footer,
        );
        return document;
      }

      expect(_pages(exact(12)).length, _pages(exact(1)).length);
    });

    test('after a change of a later paragraph, too', () {
      final document = _document(footer: lines(12), paragraphs: 150);
      final engine = WordLayoutEngine(font: null);
      engine.layout(document);
      final body = document.sections.single.blocks.cast<WmlParagraph>();
      (body[100].inlines.single as WmlRun).text = 'Body changed';
      final again = engine.layout(document, dirtyParagraphs: {body[100]});
      final whole = WordLayoutEngine(font: null).layout(document);
      expect(
        [for (final page in again.pages) _body(page).length],
        [for (final page in whole.pages) _body(page).length],
      );
    });
  });

  group('compatibility mode', () {
    String settings(WmlDocument document) => OpcPackage.openBytes(
      WordSerializer().writeBytes(document),
    ).getPart('/word/settings.xml')!.readText();

    WmlDocument withTable(int mode, {double width = 100}) => WmlDocument(
      sections: [
        WmlSection(
          blocks: [
            _p('Text'),
            _table([
              [_p('Cell')],
              [_p('Next')],
            ], width: width),
          ],
        ),
      ],
    )..compatibilityMode = mode;

    double x(WmlDocument document, String text) =>
        _pages(document).single.lines.firstWhere((line) => line.text == text).x;

    test('is that of today for new documents', () {
      final document = _document();
      expect(document.compatibilityMode, 15);
      expect(
        settings(document),
        matches(r'name="compatibilityMode"[^>]*val="15"'),
      );
      expect(_saved(document).compatibilityMode, 15);
    });

    test('of a file stays as it is', () {
      final read = _saved(withTable(14));
      expect(read.compatibilityMode, 14);
      expect(_saved(read).compatibilityMode, 14);
    });

    test('until 14 has the text in tables in line with the page', () {
      final inset = WmlTableProps().cellInsets.left;
      expect(inset, greaterThan(0));
      final old = withTable(14), now = withTable(15);
      expect(x(old, 'Cell'), closeTo(x(old, 'Text'), .01));
      expect(x(now, 'Cell'), closeTo(x(now, 'Text') + inset, .01));
    });

    test('until 14 lets wide tables reach into both margins', () {
      final insets = WmlTableProps().cellInsets;
      double width(int mode) =>
          (x(withTable(mode, width: 900), 'Next') -
              x(withTable(mode, width: 900), 'Cell')) *
          2;
      expect(width(14) - width(15), closeTo(insets.horizontal, .1));
    });
  });
}
