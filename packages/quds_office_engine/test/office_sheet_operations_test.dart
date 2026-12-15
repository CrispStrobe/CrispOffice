import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:quds_office_engine/src/automation/office_operations.dart';
import 'package:test/test.dart';

Uint8List _workbook() {
  final builder = XlsxWorkbookBuilder();
  builder.addSheet('Sales')
    ..addRow(['Region', 'Q1', 'Q2'])
    ..addRow(['North', 10, 12])
    ..addRow(['South', 7, 9])
    ..addRow(['East', 15, 3]);
  builder.addSheet('Notes')
    ..addRow(['Remark'])
    ..addRow(['Checked']);
  return builder.build();
}

/// Applies [steps] (tool name without prefix → arguments), saves with
/// recalculation and reopens the result.
Future<SmlWorkbook> _run(
  List<(String, Map<String, Object?>)> steps, {
  Uint8List? bytes,
  int maxCellVisits = 100000,
}) async {
  final document = OfficeOperationDocument.open(
    bytes ?? _workbook(),
    OfficeMacroFormat.xlsx,
    maxCellVisits: maxCellVisits,
  );
  for (final (op, args) in steps) {
    document.apply('xlsx.$op', args);
  }
  return SheetDeserializer().readBytes(await document.save(recalculate: true));
}

OfficeOperationDocument _open() =>
    OfficeOperationDocument.open(_workbook(), OfficeMacroFormat.xlsx);

SmlCell _at(SmlWorkbook book, String a1, {int sheet = 0}) =>
    book.sheets[sheet].cellA1(a1);

