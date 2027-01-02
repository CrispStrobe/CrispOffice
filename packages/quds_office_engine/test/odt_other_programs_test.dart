// ODT files of other programs, which the reader for Zotero refuses.
import 'dart:convert';
import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

const _names =
    'xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
    'xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" '
    'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
    'xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" '
    'xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" '
    'xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" '
    'xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" '
    'xmlns:xlink="http://www.w3.org/1999/xlink" '
    'xmlns:dc="http://purl.org/dc/elements/1.1/" '
    'xmlns:meta="urn:oasis:names:tc:opendocument:xmlns:meta:1.0" '
    'xmlns:loext="urn:org:documentfoundation:names:experimental:office:'
    'xmlns:loext:1.0" xmlns:field="urn:openoffice:names:experimental:'
    'ooo-ms-interop:xmlns:field:1.0" office:version="1.3"';

/// A style that only LibreOffice has, so that the strict reader gives up.
const _refused =
    '<style:style style:name="Seen" style:family="text">'
    '<style:text-properties loext:opacity="50%" fo:color="#112233"/>'
    '</style:style>';

Uint8List _odt(
  String body, {
  String automatic = '',
  String styles = '',
  String pages = '',
  String masters = '',
  String meta = '',
  String generator = 'LibreOffice/24.2',
  String manifest = '',
}) {
  final zip = ZipWriter();
  void add(String name, String text) => zip.addFile(name, utf8.encode(text));
  add('mimetype', 'application/vnd.oasis.opendocument.text');
  add(
    'content.xml',
    '<office:document-content $_names><office:automatic-styles>$_refused'
        '$automatic</office:automatic-styles><office:body><office:text>$body'
        '<text:p><text:span text:style-name="Seen">end</text:span></text:p>'
        '</office:text></office:body></office:document-content>',
  );
  add(
    'styles.xml',
    '<office:document-styles $_names><office:styles>$styles</office:styles>'
        '<office:automatic-styles>$pages</office:automatic-styles>'
        '<office:master-styles>$masters</office:master-styles>'
        '</office:document-styles>',
  );
  add(
    'meta.xml',
    '<office:document-meta $_names><office:meta><meta:generator>$generator'
        '</meta:generator>$meta</office:meta></office:document-meta>',
  );
  add(
    'META-INF/manifest.xml',
    '<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:'
        'xmlns:manifest:1.0" manifest:version="1.3">$manifest'
        '</manifest:manifest>',
  );
  return zip.close();
}

/// The document as it is after it was saved as DOCX, too.
Future<WmlDocument> _read(Uint8List odt) async {
  final document = await OdtDocumentReader.openBytes(odt);
  return WordDeserializer().readBytes(WordSerializer().writeBytes(document))
    ..leftOut.addAll(document.leftOut);
}

String _text(WmlParagraph paragraph) =>
    paragraph.inlines.whereType<WmlRun>().map((run) => run.text).join();

String _all(WmlDocument document) => document.paragraphs.map(_text).join('\n');

