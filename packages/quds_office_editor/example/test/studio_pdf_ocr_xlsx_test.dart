import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:quds_office_studio/studio_pdf_ocr_xlsx.dart';

void main() {
  test('exports merged rectangles and preserves recognized cells as text', () {
    final bytes = buildOcrTableXlsx(
      'Quarterly office performance\t\t\n'
      'Zürich\t00123\t=1+1\n'
      '\t19\t<12 & a\n'
      'Asia\tOsaka\t',
      merges: [(r1: 0, c1: 0, r2: 0, c2: 2), (r1: 1, c1: 0, r2: 2, c2: 0)],
    );
    final sheet = SheetDeserializer().readBytes(bytes).firstSheet;
    expect(sheet.rightToLeft, isFalse);
    expect(sheet.merges.map((merge) => merge.a1), ['A1:C1', 'A2:A3']);
    expect(sheet.cellA1('A1').value, 'Quarterly office performance');
    expect(sheet.cellA1('A2').value, 'Zürich');
    expect(sheet.cellA1('B2').value, '00123');
    expect(sheet.cellA1('C2').value, '=1+1');
    expect(sheet.cellA1('C2').formula, isNull);
    expect(sheet.cellA1('C3').value, '<12 & a');
    expect(XlsxGridReader.readSheet(bytes).last, ['Asia', 'Osaka', '']);
  });

  test('preserves RTL sheet orientation and keeps the merge anchor in A1', () {
    final bytes = buildOcrTableXlsx(
      'المنطقة الشمالية\t\t12\n'
      '\t\t13\n'
      'الجنوب\tParis\t27',
      merges: [(r1: 0, c1: 0, r2: 1, c2: 1)],
      rightToLeft: true,
    );
    final sheet = SheetDeserializer().readBytes(bytes).firstSheet;
    expect(sheet.rightToLeft, isTrue);
    expect(sheet.merges.single.a1, 'A1:B2');
    expect(sheet.cellA1('A1').value, 'المنطقة الشمالية');
    expect(sheet.cellA1('B2').value, isNull);
    expect(sheet.cellA1('C2').value, '13');
  });

  test('ignores malformed and overlapping ranges without hiding OCR text', () {
    final bytes = buildOcrTableXlsx(
      'Title\t\t\tKeep\n'
      'First\t\tLast\t\n'
      'Second\t\t\t',
      merges: [
        (r1: -1, c1: 0, r2: 0, c2: 1),
        (r1: 0, c1: 0, r2: 3, c2: 1),
        (r1: 0, c1: 1, r2: 0, c2: 4),
        (r1: 0, c1: 2, r2: 0, c2: 2),
        (r1: 1, c1: 2, r2: 0, c2: 1),
        (r1: 0, c1: 0, r2: 0, c2: 3),
        (r1: 0, c1: 0, r2: 0, c2: 1),
        (r1: 0, c1: 1, r2: 0, c2: 2),
        (r1: 1, c1: 2, r2: 1, c2: 3),
      ],
    );
    final sheet = SheetDeserializer().readBytes(bytes).firstSheet;
    expect(sheet.merges.map((merge) => merge.a1), ['A1:B1', 'C2:D2']);
    expect(sheet.cellA1('D1').value, 'Keep');
    expect(sheet.cellA1('C2').value, 'Last');
  });

  test('normalizes Windows OCR lines and keeps the workbook XML valid', () {
    const source = '\uFEFFHeader\tCount\r\nA\u0000B\t001\r\n';
    expect(normalizeOcrTableTsv(source), 'Header\tCount\nA\u0000B\t001');
    final bytes = buildOcrTableXlsx(source);
    expect(XlsxGridReader.readSheet(bytes), [
      ['Header', 'Count'],
      ['A\uFFFDB', '001'],
    ]);
    expect(normalizeOcrTableTsv('A\n\n'), 'A\n');
  });
}