void main() {
  test('rangeValues writes a block, formulas and nulls', () async {
    final book = await _run([
      (
        'rangeValues',
        {
          'cell': 'E1',
          'values': [
            ['Total', true],
            ['=SUM(B2:B4)', null],
            [1.5],
          ],
        },
      ),
    ]);
    expect(_at(book, 'E1').value, 'Total');
    expect(_at(book, 'F1').value, true);
    expect(_at(book, 'E2').formula, 'SUM(B2:B4)');
    expect(_at(book, 'E2').value, 32);
    expect(_at(book, 'E3').value, 1.5);
    final document = _open();
    for (final bad in <Object?>[
      [],
      [1],
      [
        [double.nan],
      ],
      [
        [<String, Object?>{}],
      ],
    ]) {
      expect(
        () => document.apply('xlsx.rangeValues', {'cell': 'A1', 'values': bad}),
        throwsArgumentError,
      );
    }
    expect(
      () => document.apply('xlsx.rangeValues', {
        'cell': 'XFD1',
        'values': [
          [1, 2],
        ],
      }),
      throwsArgumentError,
    );
  });

  test('rangeFormula fills with relative references like Excel', () async {
    final book = await _run([
      ('rangeFormula', {'range': 'D2:E4', 'formula': '=B2*\$C\$2+C2'}),
    ]);
    expect(_at(book, 'D2').formula, 'B2*\$C\$2+C2');
    expect(_at(book, 'D4').formula, 'B4*\$C\$2+C4');
    expect(_at(book, 'E3').formula, 'C3*\$C\$2+D3');
    expect(_at(book, 'D3').value, 7 * 12 + 9);
  });

  test('rangeFormat sets italic, number format, font and colors', () async {
    final book = await _run([
      (
        'rangeFormat',
        {
          'range': 'B2:C3',
          'bold': true,
          'italic': true,
          'color': 'FF0000',
          'fill': 'FFFF00',
          'size': 14,
          'font': 'Arial',
          'alignment': 'center',
          'wrap': true,
          'numberFormat': '#,##0.00',
        },
      ),
      ('numberFormat', {'range': 'B4', 'format': '0.0%'}),
      ('cellFormat', {'cell': 'A1', 'italic': true}),
    ]);
    final styles = book.styles!;
    final b2 = _at(book, 'B2');
    expect(styles.italicAt(b2.styleIndex), isTrue);
    expect(styles.boldAt(b2.styleIndex), isTrue);
    expect(styles.fontAt(b2.styleIndex), 'FF0000');
    expect(styles.fillAt(b2.styleIndex), 'FFFF00');
    expect(styles.sizeAt(b2.styleIndex), 14);
    expect(styles.familyAt(b2.styleIndex), 'Arial');
    expect(styles.alignAt(b2.styleIndex), SmlHAlign.center);
    expect(styles.format(1234.5, b2.styleIndex), '1,234.50');
    expect(styles.format(0.25, _at(book, 'B4').styleIndex), '25.0%');
    expect(styles.italicAt(_at(book, 'A1').styleIndex), isTrue);
    expect(styles.italicAt(_at(book, 'A2').styleIndex), isFalse);
    expect(styles.boldAt(_at(book, 'B4').styleIndex), isFalse);

    // Italic can be removed again after a round trip.
    final saved = SheetSerializer().writeBytes(book, recalculate: false);
    final plain = await _run([
      ('rangeFormat', {'range': 'B2', 'italic': false}),
    ], bytes: saved);
    expect(plain.styles!.italicAt(_at(plain, 'B2').styleIndex), isFalse);
    expect(plain.styles!.boldAt(_at(plain, 'B2').styleIndex), isTrue);
    expect(plain.styles!.italicAt(_at(plain, 'C2').styleIndex), isTrue);

    final document = _open();
    for (final args in <Map<String, Object?>>[
      {'range': 'A1', 'color': 'red'},
      {'range': 'A1', 'alignment': 'middle'},
      {'range': 'A1', 'size': 0},
      {'range': 'A1', 'numberFormat': ''},
      {'range': 'A1:A1:B2', 'bold': true},
      {'range': 'A1', 'underline': true},
    ]) {
      expect(
        () => document.apply('xlsx.rangeFormat', args),
        throwsArgumentError,
        reason: '$args',
      );
    }
  });

  test('rangeClear clears contents, formats or everything', () async {
    final book = await _run([
      ('rangeFormat', {'range': 'A1:C1', 'bold': true}),
      ('cellComment', {'cell': 'B2', 'text': 'note'}),
      ('rangeClear', {'range': 'A1:A2'}),
      ('rangeClear', {'range': 'B1', 'what': 'formats'}),
      ('rangeClear', {'range': 'B2:C2', 'what': 'all'}),
    ]);
    expect(_at(book, 'A1').value, isNull);
    expect(book.styles!.boldAt(_at(book, 'A1').styleIndex), isTrue);
    expect(_at(book, 'B1').value, 'Q1');
    expect(book.styles!.boldAt(_at(book, 'B1').styleIndex), isFalse);
    expect(book.sheets.first.cellOrNull(SmlCellRef.parse('B2')), isNull);
    expect(book.sheets.first.comments, isEmpty);
    expect(_at(book, 'A3').value, 'South');
    expect(
      () => _open().apply('xlsx.rangeClear', {'range': 'A1', 'what': 'x'}),
      throwsArgumentError,
    );
  });

  test('sheet add, copy, hide, tab color, delete', () async {
    final book = await _run([
      ('sheetAdd', {'name': 'Summary', 'index': 0}),
      ('cellValue', {'sheet': 'Summary', 'cell': 'A1', 'value': 'hi'}),
      (
        'cellFormula',
        {'sheet': 'Summary', 'cell': 'A2', 'formula': '=Notes!A2'},
      ),
      ('sheetCopy', {'sheet': 'Sales', 'name': 'Sales copy'}),
      ('sheetHidden', {'sheet': 'Notes', 'hidden': true}),
      ('sheetTabColor', {'sheet': 'Sales', 'color': '00FF00'}),
      ('sheetAdd', {'name': 'Scratch'}),
      ('sheetDelete', {'sheet': 'Scratch'}),
    ]);
    expect(book.sheets.map((sheet) => sheet.name), [
      'Summary',
      'Sales',
      'Sales copy',
      'Notes',
    ]);
    expect(_at(book, 'A1').value, 'hi');
    expect(_at(book, 'A2').value, 'Checked');
    expect(_at(book, 'B2', sheet: 2).value, 10);
    expect(book.sheets[3].hidden, isTrue);
    expect(book.sheets[1].tabColorRgb, '00FF00');
    expect(book.sheets.map((sheet) => sheet.sheetId).toSet(), hasLength(4));

    final deleted = await _run([
      ('cellFormula', {'cell': 'E1', 'formula': '=Notes!A1'}),
      ('sheetDelete', {'sheet': 'Notes'}),
    ]);
    expect(deleted.sheets, hasLength(1));
    expect(_at(deleted, 'E1').formula, '#REF!');

    final document = _open();
    expect(
      () => document.apply('xlsx.sheetAdd', {'name': 'sales'}),
      throwsArgumentError,
    );
    expect(
      () => document.apply('xlsx.sheetAdd', {'name': 'a/b'}),
      throwsArgumentError,
    );
    document.apply('xlsx.sheetDelete', {'sheet': 'Notes'});
    expect(
      () => document.apply('xlsx.sheetDelete', {'sheet': 0}),
      throwsArgumentError,
    );
    expect(
      () => document.apply('xlsx.sheetHidden', {'sheet': 0, 'hidden': true}),
      throwsArgumentError,
    );
  });

  test('row and column insert/delete move data and references', () async {
    final book = await _run([
      ('cellFormula', {'cell': 'E1', 'formula': 'SUM(B2:B4)'}),
      ('cellFormula', {'sheet': 'Notes', 'cell': 'B1', 'formula': 'Sales!B3'}),
      ('definedName', {'name': 'Q1Values', 'range': 'B2:B4'}),
      ('cellComment', {'cell': 'A4', 'text': 'east'}),
      ('rowsInsert', {'at': 1, 'count': 2}),
      ('columnsInsert', {'at': 0}),
      ('rowsDelete', {'at': 5}),
    ]);
    final sheet = book.sheets.first;
    expect(_at(book, 'B4').value, 'North');
    expect(_at(book, 'C5').value, 7);
    expect(_at(book, 'B6').value, isNull);
    expect(_at(book, 'F1').formula, 'SUM(C4:C5)');
    expect(_at(book, 'F1').value, 17);
    expect(_at(book, 'B1', sheet: 1).formula, 'Sales!C5');
    expect(_at(book, 'B1', sheet: 1).value, 7);
    expect(sheet.comments, isEmpty);
    final name = book.namedRanges.single;
    expect('${name.range.start.a1}:${name.range.end.a1}', 'C4:C5');

    final columns = await _run([
      ('cellFormula', {'cell': 'E1', 'formula': 'B2+C2'}),
      ('columnsDelete', {'at': 1}),
    ]);
    expect(_at(columns, 'B2').value, 12);
    expect(_at(columns, 'D1').formula, '#REF!+B2');
    expect(
      () => _open().apply('xlsx.rowsInsert', {'at': 1, 'count': 0}),
      throwsArgumentError,
    );
  });

  test('sort orders rows with or without a header', () async {
    final book = await _run([
      ('sort', {'range': 'A1:C4', 'column': 'B', 'ascending': false}),
    ]);
    expect(
      [
        for (final r in [2, 3, 4]) _at(book, 'A$r').value,
      ],
      ['East', 'North', 'South'],
    );
    expect(_at(book, 'A1').value, 'Region');
    final noHeader = await _run([
      ('sort', {'range': 'A2:C4', 'column': 0, 'header': false}),
    ]);
    expect(
      [
        for (final r in [2, 3, 4]) _at(noHeader, 'A$r').value,
      ],
      ['East', 'North', 'South'],
    );
    expect(_at(noHeader, 'B2').value, 15);
    expect(
      () => _open().apply('xlsx.sort', {'range': 'A1:C4', 'column': 'E'}),
      throwsArgumentError,
    );
  });

  test(
    'filter, validation, conditional format, names, comments survive',
    () async {
      final book = await _run([
        ('autoFilter', {'range': 'A1:C4'}),
        ('printArea', {'range': 'A1:C4'}),
        (
          'dataValidation',
          {
            'range': 'A2:A4',
            'kind': 'list',
            'values': ['North', 'South', 'East'],
            'prompt': 'Pick a region',
          },
        ),
        (
          'dataValidation',
          {
            'range': 'B2:C4',
            'kind': 'whole',
            'operator': 'between',
            'formula1': '0',
            'formula2': '100',
            'error': 'Out of range',
          },
        ),
        (
          'conditionalFormat',
          {
            'range': 'B2:C4',
            'kind': 'cellIs',
            'operator': 'greaterThan',
            'formula': '10',
            'fill': 'FFC7CE',
            'color': '9C0006',
          },
        ),
        (
          'conditionalFormat',
          {
            'range': 'C2:C4',
            'kind': 'colorScale',
            'colors': ['FFFFFF', 'FFEB84', '63BE7B'],
          },
        ),
        ('conditionalFormat', {'range': 'B2:B4', 'kind': 'dataBar'}),
        ('definedName', {'name': 'Regions', 'range': 'A2:A4'}),
        ('cellComment', {'cell': 'B2', 'text': 'Check', 'author': 'Agent'}),
        ('cellHyperlink', {'cell': 'A2', 'url': 'https://example.com/'}),
        ('cellHyperlink', {'cell': 'A3', 'url': 'Notes!A1'}),
      ]);
      final sheet = book.sheets.first;
      expect(sheet.autoFilter!.range.end.a1, 'C4');
      expect(sheet.printArea!.end.a1, 'C4');
      expect(sheet.validations, hasLength(2));
      final list = sheet.validations.firstWhere(
        (rule) => rule.kind == SmlValidationKind.list,
      );
      expect(list.listItems, ['North', 'South', 'East']);
      expect(list.prompt, 'Pick a region');
      final whole = sheet.validations.firstWhere(
        (rule) => rule.kind == SmlValidationKind.whole,
      );
      expect((whole.formula1, whole.formula2), ('0', '100'));
      expect(
        sheet.conditionalFormats.map((rule) => rule.kind),
        containsAll([
          SmlConditionalKind.greaterThan,
          SmlConditionalKind.colorScale,
          SmlConditionalKind.dataBar,
        ]),
      );
      expect(
        sheet.conditionalFormats
            .firstWhere((rule) => rule.kind == SmlConditionalKind.colorScale)
            .colorScaleStops,
        hasLength(3),
      );
      expect(book.namedRanges.single.name, 'Regions');
      expect(sheet.comments.single.text, 'Check');
      expect(sheet.comments.single.author, 'Agent');
      expect(_at(book, 'A2').hyperlink, 'https://example.com/');
      expect(_at(book, 'A3').hyperlink, '#Notes!A1');

      final cleared = await _run([
        ('autoFilter', {'range': null}),
        ('printArea', {'range': null}),
        ('definedName', {'name': 'Regions', 'range': null}),
        ('cellComment', {'cell': 'B2', 'text': ''}),
        ('dataValidation', {'range': 'A1:C4', 'kind': 'none'}),
        ('conditionalFormat', {'range': 'A1:C4', 'kind': 'none'}),
      ], bytes: SheetSerializer().writeBytes(book, recalculate: false));
      expect(cleared.sheets.first.autoFilter, isNull);
      expect(cleared.sheets.first.printArea, isNull);
      expect(cleared.namedRanges, isEmpty);
      expect(cleared.sheets.first.comments, isEmpty);
      expect(cleared.sheets.first.validations, isEmpty);
      expect(cleared.sheets.first.conditionalFormats, isEmpty);

      final document = _open();
      for (final (op, args) in <(String, Map<String, Object?>)>[
        ('dataValidation', {'range': 'A1', 'kind': 'time', 'formula1': '0'}),
        ('dataValidation', {'range': 'A1', 'kind': 'list', 'formula1': 'a'}),
        ('dataValidation', {'range': 'A1', 'kind': 'whole', 'formula1': '1'}),
        ('conditionalFormat', {'range': 'A1', 'kind': 'cellIs'}),
        ('conditionalFormat', {'range': 'A1', 'kind': 'top', 'rank': 0}),
        ('definedName', {'name': 'A1', 'range': 'A1'}),
        ('definedName', {'name': 'Missing', 'range': null}),
        ('definedName', {'name': 'NoRange'}),
        ('cellHyperlink', {'cell': 'A1', 'url': 'javascript:alert(1)'}),
        ('autoFilter', {}),
      ]) {
        expect(
          () => document.apply('xlsx.$op', args),
          throwsArgumentError,
          reason: '$op $args',
        );
      }
    },
  );

  test('findReplace replaces values and optionally formulas', () async {
    final book = await _run([
      ('cellFormula', {'cell': 'E1', 'formula': 'SUM(B2:B3)'}),
      ('findReplace', {'find': 'th', 'replace': 'TH'}),
      ('findReplace', {'sheet': 'Notes', 'find': 'checked', 'replace': 'OK'}),
      (
        'findReplace',
        {'find': r'^E(.*)$', 'replace': r'W$1', 'regex': true, 'limit': 1},
      ),
      (
        'findReplace',
        {'find': 'B3', 'replace': 'B4', 'inFormulas': true, 'matchCase': true},
      ),
      ('findReplace', {'find': 'South', 'replace': 'S', 'wholeCell': true}),
    ]);
    expect(_at(book, 'A2').value, 'NorTH');
    expect(_at(book, 'A3').value, 'S');
    expect(_at(book, 'A4').value, 'Wast');
    expect(_at(book, 'A2', sheet: 1).value, 'OK');
    expect(_at(book, 'E1').formula, 'SUM(B2:B4)');
    expect(_at(book, 'E1').value, 32);
    expect(
      () => _open().apply('xlsx.findReplace', {'find': '(', 'regex': true}),
      throwsArgumentError,
    );
    expect(
      () => _open().apply('xlsx.findReplace', {'find': ''}),
      throwsArgumentError,
    );
  });

  test('merge, units, freeze and chart', () async {
    final book = await _run([
      ('mergeCells', {'range': 'E1:F1', 'center': false}),
      ('rowHeight', {'row': 0, 'height': 30, 'unit': 'pt'}),
      ('columnWidth', {'column': 0, 'width': 20, 'unit': 'chars'}),
      (
        'chartAdd',
        {'range': 'A1:B4', 'kind': 'bar', 'title': 'Q1', 'anchor': 'H2'},
      ),
      ('chartAdd', {'range': 'C1:C4', 'kind': 'line'}),
    ]);
    final sheet = book.sheets.first;
    expect(sheet.merges.single.a1, 'E1:F1');
    expect(sheet.rowHeights[0], closeTo(40, 0.01));
    expect(sheet.columnWidths[0], greaterThanOrEqualTo(140));
    final charts = sheet.drawings.where((d) => d.visual.isChart).toList();
    expect(charts, hasLength(2));
    final bar = charts.firstWhere(
      (d) => d.visual.kind == OfficeVisualKind.chartBar,
    );
    expect(bar.visual.points.map((p) => p.value), [10, 7, 15]);
    expect(bar.visual.points.map((p) => p.label), ['North', 'South', 'East']);
    expect((bar.col, bar.row), (7, 1));
    final line = charts.firstWhere(
      (d) => d.visual.kind == OfficeVisualKind.chartLine,
    );
    expect(line.visual.points.map((p) => p.value), [12, 9, 3]);
    final document = _open();
    for (final args in <Map<String, Object?>>[
      {'range': 'A1:B4', 'kind': 'scatter'},
      {'range': 'A1', 'kind': 'column'},
    ]) {
      expect(() => document.apply('xlsx.chartAdd', args), throwsArgumentError);
    }
    expect(
      () => document.apply('xlsx.rowHeight', {
        'row': 0,
        'height': 400,
        'unit': 'pt',
      }),
      throwsArgumentError,
    );
  });

  test('range operations charge rows times columns', () {
    final document = OfficeOperationDocument.open(
      _workbook(),
      OfficeMacroFormat.xlsx,
      maxCellVisits: 1000,
    );
    for (final (op, args) in <(String, Map<String, Object?>)>[
      ('rangeFormat', {'range': 'A1:XFD1048576', 'bold': true}),
      ('rangeFormula', {'range': 'A1:Z100', 'formula': '1'}),
      ('numberFormat', {'range': 'A1:J1000', 'format': '0'}),
      ('sort', {'range': 'A1:C1000'}),
      ('chartAdd', {'range': 'A1:A2000'}),
    ]) {
      expect(
        () => document.apply('xlsx.$op', args),
        throwsA(isA<OfficeOperationLimitException>()),
        reason: op,
      );
    }
    document.apply('xlsx.rangeFormat', {'range': 'A1:J10', 'bold': true});
  });

  test('inspect reports sheet-level details', () {
    final book = SheetDeserializer().readBytes(_workbook());
    OfficeOperationCatalog.apply(book, 'xlsx.autoFilter', {'range': 'A1:C4'});
    OfficeOperationCatalog.apply(book, 'xlsx.cellComment', {
      'cell': 'A1',
      'text': 'hello',
    });
    OfficeOperationCatalog.apply(book, 'xlsx.definedName', {
      'name': 'Data',
      'range': 'A1:C4',
    });
    final info = OfficeOperationCatalog.inspect(book);
    final first = (info['sheets']! as List).first as Map<String, Object?>;
    expect(first['hidden'], isFalse);
    expect(first['autoFilter'], 'A1:C4');
    expect((first['comments']! as List).single, containsPair('text', 'hello'));
    expect(
      (info['definedNames']! as List).single,
      containsPair('refersTo', "'Sales'!\$A\$1:\$C\$4"),
    );
  });
}