void main() {
  test('is only asked when the strict reader refuses', () async {
    final odt = _odt('<text:p>One</text:p>');
    await expectLater(
      OdtDocumentReader.readBytes(odt),
      throwsA(isA<UnsupportedError>()),
    );
    final document = await OdtDocumentReader.openBytes(odt);
    expect(document.paragraphs.map(_text), ['One', 'end']);
    expect(document.leftOut, isEmpty);
    expect(document.sourceByteLength, odt.length);
  });

  test('keeps the blanks between words', () async {
    final document = await _read(
      _odt(
        '<text:p>  a<text:span> </text:span>b \n  c<text:s text:c="2"/>'
        '<text:tab/>d<text:line-break/>e</text:p>',
      ),
    );
    final run = document.paragraphs.first;
    expect(
      run.inlines.whereType<WmlRun>().map((run) => run.text).join(),
      startsWith('a b c  '),
    );
    expect(_all(document), contains('a b c  \td\ne'));
  });

  test('takes over the look of letters and paragraphs', () async {
    final document = await _read(
      _odt(
        '<text:p text:style-name="P1"><text:span text:style-name="T1">big'
        '</text:span></text:p><text:h text:outline-level="2" '
        'text:style-name="Heading_20_2">Title</text:h>',
        automatic:
            '<style:style style:name="P1" style:family="paragraph">'
            '<style:paragraph-properties fo:text-align="center" '
            'fo:margin-top="6pt" fo:margin-bottom="0.5in" '
            'fo:line-height="150%"/></style:style>'
            '<style:style style:name="T1" style:family="text">'
            '<style:text-properties fo:font-size="20pt" fo:font-weight="bold" '
            'fo:font-style="italic" fo:color="#ff0000" '
            'fo:font-family="\'Linux Libertine\', serif"/></style:style>',
        styles:
            '<style:style style:name="Heading_20_2" style:display-name='
            '"Heading 2" style:family="paragraph" '
            'style:default-outline-level="2"><style:text-properties '
            'fo:font-size="16pt"/></style:style>',
      ),
    );
    final [first, heading, ...] = document.paragraphs.toList();
    expect(first.properties.justification, WmlJustification.center);
    expect(first.properties.spacingBefore, 6);
    expect(first.properties.spacingAfter, 36);
    expect(first.properties.lineSpacing, 1.5);
    final look = first.inlines.whereType<WmlRun>().single.properties;
    expect(
      [look.fontSizePoints, look.bold, look.italic, look.color],
      [20, true, true, 'FF0000'],
    );
    expect(look.asciiFont, 'Linux Libertine');
    expect(heading.properties.headingLevel, 2);
  });

  test('knows what LibreOffice means by start and end', () async {
    String style(String name, String align) =>
        '<style:style style:name="$name" style:family="paragraph">'
        '<style:paragraph-properties style:writing-mode="rl-tb" $align/>'
        '</style:style>';
    final styles = [
      style('none', ''),
      style('start', 'fo:text-align="start"'),
      style('end', 'fo:text-align="end"'),
      style('left', 'fo:text-align="left"'),
      style('indent', 'fo:text-align="justify" fo:margin-left="1in"'),
    ].join();
    final body = [
      for (final name in ['none', 'start', 'end', 'left', 'indent'])
        '<text:p text:style-name="$name">שלום</text:p>',
    ].join();
    Future<List<WmlJustification>> read(String generator) async => [
      for (final paragraph in (await _read(
        _odt(body, automatic: styles, generator: generator),
      )).paragraphs.take(4))
        paragraph.properties.justification,
    ];
    const left = WmlJustification.left, right = WmlJustification.right;
    expect(await read('LibreOffice/24.2'), [left, left, right, left]);
    expect(await read('Other/1'), [right, right, left, left]);
    final last = (await _read(
      _odt(body, automatic: styles),
    )).paragraphs.elementAt(4);
    // The margin before the text, which is on the right.
    expect(
      [last.properties.indent.left, last.properties.indent.right],
      [0, 72],
    );
    expect(last.properties.rightToLeft, isTrue);
  });

  test('numbers lists, and starts them anew', () async {
    String level(int level, String format) =>
        '<text:list-level-style-number text:level="$level" '
        'style:num-format="$format" style:num-suffix="."><style:list-level-'
        'properties text:list-level-position-and-space-mode="label-alignment">'
        '<style:list-level-label-alignment text:label-followed-by="listtab" '
        'fo:text-indent="-0.25in" fo:margin-left="${level * .5}in"/>'
        '</style:list-level-properties></text:list-level-style-number>';
    String items(List<String> texts) => [
      for (final text in texts)
        '<text:list-item><text:p>$text</text:p></text:list-item>',
    ].join();
    final document = await _read(
      _odt(
        '<text:list xml:id="one" text:style-name="L1">${items(['a', 'b'])}'
        '<text:list-item><text:p>c</text:p><text:list>${items(['d', 'e'])}'
        '</text:list><text:p>more</text:p></text:list-item></text:list>'
        '<text:p>Between</text:p>'
        '<text:list text:style-name="L1" text:continue-list="one">'
        '${items(['f'])}</text:list>'
        '<text:list text:style-name="L1">${items(['g'])}'
        '<text:list-item text:start-value="7"><text:p>h</text:p>'
        '</text:list-item><text:list-item text:style-override="L2"><text:p>i'
        '</text:p></text:list-item>${items(['j'])}</text:list>',
        automatic:
            '<text:list-style style:name="L1">${level(1, '1')}${level(2, 'a')}'
            '</text:list-style><text:list-style style:name="L2">'
            '${level(1, 'I')}</text:list-style>',
      ),
    );
    final labels = {
      for (final paragraph in document.paragraphs)
        _text(paragraph): paragraph.properties.listLabel?.trim(),
    };
    expect(
      [for (final name in 'abcdefghij'.split('')) labels[name]],
      ['1.', '2.', '3.', 'a.', 'b.', '4.', '1.', '7.', 'VIII.', '9.'],
    );
    expect(labels['more'], anyOf(isNull, isEmpty));
  });

  test('joins cells of tables', () async {
    final document = await _read(
      _odt(
        '<table:table table:style-name="T"><table:table-column '
        'table:style-name="C" table:number-columns-repeated="3"/>'
        '<table:table-header-rows><table:table-row><table:table-cell '
        'table:style-name="X" table:number-columns-spanned="2"><text:p>wide'
        '</text:p></table:table-cell><table:covered-table-cell/>'
        '<table:table-cell table:number-rows-spanned="2"><text:p>high</text:p>'
        '</table:table-cell></table:table-row></table:table-header-rows>'
        '<table:table-row><table:table-cell><text:p>x</text:p>'
        '</table:table-cell><table:table-cell><text:p>y</text:p>'
        '</table:table-cell><table:covered-table-cell/></table:table-row>'
        '</table:table>',
        automatic:
            '<style:style style:name="C" style:family="table-column">'
            '<style:table-column-properties style:column-width="1in"/>'
            '</style:style><style:style style:name="X" '
            'style:family="table-cell"><style:table-cell-properties '
            'fo:background-color="#abcdef" fo:border="1pt solid #000000" '
            'fo:padding="2pt"/></style:style>',
      ),
    );
    final table = document.sections.single.blocks.whereType<WmlTable>().single;
    final [head, row] = table.rows;
    expect(head.cells.first.gridSpan, 2);
    expect(head.cells.first.fillColor, 'ABCDEF');
    expect(head.repeatHeader, isTrue);
    expect(_all(document), contains('wide'));
    expect(row.cells.map((cell) => cell.vMerge), [
      WmlVMerge.none,
      WmlVMerge.none,
      WmlVMerge.cont,
    ]);
  });

  test('has notes, comments, links and changes', () async {
    final document = await _read(
      _odt(
        '<text:tracked-changes><text:changed-region text:id="c1">'
        '<text:insertion><office:change-info><dc:creator>Ada</dc:creator>'
        '<dc:date>2026-12-01T10:00:00</dc:date></office:change-info>'
        '</text:insertion></text:changed-region><text:changed-region '
        'text:id="c2"><text:deletion><office:change-info><dc:creator>Ben'
        '</dc:creator><dc:date>2026-12-02T10:00:00</dc:date>'
        '</office:change-info><text:p>gone</text:p></text:deletion>'
        '</text:changed-region></text:tracked-changes>'
        '<text:p>Word<text:note text:note-class="footnote"><text:note-citation>'
        '1</text:note-citation><text:note-body><text:p>Below</text:p>'
        '</text:note-body></text:note><office:annotation office:name="n1">'
        '<dc:creator>Cy</dc:creator><dc:date>2026-12-03T10:00:00</dc:date>'
        '<text:p>Why?</text:p></office:annotation>asked'
        '<office:annotation-end office:name="n1"/> <text:a xlink:href='
        '"https://example.org/a">link</text:a></text:p>'
        '<text:p><text:change-start text:change-id="c1"/>new'
        '<text:change-end text:change-id="c1"/> old<text:change '
        'text:change-id="c2"/></text:p>'
        '<text:p><text:bookmark text:name="a b"/>x<text:bookmark '
        'text:name="a b"/></text:p>',
      ),
    );
    expect(
      document.footnotes.single.allParagraphs.map(_text).join(),
      contains('Below'),
    );
    final comment = document.comments.single;
    expect(comment.author, 'Cy');
    expect(comment.paragraphs.map(_text).join(), 'Why?');
    expect(
      document.paragraphs.first.inlines
          .whereType<WmlRun>()
          .where((run) => run.hyperlink != null)
          .map((run) => (run.text, run.hyperlink?.url)),
      [('link', 'https://example.org/a')],
    );
    expect(
      {for (final change in document.revisions) change.author},
      {'Ada', 'Ben'},
    );
    expect(document.leftOut, isEmpty);
  });

  test('keeps citations of Zotero', () async {
    const item =
        'ZOTERO_ITEM CSL_CITATION {&quot;citationID&quot;:&quot;q1&quot;,'
        '&quot;citationItems&quot;:[{&quot;id&quot;:1}]} RNDabcdefghij';
    final document = await _read(
      _odt(
        '<text:p>See <text:reference-mark-start text:name="$item"/>(Ada 2026)'
        '<text:reference-mark-end text:name="$item"/>.</text:p>'
        '<text:p><text:reference-mark-start text:name="$item 2"/>open</text:p>',
      ),
    );
    final xml = utf8.decode(
      ZipReader.fromBytes(
        WordSerializer().writeBytes(document),
      ).read('word/document.xml'),
    );
    expect(xml, contains('ADDIN ZOTERO_ITEM CSL_CITATION {'));
    expect(xml, isNot(contains('RNDabcdefghij')));
    expect(_all(document), contains('(Ada 2026)'));
    expect(document.leftOut, {'zotero'});
  });

  test('makes pages with their headers', () async {
    final document = await _read(
      _odt(
        '<text:p text:style-name="Wide">wide</text:p>',
        automatic:
            '<style:style style:name="Wide" style:family="paragraph" '
            'style:master-page-name="Second"/>',
        pages:
            '<style:page-layout style:name="pm1"><style:page-layout-properties '
            'fo:page-width="11in" fo:page-height="8.5in" '
            'style:print-orientation="landscape" fo:margin="1in" '
            'fo:background-color="#ffffcc" fo:padding="0.25in"/>'
            '<style:header-style>'
            '<style:header-footer-properties fo:min-height="0.5in" '
            'fo:margin-bottom="0.2in"/></style:header-style>'
            '</style:page-layout>',
        masters:
            '<style:master-page style:name="Second" '
            'style:page-layout-name="pm1"><style:header><text:p>Top '
            '<text:page-number>1</text:page-number></text:p></style:header>'
            '</style:master-page>',
      ),
    );
    final section = document.sections.single;
    expect([section.pageSize.width, section.pageSize.height], [792, 612]);
    expect([section.margins.left, section.margins.top], [90, 126]);
    expect(section.header.map(_text).join(), startsWith('Top '));
    expect(document.pageColor, 'FFFFCC');
  });

  test('has boxes to check, and says what it leaves out', () async {
    final document = await _read(
      _odt(
        '<text:p><field:fieldmark field:type="vnd.oasis.opendocument.field.'
        'FORMCHECKBOX"><field:param field:name="Checkbox_Checked" '
        'field:value="true"/></field:fieldmark> yes</text:p><text:p>'
        '<text:ruby><text:ruby-base>東</text:ruby-base><text:ruby-text>ひがし'
        '</text:ruby-text></text:ruby></text:p>',
      ),
    );
    final xml = utf8.decode(
      ZipReader.fromBytes(
        WordSerializer().writeBytes(document),
      ).read('word/document.xml'),
    );
    expect(xml, contains('FORMCHECKBOX'));
    expect(xml, contains('<w:default w:val="1"/>'));
    expect(_all(document), contains('東'));
    expect(document.leftOut, {'ruby'});
  });

  test('says why it cannot open a file', () async {
    final locked = _odt(
      '<text:p>x</text:p>',
      manifest:
          '<manifest:file-entry manifest:full-path="content.xml">'
          '<manifest:encryption-data/></manifest:file-entry>',
    );
    await expectLater(
      OdtDocumentReader.openBytes(locked),
      throwsA(isA<UnsupportedError>()),
    );
  });
}
