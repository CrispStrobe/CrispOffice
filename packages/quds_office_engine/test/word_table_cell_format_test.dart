import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

WmlTable _table(WmlDocument document) =>
    document.sections.single.blocks.whereType<WmlTable>().single;

void main() {
  test(
    'DOCX retains cell geometry, wrap, vertical alignment, and edge ink',
    () {
      final cell = WmlTableCell(
        width: 96,
        verticalAlignment: WmlCellVerticalAlignment.bottom,
        noWrap: true,
        padding: (left: 7, top: 2, right: 11, bottom: null),
        fillColor: 'DDEEFF',
        borderTop: false,
        borderLeft: true,
        borders: {
          WmlCellEdge.left: const WmlCellBorder(
            style: 'double',
            width: 3,
            color: '336699',
            nativeAttributes: {
              'w:val': 'double',
              'w:sz': '24',
              'w:color': '336699',
              'w:themeColor': 'accent2',
            },
          ),
        },
        nativeTextDirection: 'tbRl',
        nativeFitText: '1',
        blocks: [
          WmlParagraph(inlines: [WmlRun(text: 'Status')]),
        ],
      );
      var document = WmlDocument(
        sections: [
          WmlSection(
            blocks: [
              WmlTable(
                grid: [96],
                properties: WmlTableProps(
                  rightToLeft: true,
                  borderStyle: 'dashed',
                  fillColor: 'EEEEEE',
                ),
                rows: [
                  WmlTableRow(height: 60, heightIsExact: true, cells: [cell]),
                ],
              ),
            ],
          ),
        ],
      );
      for (var cycle = 0; cycle < 2; cycle++) {
        document = WordDeserializer().readBytes(
          WordSerializer().writeBytes(document),
        );
        final table = _table(document);
        final row = table.rows.single;
        final loaded = row.cells.single;
        expect(table.properties.fillColor, 'EEEEEE');
        expect(table.properties.borderStyle, 'dashed');
        expect(row.exactHeight, 60);
        expect(loaded.width, 96);
        expect(loaded.noWrap, isTrue);
        expect(loaded.padding, (
          left: 7.0,
          top: 2.0,
          right: 11.0,
          bottom: null,
        ));
        expect(loaded.verticalAlignment, WmlCellVerticalAlignment.bottom);
        expect(loaded.fillColor, 'DDEEFF');
        expect(loaded.borderTop, isFalse);
        expect(loaded.borderLeft, isTrue);
        expect(loaded.borders[WmlCellEdge.left]?.style, 'double');
        expect(loaded.borders[WmlCellEdge.left]?.width, 3);
        expect(
          loaded.borders[WmlCellEdge.left]?.nativeAttributes?['w:themeColor'],
          'accent2',
        );
        expect(loaded.nativeTextDirection, 'tbRl');
        expect(loaded.nativeFitText, '1');
      }
    },
  );

  test(
    'layout honors local padding, no-wrap, vertical alignment, and strokes',
    () {
      const text = 'Long words in a narrow column';
      final a = WmlParagraph(inlines: [WmlRun(text: text)]);
      final b = WmlParagraph(inlines: [WmlRun(text: text)]);
      final table = WmlTable(
        grid: [75, 75],
        properties: WmlTableProps(fillColor: 'EEEEEE', borders: false),
        rows: [
          WmlTableRow(
            height: 95,
            cells: [
              WmlTableCell(
                blocks: [a],
                padding: (left: 13, top: 2, right: 6, bottom: 9),
                verticalAlignment: WmlCellVerticalAlignment.bottom,
                noWrap: true,
                borderTop: true,
                borders: {
                  WmlCellEdge.top: const WmlCellBorder(
                    style: 'double',
                    width: 3,
                    color: '113355',
                  ),
                },
              ),
              WmlTableCell(blocks: [b]),
            ],
          ),
        ],
      );
      final page = WordLayoutEngine(font: null, measure: (_, _, _) => 6)
          .layout(
            WmlDocument(
              sections: [
                WmlSection(blocks: [table]),
              ],
            ),
          )
          .pages
          .single;
      final first = page.lines
          .where((line) => identical(line.sourceParagraph, a))
          .single;
      final second = page.lines
          .where((line) => identical(line.sourceParagraph, b))
          .toList();
      final box = page.frames.singleWhere((frame) => frame.tableCol == 0);
      expect(second.length, greaterThan(1));
      expect(first.y, greaterThan(second.first.y + 20));
      expect(
        first.glyphs.first.y,
        greaterThan(second.first.glyphs.first.y + 20),
      );
      expect(first.boxX, closeTo(box.x + 13, 0.01));
      expect(first.boxWidth, closeTo(box.width - 19, 0.01));
      expect(box.fillColor, 'EEEEEE');
      final strokes = box.tableBorderSegments().toList();
      expect(strokes, hasLength(2));
      expect(strokes.map((s) => s.color).toSet(), {'113355'});
      expect(strokes.map((s) => s.weight).toSet(), {1.0});
    },
  );
}
