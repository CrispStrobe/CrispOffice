// The numbers of pages in headers and footers, where other text is around
// them, and as their section begins and writes them.
import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

const _names =
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"';

String _field(String code, {String cached = '7', String lock = ''}) =>
    '<w:r><w:fldChar w:fldCharType="begin"$lock/></w:r>'
    '<w:r><w:instrText xml:space="preserve"> $code </w:instrText></w:r>'
    '<w:r><w:fldChar w:fldCharType="separate"/></w:r>'
    '<w:r><w:t>$cached</w:t></w:r>'
    '<w:r><w:fldChar w:fldCharType="end"/></w:r>';

String _text(String text) => '<w:r><w:t xml:space="preserve">$text</w:t></w:r>';

/// A document with two pages in each section, whose page numbers have these
/// settings, and [footer] on all of them.
WmlDocument _document(String footer, {List<String> sections = const ['']}) {
  final source = WmlDocument.empty(text: 'Text')
    ..sections.first.footer = [
      WmlParagraph(inlines: [WmlRun(text: 'Footer')]),
    ];
  final package = OpcPackage.openBytes(WordSerializer().writeBytes(source));
  final name = package.partNames.firstWhere((name) => name.contains('footer'));
  package.getPart(name)!.writeText('<w:ftr $_names><w:p>$footer</w:p></w:ftr>');
  final main = package.getPart('/word/document.xml')!;
  final id = RegExp(
    r'<w:footerReference[^>]*r:id="([^"]*)"',
  ).firstMatch(main.readText())![1];
  const page = '<w:p><w:r><w:t>Text</w:t></w:r></w:p>';
  const next = '<w:p><w:r><w:br w:type="page"/></w:r></w:p>';
  final body = StringBuffer();
  for (final (index, settings) in sections.indexed) {
    final section =
        '<w:sectPr><w:footerReference w:type="default" r:id="$id"/>'
        '<w:pgSz w:w="12240" w:h="15840"/>$settings</w:sectPr>';
    body.write(
      index == sections.length - 1
          ? '$page$next$page$section'
          : '$page$next<w:p><w:pPr>$section</w:pPr></w:p>',
    );
  }
  main.writeText('<w:document $_names><w:body>$body</w:body></w:document>');
  return WordDeserializer().read(package);
}

List<String> _footers(LaidOutDocument document) => [
  for (final page in document.pages)
    page.footer.map((line) => line.overlayText).join(' '),
];

List<String> _shown(String footer, {List<String> sections = const ['']}) =>
    _footers(
      WordLayoutEngine(
        font: null,
      ).layout(_document(footer, sections: sections)),
    );

void main() {
  test('count between other text', () {
    expect(
      _shown(
        '${_text('Page ')}${_field('PAGE')}${_text(' of ')}'
        '${_field(r'NUMPAGES \* MERGEFORMAT')}',
      ),
      ['Page 1 of 2', 'Page 2 of 2'],
    );
    expect(_shown(_field('PAGE')), ['1', '2']);
    expect(_shown(_field('NUMPAGES')), ['2', '2']);
  });

  test('begin anew and have the form of their section', () {
    expect(
      _shown(
        '${_field('SECTION')}${_text(': ')}${_field('PAGE')}${_text('/')}'
        '${_field('SECTIONPAGES')}${_text('/')}${_field('NUMPAGES')}',
        sections: const [
          '<w:pgNumType w:fmt="lowerRoman"/>',
          '<w:pgNumType w:start="1"/>',
          '<w:pgNumType w:fmt="hebrew1" w:start="14"/>',
          '<w:pgNumType w:fmt="numberInDash"/>',
        ],
      ),
      [
        ...['1: i/2/8', '1: ii/2/8', '2: 1/2/8', '2: 2/2/8'],
        ...['3: יד/2/8', '3: טו/2/8', '4: - 16 -/2/8', '4: - 17 -/2/8'],
      ],
    );
    // Also where there is nothing else.
    expect(
      _shown(
        _field('PAGE'),
        sections: const ['<w:pgNumType w:fmt="upperLetter" w:start="3"/>'],
      ),
      ['C', 'D'],
    );
  });

  test('have the form of their field', () {
    expect(_shown('${_text('(')}${_field(r'PAGE \* ROMAN')}${_text(')')}'), [
      '(I)',
      '(II)',
    ]);
    // What is not known stays as the file has it, and so do locked ones.
    expect(_shown('${_text('(')}${_field(r'PAGE \# "000"', cached: '007')}'), [
      '(007',
      '(007',
    ]);
    expect(_shown('${_text('(')}${_field('PAGE', lock: ' w:fldLock="1"')}'), [
      '(7',
      '(7',
    ]);
    expect(_shown('${_text('(')}${_field('AUTHOR', cached: 'Name')}'), [
      '(Name',
      '(Name',
    ]);
  });

  test('numbers in the writing of a language', () {
    String of(int number, String format) =>
        WordPageNumbers.written(number, format);
    expect(
      [
        for (final n in const [1, 15, 16, 99, 115, 999]) of(n, 'hebrew1'),
      ],
      ['א', 'טו', 'טז', 'צט', 'קטו', 'תתקצט'],
    );
    expect(
      [
        for (final n in const [1, 3, 28, 29]) of(n, 'arabicAlpha'),
      ],
      ['أ', 'ت', 'ي', 'أأ'],
    );
    expect(of(4, 'arabicAbjad'), 'د');
    expect(of(120, 'hindiNumbers'), '١٢٠');
    expect(of(0, 'lowerRoman'), '0');
    expect(of(7, 'unknown'), '7');
  });

  test('follow when pages come and go, and are saved as they were', () {
    final document = _document(
      '${_text('Page ')}${_field('PAGE')}${_text(' of ')}${_field('NUMPAGES')}',
    );
    final engine = WordLayoutEngine(font: null);
    final before = engine.layout(document, updateFields: false);
    expect(_footers(before), ['Page 1 of 2', 'Page 2 of 2']);
    final last = document.sections.single.blocks.last as WmlParagraph;
    last.inlines
      ..clear()
      ..add(WmlRun(text: List.filled(6000, 'word').join(' ')));
    final after = engine.layout(
      document,
      updateFields: false,
      reuse: before,
      dirtyParagraphs: {last},
    );
    final count = after.pages.length;
    expect(count, greaterThan(4));
    expect(_footers(after), [
      for (var n = 1; n <= count; n++) 'Page $n of $count',
    ]);
    expect(
      wordLayoutFingerprint(after),
      wordLayoutFingerprint(
        WordLayoutEngine(font: null).layout(document, updateFields: false),
      ),
    );

    final saved = OpcPackage.openBytes(WordSerializer().writeBytes(document));
    final footer = saved.partNames.firstWhere(
      (name) => name.contains('footer') && !name.contains('rels'),
    );
    final xml = saved.getPart(footer)!.readText();
    expect('fldCharType="separate"'.allMatches(xml), hasLength(2));
    expect('>7<'.allMatches(xml), hasLength(2));
  });
}
