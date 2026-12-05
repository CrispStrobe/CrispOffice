import 'dart:io';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

WmlParagraph _paragraph(String text) => WmlParagraph(
  properties: WmlParagraphProps(
    spacingBefore: 0,
    spacingAfter: 0,
    lineSpacingRule: WmlLineSpacingRule.exact,
    lineSpacing: 25,
  ),
  inlines: [WmlRun(text: text)],
);

WmlTable _table(WmlDocument document) =>
    document.sections.single.blocks.whereType<WmlTable>().single;

WmlDocument _document({bool keep = true, int rowCount = 3, int columns = 1}) =>
    WmlDocument(
      sections: [
        WmlSection(
          pageSize: const WmlPageSize(width: 420, height: 204),
          margins: const WmlPageMargins(
            left: 24,
            right: 24,
            top: 24,
            bottom: 24,
          ),
          columnCount: columns,
          columnSpace: 20,
          blocks: [
            _paragraph('BeforeOne'),
            _paragraph('BeforeTwo'),
            _paragraph('BeforeThree'),
            WmlTable(
              grid: [140],
              properties: WmlTableProps(cellMargin: 2, keepTogether: keep),
              rows: [
                for (var row = 0; row < rowCount; row++)
                  WmlTableRow(
                    height: 36,
                    heightIsExact: true,
                    repeatHeader: row == 0,
                    cells: [
                      WmlTableCell(blocks: [_paragraph('InvoiceRow$row')]),
                    ],
                  ),
              ],
            ),
            _paragraph('AfterTable'),
          ],
        ),
      ],
    );

List<List<LaidOutBox>> _rows(LaidOutDocument layout) => [
  for (final page in layout.pages)
    page.frames.where((box) => box.kind == LaidOutBoxKind.tableCell).toList(),
];

LaidOutDocument _layout(WmlDocument document) =>
    WordLayoutEngine(font: null).layout(document);

void main() {
  test('a table that fits moves to a fresh page with the header and body', () {
    final unmarked = _rows(_layout(_document(keep: false)));
    expect(unmarked.first, isNotEmpty);
    final marked = _rows(_layout(_document()));
    expect(marked.first, isEmpty);
    expect(marked[1].map((box) => box.tableRow), [0, 1, 2]);
  });

  test('a table can move into the next column on the same page', () {
    final document = _document(columns: 2);
    final rows = _rows(_layout(document)).first;
    expect(rows.map((box) => box.tableRow), [0, 1, 2]);
    for (final row in rows) {
      expect(row.x, closeTo(document.sections.single.columnOriginX(1), .01));
    }
  });

  test('an early footnote leaves room for the rest of a kept table', () {
    final document = _document();
    final first =
        _table(document).rows.first.cells.single.blocks.single as WmlParagraph;
    first.inlines.add(WmlRun(text: '1', noteRefId: 1));
    document.footnotes.add(
      WmlNote(
        id: 1,
        endnote: false,
        addReference: false,
        blocks: [
          _paragraph('NoteFirstLine'),
          _paragraph('NoteSecondLine'),
          _paragraph('NoteThirdLine'),
        ],
      ),
    );
    final rows = _rows(_layout(document));
    expect(rows.first, isEmpty);
    expect(rows[1].map((box) => box.tableRow), [0, 1, 2]);
  });

  test('oversized tables still paginate and repeat their header', () {
    final document = _document(rowCount: 9);
    final rows = _rows(_layout(document)).where((page) => page.isNotEmpty);
    expect(rows.length, greaterThan(1));
    expect(rows.map((page) => page.first.tableRow), everyElement(0));
    expect(rows.expand((page) => page.map((box) => box.tableRow)).toSet(), {
      0,
      1,
      2,
      3,
      4,
      5,
      6,
      7,
      8,
    });
  });

  test(
    'DOCX and ODT retain table pagination independently of row options',
    () async {
      final document = _document();
      _table(document).rows[1].cantSplit = true;
      final docx = WordSerializer().writeBytes(document);
      final odt = OdtDocumentWriter.writeBytes(document);
      for (final reopened in [
        WordDeserializer().readBytes(docx),
        await OdtDocumentReader.readBytes(odt),
      ]) {
        final table = _table(reopened);
        expect(table.properties.keepTogether, isTrue);
        expect(table.rows.map((row) => row.cantSplit), [false, true, false]);
        expect(_rows(_layout(reopened)).first, isEmpty);
        table.properties.keepTogether = false;
        expect(_rows(_layout(reopened)).first, isNotEmpty);
      }
      if (Platform.environment['CRISP_WRITER_KEEP_TABLE_FIXTURE']
          case final prefix?) {
        File('$prefix.odt').writeAsBytesSync(odt);
        File('$prefix.docx').writeAsBytesSync(docx);
        _table(document).properties.keepTogether = false;
        File(
          '$prefix-split.odt',
        ).writeAsBytesSync(OdtDocumentWriter.writeBytes(document));
      }
    },
  );
}
