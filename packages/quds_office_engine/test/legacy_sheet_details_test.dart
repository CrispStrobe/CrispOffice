import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:quds_office_engine/src/sheet/legacy/biff_drawings.dart';
import 'package:quds_office_engine/src/sheet/legacy/biff_formula.dart';
import 'package:quds_office_engine/src/sheet/legacy/biff_sheet_details.dart';
import 'package:test/test.dart';

/// Files that LibreOffice wrote for these tests, without private data.
void main() {
  Uint8List file(String name) =>
      File('test/fixtures/fidelity/$name').readAsBytesSync();

  SmlWorkbook saved(SmlWorkbook book) =>
      SheetDeserializer().readBytes(SheetSerializer().writeBytes(book));

  test('formulas are those that were typed', () {
    final sheet = LegacySheetReader.readBytes(
      file('legacy-formulas.xls'),
    ).firstSheet;
    var count = 0;
    for (var row = 1; ; row++) {
      final typed = sheet.cellA1('D$row').value;
      if (typed == null) break;
      expect(sheet.cellA1('E$row').formula, typed, reason: 'row $row');
      count++;
    }
    // All functions of the format but those that LibreOffice cannot write.
    expect(count, greaterThan(260));
  });

  for (final (state, book) in [
    ('read', LegacySheetReader.readBytes(file('legacy-details.xls'))),
    ('saved', saved(LegacySheetReader.readBytes(file('legacy-details.xls')))),
  ]) {
    group(state, () {
      final sheet = book.sheets.first;
      final styles = book.styles!;

      test('names, sheets and formulas belong together', () {
        expect(
          {for (final name in book.definedNames) name.name: name.formula},
          {'Rates': r"'Data-1'!$B$2:$B$7", 'Factor': '1.5'},
        );
        expect(sheet.cellA1('E1').formula, 'SUM(Rates)*Factor');
        expect(
          sheet.cellA1('E4').formula,
          r"'Data-1'!B2+SUM('Zwei & drei'!$A$1:$B$3)",
        );
        expect(sheet.cellA1('E6').formula, 'IFERROR(B2/0,"x""y")');
        expect(sheet.cellA1('E9').formula, 'B2-(B3-B4)');
        expect(sheet.cellA1('E13').formula, r'SUM($2:$3)');
        expect(book.sheets.map((sheet) => sheet.hidden), [false, false, true]);
        expect(book.importedActiveSheetIndex, 1);
        final filter = book.sheets[1].autoFilter!.range;
        expect('${filter.start.a1}:${filter.end.a1}', 'A1:B3');
      });

      test('cells keep their borders, their fonts and how they lie', () {
        final index = sheet.cellA1('A1').styleIndex;
        expect(styles.borderLinesAt(index), {
          'left': (style: 'thin', color: 'FF0000'),
          'right': (style: 'double', color: '0000FF'),
          'top': (style: 'mediumDashed', color: '00FF00'),
          'bottom': (style: 'hair', color: '000000'),
        });
        expect(styles.verticalAlignAt(index), SmlVAlign.top);
        expect(styles.wrapAt(index), isTrue);
        expect(styles.indentationAt(index), 2);
        expect(styles.italicAt(index), isTrue);
        expect(styles.strikeAt(index), isTrue);
        expect(styles.underlineAt(index), 'double');
        expect(
          [
            for (final cell in ['B1', 'C1'])
              styles.textRotationAt(sheet.cellA1(cell).styleIndex),
          ],
          [45, -45],
        );
      });

      test('protected sheets keep their password and what they allow', () {
        final protection = sheet.protection!;
        expect(protection.isPassword('geheim'), isTrue);
        expect(protection.isPassword('falsch'), isFalse);
        expect(protection.nativeAttributes['formatCells'], '0');
        expect(protection.nativeAttributes['selectLockedCells'], '1');
        expect(sheet.cellA1('B3').locked, isFalse);
        expect(sheet.cellA1('B2').locked, isTrue);
        expect(book.sheets[1].protection, isNull);
      });

      test('notes and links stay', () {
        final note = sheet.comments.single;
        expect(note.ref.a1, 'A3');
        expect(note.text, 'Eine Notiz\nüber zwei Zeilen – שלום');
        expect(sheet.cellA1('G1').hyperlink, 'https://example.org/a?b=1');
        expect(sheet.cellA1('G2').hyperlink, "#'Zwei & drei'!A1");
      });

      test('the view and the printed pages are as before', () {
        expect(sheet.rightToLeft, isTrue);
        expect(sheet.hiddenRows, {4});
        expect(sheet.isColumnHidden(5), isTrue);
        expect(sheet.rowOutlineLevels, {5: 1, 6: 1});
        expect(sheet.importedRowPageBreaks, {4});
        expect(sheet.importedColumnPageBreaks, {3});
        expect(sheet.headerFooter!.headerLeft, 'L');
        expect(sheet.headerFooter!.headerCenter, '&P of &N');
        expect(sheet.headerFooter!.footerRight, 'R');
        expect(sheet.printArea!.end.a1, 'E7');
        expect(sheet.printTitleRows!.start.row, 0);
        expect(sheet.printTitleCols!.start.col, 0);
      });

      test('rules for values and looks are still there', () {
        final [list, whole, cells] = sheet.validations;
        expect(list.kind, SmlValidationKind.list);
        expect(list.formula1, '"rot,grün,blau"');
        expect(list.errorStyle, 'warning');
        expect((list.promptTitle, list.prompt), ('T', 'P'));
        expect((list.errorTitle, list.error), ('ET', 'E'));
        expect(whole.operator, SmlValidationOperator.greaterThan);
        expect((whole.formula1, whole.formula2), ('B2', ''));
        expect(cells.formula1, r"'Zwei & drei'!$A$1:$A$3");
        final [high, low] = sheet.conditionalFormats;
        expect(high.kind, SmlConditionalKind.greaterThan);
        expect(
          (high.formula, high.fillRgb, high.fontRgb),
          ('5', 'FFFF00', 'FF0000'),
        );
        expect(low.kind, SmlConditionalKind.expression);
        expect((low.formula, low.fillRgb), (r'$B2<4', '00FF00'));
      });
    });
  }

  test('texts keep their fonts, and rows and columns their looks', () {
    final read = LegacySheetReader.readBytes(file('legacy-rich-text.xls'));
    for (final book in [read, saved(read)]) {
      final sheet = book.firstSheet;
      final [start, two, o, hebrew] = sheet.cellA1('A1').richString!.runs;
      expect(
        (start.text, start.family, start.size),
        ('Wasser: H', 'Calibri', 11),
      );
      expect(
        (two.text, two.verticalPosition),
        ('2', SmlRunVerticalPosition.subscript),
      );
      expect((o.text, o.family, o.size, o.rgb), ('O ', 'Arial', 14, 'FF0000'));
      expect((o.bold, o.italic), (true, true));
      expect(
        (hebrew.text, hebrew.family, hebrew.underline),
        ('שלום  x', 'Times New Roman', 'double'),
      );
      expect(sheet.cellA1('A2').richString, isNull);
      expect(sheet.cellA1('A3').richString!.runs.map((run) => run.text), [
        'All bold first',
        ' rest',
      ]);
      // None of these cells is in the file.
      expect(sheet.cellA1('C9').fillRgb, 'FFFF00');
      expect(sheet.cellA1('D9').fontBold, isTrue);
      expect(sheet.cellA1('H6').fillRgb, '00FF00');
      expect(sheet.cellA1('E9').fillRgb, isEmpty);
    }
  });

  test('pictures stay, also those within groups', () {
    final read = LegacySheetReader.readBytes(file('legacy-pictures.xls'));
    for (final book in [read, saved(read)]) {
      final sheet = book.firstSheet;
      final [cropped, left, right] = sheet.drawings;
      expect(sheet.drawings.map((drawing) => drawing.visual.title), [
        'Teil 2',
        'Teil 10',
        'Teil 11',
      ]);
      expect((cropped.col, cropped.row), (1, 2));
      final crop = cropped.visual.picture;
      expect((crop.cropLeft, crop.cropRight, crop.cropBottom), (.25, 0, 0));
      expect(crop.cropTop, closeTo(.5, .001));
      expect(cropped.twoCellEditAs, 'absolute');
      expect(cropped.visual.imageBytes!.sublist(1, 4), 'PNG'.codeUnits);
      // The second takes the lower right quarter of a group of two rows.
      expect((left.col, left.row, right.col, right.row), (4, 12, 7, 14));
      expect(left.visual.width, closeTo(2 * right.visual.width, .1));
      expect(left.visual.height, closeTo(2 * right.visual.height, .3));
      expect(right.visual.imageBytes!.sublist(0, 2), [0xFF, 0xD8]);
      expect(book.sheets[1].drawings.single.twoCellEditAs, 'twoCell');
    }
  });

  test('packed drawings of Windows are read', () {
    List<int> u16(int value) => [value & 0xFF, value >> 8 & 0xFF];
    List<int> u32(int value) => [...u16(value), ...u16(value >> 16)];
    List<int> part(int id, List<int> data, {int instance = 0}) => [
      ...u16(instance << 4 | 0x0F),
      ...u16(id),
      ...u32(data.length),
      ...data,
    ];
    final emf = Uint8List(108);
    ByteData.sublistView(emf)
      ..setUint32(0, 1, Endian.little)
      ..setUint32(40, 0x464D4520, Endian.little);
    final packed = RawDeflate.deflate(emf);
    List<int> blip(int size) => part(0xF01A, instance: 0x3D4, [
      ...List.filled(16, 0),
      ...u32(size),
      ...List.filled(28, 0),
      ...[0, 0xFE, 0x78, 0x9C],
      ...packed,
    ]);
    List<int> entry(int size) =>
        part(0xF007, [...List.filled(36, 0), ...blip(size)]);
    List<int> shape(int picture) => part(0xF004, [
      ...part(0xF00B, instance: 1, [...u16(0x4104), ...u32(picture)]),
      ...part(0xF010, [
        for (final number in [0, 1, 512, 2, 128, 3, 0, 4, 0]) ...u16(number),
      ]),
    ]);
    final sheet = SmlWorksheet(name: 'A', sheetId: 1);
    BiffDrawings(
      Uint8List.fromList(
        part(0xF000, part(0xF001, [...entry(108), ...entry(1 << 30)])),
      ),
    ).read(
      Uint8List.fromList(
        part(
          0xF002,
          // The first shape stands for the sheet. The third picture is too
          // large, and the fourth is not there.
          part(0xF003, [
            ...part(0xF004, const []),
            for (var picture = 0; picture < 4; picture++) ...shape(picture),
          ]),
        ),
      ),
      sheet,
    );
    final drawing = sheet.drawings.single;
    expect(drawing.visual.imageBytes, emf);
    expect((drawing.col, drawing.row), (1, 2));
    expect(drawing.offsetX, closeTo(sheet.columnWidth(1) / 2, .01));
    expect(drawing.offsetY, closeTo(sheet.rowHeightAt(2) / 2, .01));
  });

  test('records that LibreOffice does not write are read', () {
    final sheet = SmlWorksheet(name: 'A', sheetId: 1);
    List<int> u16(int value) => [value & 0xFF, value >> 8];
    List<int> u32(int value) => [...u16(value & 0xFFFF), ...u16(value >> 16)];
    List<int> wide(String text) => [
      for (final unit in text.codeUnits) ...u16(unit),
    ];
    final details = BiffSheetDetails(
      sheet,
      (_, _) => null,
      (index) => '$index',
    );
    void read(int id, List<int> data, [List<List<int>> more = const []]) =>
        details.read(id, Uint8List.fromList(data), [
          for (final part in more) Uint8List.fromList(part),
        ]);
    read(0x00A0, [...u16(17), ...u16(20)]);
    read(0x023E, [...u16(0x40), ...List.filled(16, 0)]);
    read(0x0862, [...List.filled(16, 0), ...u32(10)]);
    // The text of a note can go on in other letters in its next record.
    read(0x005D, [...u16(0x15), ...u16(0x12), ...u16(0x19), ...u16(7)]);
    read(
      0x01B6,
      [...List.filled(10, 0), ...u16(5), ...u16(0)],
      [
        [0, ...'ab'.codeUnits],
        [1, ...wide('אבג')],
      ],
    );
    read(0x001C, [
      ...[...u16(1), ...u16(2), ...u16(0), ...u16(7)],
      ...[...u16(4), 0, ...'Anna'.codeUnits, 0],
    ]);
    // A file in the folder above, and a place in it.
    read(0x01B8, [
      ...[...u16(0), ...u16(1), ...u16(0), ...u16(0)],
      ...List.filled(16, 0),
      ...[...u32(2), ...u32(0x09)],
      ...[0x03, 3, 0, 0, 0, 0, 0, 0, 0xC0, 0, 0, 0, 0, 0, 0, 0x46],
      ...[...u16(1), ...u32(6), ...r'x\y.x'.codeUnits, 0],
      ...[...List.filled(24, 0), ...u32(0)],
      ...[...u32(3), ...wide('A1\u0000')],
    ]);
    details.finish();
    expect(sheet.viewZoomPercent, 85);
    expect(sheet.viewShowGridlines, isFalse);
    expect(sheet.rightToLeft, isTrue);
    expect(sheet.tabColorRgb, '10');
    final note = sheet.comments.single;
    expect((note.ref.a1, note.author, note.text), ('C2', 'Anna', 'abאבג'));
    expect(sheet.cellA1('A1').hyperlink, '../x/y.x#A1');
    expect(sheet.cellOrNull(const SmlCellRef(0, 1)), isNull);
  });

  test('cells of other files and unknown functions give no formula', () {
    final names = BiffNames()..sheets.addAll([null, BiffNames.deleted]);
    String? read(List<int> steps) => BiffFormula.decode(
      Uint8List.fromList(steps),
      names,
      origin: const SmlCellRef(2, 2),
    );
    expect(read([0x3A, 0, 0, 0, 0, 0, 0]), isNull);
    expect(read([0x3A, 1, 0, 0, 0, 0, 0]), '#REF!');
    expect(read([0x21, 185, 0]), isNull);
    expect(read([0x03]), isNull);
    // Places seen from the cell go on at the other end of the sheet.
    expect(read([0x2C, 0xFF, 0xFF, 0xFD, 0xC0]), 'IV2');
    expect(read([0x2D, 0, 0, 1, 0, 0, 0xC0, 1, 0x40]), r'C3:D$2');
  });

  test('damaged files end in the error that says so, or are read', () {
    final random = Random(7);
    for (final name in [
      'legacy-details.xls',
      'legacy-shared-formula.xls',
      'legacy-pictures.xls',
      'legacy-rich-text.xls',
    ]) {
      final original = file(name);
      for (var round = 0; round < 150; round++) {
        final bytes = Uint8List.fromList(original);
        for (var i = 0; i < 1 + round ~/ 10; i++) {
          // The first sector only says where the others are.
          final place = 512 + random.nextInt(bytes.length - 512);
          bytes[place] = random.nextInt(256);
        }
        try {
          LegacySheetReader.readBytes(bytes);
        } on LegacySheetFormatException {
          continue;
        }
      }
    }
  });
}
