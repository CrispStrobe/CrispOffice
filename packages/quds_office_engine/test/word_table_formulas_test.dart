import 'dart:io';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

WmlTableCell _cell(String text, {String? code, bool locked = false}) =>
    WmlTableCell(
      blocks: [
        WmlParagraph(
          inlines: [
            WmlRun(text: text, fieldInstruction: code, fieldLocked: locked),
          ],
        ),
      ],
    );

WmlParagraph _paragraph(WmlTableCell cell) =>
    cell.blocks.single as WmlParagraph;

WmlDocument _document(WmlTable table) => WmlDocument(
  sections: [
    WmlSection(blocks: [table]),
  ],
);

WmlTable _table(WmlDocument doc) =>
    doc.sections.single.blocks.whereType<WmlTable>().single;

void main() {
  test('directions, A1 ranges and dependencies follow source cells', () {
    final table = WmlTable(
      grid: [100, 100, 100],
      rows: [
        WmlTableRow(cells: [_cell('Quantity'), _cell('Price'), _cell('Total')]),
        WmlTableRow(
          cells: [
            _cell('4'),
            _cell('2.50'),
            _cell('0', code: '=PRODUCT(LEFT)'),
          ],
        ),
        WmlTableRow(
          cells: [
            _cell('6'),
            _cell('2'),
            _cell('0', code: '=PRODUCT(A3:B3)'),
          ],
        ),
        WmlTableRow(
          cells: [
            _cell(''),
            _cell(''),
            _cell('0', code: '=SUM(ABOVE)'),
          ],
        ),
      ],
    );
    final doc = _document(table);
    expect(WordTableFormulas.refresh(doc), isTrue);
    final results = table.rows
        .skip(1)
        .map((row) => _paragraph(row.cells.last).text);
    expect(results, ['10', '12', '22']);
    expect(WordTableFormulas.preview(table, 3, 0, '=AVERAGE(A2:A3)'), '5');
    expect(WordTableFormulas.preview(table, 3, 1, '=COUNT(A2:A3,7)'), '3');
    _paragraph(table.rows[1].cells.first).inlines = [WmlRun(text: '8')];
    expect(WordTableFormulas.refresh(doc, onlyKnown: true), isTrue);
    expect(results, ['20', '12', '32']);
    final bytes = WordSerializer().writeBytes(doc);
    final reopened = WordDeserializer().readBytes(bytes);
    final finalCell = _table(reopened).rows.last.cells.last;
    expect(_paragraph(finalCell).text, '32');
    expect(
      WordTableFormulas.field(finalCell)?.fieldInstruction?.trim(),
      '=SUM(ABOVE)',
    );
    if (Platform.environment['CRISP_TABLE_FORMULA_FIXTURE'] case final path?) {
      File(path).writeAsBytesSync(bytes);
    }
  });

  test(
    'cycles, locked fields and unsupported native instructions keep their caches',
    () {
      final first = _cell('01.50', code: '=B1');
      final second = _cell('2', code: '=A1');
      final unsupported = _cell('003.00', code: r'=SUM(A1:B1) \# "0.00"');
      final locked = _cell('04.00', code: '=62', locked: true);
      final empty = _cell('');
      final table = WmlTable(
        rows: [
          WmlTableRow(cells: [first, second, unsupported, locked, empty]),
        ],
      );
      final doc = _document(table);
      expect(WordTableFormulas.refresh(doc), isFalse);
      expect(
        [
          first,
          second,
          unsupported,
          locked,
        ].map((cell) => _paragraph(cell).text),
        ['01.50', '2', '003.00', '04.00'],
      );
      expect(WordTableFormulas.preview(table, 0, 4, '=SUM(C1:D1)'), '7');
      expect(WordTableFormulas.preview(table, 0, 4, '=SUM(A1:B1)'), isNull);
      expect(WordTableFormulas.canEdit(table, 0, 3), isFalse);
      expect(WordTableFormulas.preview(table, 0, 4, '=SUM(E1)'), isNull);
    },
  );

  test('a native complex paragraph formula recalculates after DOCX reopen', () {
    final result = _cell('0');
    WordFields.stamp(
      _paragraph(result),
      WmlFieldKind.unknown,
      result: '0',
      instruction: '=SUM(ABOVE)',
    );
    final original = _document(
      WmlTable(
        grid: [100],
        rows: [
          WmlTableRow(cells: [_cell('6')]),
          WmlTableRow(cells: [result]),
        ],
      ),
    );
    final reopened = WordDeserializer().readBytes(
      WordSerializer().writeBytes(original),
    );
    WordFields.update(reopened);
    final saved = _table(reopened).rows.last.cells.single;
    expect(_paragraph(saved).text, '6');
  });
}
