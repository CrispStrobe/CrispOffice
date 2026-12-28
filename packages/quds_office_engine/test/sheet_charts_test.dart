import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

void main() {
  SmlWorkbook book([List<List<Object?>>? rows]) {
    final sheet = SmlWorksheet(name: 'My Data', sheetId: 1);
    for (final (row, values)
        in (rows ??
                [
                  ['City', 2024, 2025],
                  ['Bonn', 3, 5],
                  ['Cairo', 7, 4],
                  ['Rome', 2, 9],
                ])
            .indexed) {
      for (final (col, value) in values.indexed) {
        if (value == null) continue;
        sheet.cell(SmlCellRef(col, row))
          ..value = value is num ? value.toDouble() : value
          ..type = value is num ? SmlCellType.number : SmlCellType.string;
      }
    }
    return SmlWorkbook(sheets: [sheet]);
  }

  SmlDrawing insert(
    SmlWorkbook book, {
    ChartKind kind = ChartKind.bar,
    String range = 'A1:C4',
  }) => SheetCharts.insert(
    book,
    book.firstSheet,
    SmlRange.parse(range),
    kind: kind,
    rowsToo: true,
    col: 5,
    row: 1,
  );

  SmlWorkbook reopened(SmlWorkbook book) =>
      SheetDeserializer().readBytes(SheetSerializer().writeBytes(book));

  String partOf(SmlWorkbook book, [int sheet = 0]) => book.package!
      .getPart(book.sheets[sheet].drawings.first.sourceChartPartUri!)!
      .readText();

  List<List<double>> values(SmlDrawing drawing) => [
    for (final series in drawing.visual.importedBarChart!.series)
      [for (final point in series.points) point.value],
  ];

  test('columns show every series, with years as names', () {
    final data = book();
    final chart = insert(data).visual.importedBarChart!;
    expect(chart.series.map((series) => series.name), ['2024', '2025']);
    expect(chart.categories, ['Bonn', 'Cairo', 'Rome']);
    final again = reopened(data).firstSheet.drawings.single;
    expect(values(again), [
      [3, 7, 2],
      [5, 4, 9],
    ]);
  });

  test('wide ranges are read by rows', () {
    final data = book([
      [null, 'Mon', 'Tue', 'Wed', 'Thu'],
      ['In', 1, 2, 3, 4],
      ['Out', 4, 3, 2, 1],
    ]);
    final chart = insert(data, range: 'A1:E3').visual.importedBarChart!;
    expect(chart.series.map((series) => series.name), ['In', 'Out']);
    expect(chart.categories, ['Mon', 'Tue', 'Wed', 'Thu']);
  });

  test('numbers alone are series and no labels', () {
    final data = book([
      [3, 5],
      [8, 4],
      [1, 9],
    ]);
    final chart = insert(data, range: 'A1:B3').visual.importedBarChart!;
    expect(chart.series, hasLength(2));
    expect(chart.series.first.points, hasLength(3));
  });

  test('all series follow their cells', () {
    final data = book();
    final drawing = insert(data);
    data.firstSheet.cellA1('C4').value = 20.0;
    SheetChartData.refreshWorkbook(data);
    expect(values(drawing).last, [5, 4, 20]);
    expect(values(reopened(data).firstSheet.drawings.single).last, [5, 4, 20]);
  });

  test('a changed chart keeps its series and what else it has', () {
    final data = book();
    final drawing = insert(data);
    final part = data.package!.getPart(drawing.sourceChartPartUri!)!;
    part.writeText(
      part.readText().replaceFirst(
        '<c:invertIfNegative val="0"/>',
        '<c:invertIfNegative val="1"/>',
      ),
    );
    final display = drawing.visual.chart;
    drawing.visual.title = 'A & B';
    display
      ..showTitle = true
      ..showLegend = false
      ..showGridlines = false
      ..showDataLabels = true;
    expect(
      SheetDrawingIo.changeNativeChart(data, data.firstSheet, drawing),
      isTrue,
    );
    final next = reopened(data);
    final visual = next.firstSheet.drawings.single.visual;
    expect(visual.title, 'A & B');
    expect(visual.chart.showLegend, isFalse);
    expect(visual.chart.showGridlines, isFalse);
    expect(visual.chart.showDataLabels, isTrue);
    expect(visual.importedBarChart!.series, hasLength(2));
    expect(partOf(next), contains('invertIfNegative val="1"'));
    expect(partOf(next), isNot(contains('majorGridlines')));
  });

  test('charts keep all series when their kind changes, and in between', () {
    final data = book();
    final drawing = insert(data);
    for (final kind in [
      OfficeVisualKind.chartPie,
      OfficeVisualKind.chartLine,
      OfficeVisualKind.chartBar,
    ]) {
      drawing.visual.kind = kind;
      expect(
        SheetDrawingIo.changeNativeChart(data, data.firstSheet, drawing),
        isTrue,
      );
      expect(drawing.visual.kind, kind);
      expect('<c:ser>'.allMatches(partOf(data)), hasLength(2));
    }
    expect(values(drawing).last, [5, 4, 9]);
    expect(partOf(data), contains("<c:f>'My Data'!\$C\$2:\$C\$4</c:f>"));
  });

  test('changes that were made without the editor are saved whole too', () {
    final data = book();
    insert(data).visual.kind = OfficeVisualKind.chartBar;
    final next = reopened(data).firstSheet.drawings.single;
    expect(next.visual.kind, OfficeVisualKind.chartBar);
    expect(values(next), hasLength(2));
  });

  test('a changed chart can be put back', () {
    final data = book();
    final drawing = insert(data);
    final (before, visual) = (partOf(data), drawing.visual.copy());
    final source = SheetCharts.source(data, drawing);
    drawing.visual.kind = OfficeVisualKind.chartLine;
    SheetDrawingIo.changeNativeChart(data, data.firstSheet, drawing);
    expect(partOf(data), isNot(before));
    drawing.visual.restoreFrom(visual);
    SheetCharts.restore(data, drawing, source);
    expect(partOf(data), before);
    expect(values(drawing), hasLength(2));
  });

  test('stacks reach the sum, and shares the whole', () {
    for (final (kind, top) in [
      (ChartKind.stackedBar, 11.0),
      (ChartKind.percentStackedBar, 1.0),
    ]) {
      final chart = insert(book(), kind: kind).visual.importedBarChart!;
      final ends = chart.spans().map((span) => span.to);
      expect(ends.reduce((a, b) => a > b ? a : b), closeTo(top, 1e-9));
      expect(chart.axisTicks.last, greaterThanOrEqualTo(top));
    }
  });

  test('stacked areas lie on what is below them, also below zero', () {
    final chart = insert(
      book([
        ['City', 'a', 'b'],
        ['Bonn', 3, 5],
        ['Cairo', 7, -9],
      ]),
      kind: ChartKind.stackedArea,
      range: 'A1:C3',
    ).visual.importedBarChart!;
    expect(chart.spans().map((span) => span.to), [3, 7, 8, -2]);
    expect(chart.axisTicks.first, lessThanOrEqualTo(-2));
  });

  test('areas, rings and columns with lines are drawn as such', () {
    OfficeBarLayout layout(OfficeVisual visual) =>
        OfficeBarLayout(visual, 400, 300);
    final area = insert(book(), kind: ChartKind.stackedArea).visual;
    expect(area.importedBarChart!.areas, isTrue);
    expect(layout(area).areas, hasLength(2));
    expect(insert(book(), kind: ChartKind.donut).visual.chart.ring, isTrue);

    final data = book();
    final both = SheetDrawingIo.addNativeChart(
      data,
      data.firstSheet,
      DrawingmlCharts.linked(
        kind: ChartKind.bar,
        title: '',
        looks: const [
          LinkedSeriesLook(),
          LinkedSeriesLook(line: true, secondary: true),
        ],
        categoriesRef: "'My Data'!\$A\$2:\$A\$4",
        categories: const ['Bonn', 'Cairo', 'Rome'],
        series: const [
          (
            name: 'a',
            nameRef: null,
            valuesRef: "'My Data'!\$B\$2:\$B\$4",
            values: [3, 7, 2],
          ),
          (
            name: 'b',
            nameRef: null,
            valuesRef: "'My Data'!\$C\$2:\$C\$4",
            values: [5, 4, 9],
          ),
        ],
      ),
      name: '',
      col: 5,
      row: 1,
    ).visual;
    expect(both.importedBarChart!.linesOnSecondAxis, isTrue);
    expect(layout(both).lines.single.points, hasLength(3));
  });

  test('files that hold no values for a chart show those of the cells', () {
    final data = book();
    final drawing = insert(data);
    final part = data.package!.getPart(drawing.sourceChartPartUri!)!;
    part.writeText(
      part.readText().replaceAll(
        RegExp(r'<c:(num|str)Cache>.*?</c:\1Cache>'),
        '',
      ),
    );
    expect(values(reopened(data).firstSheet.drawings.single), [
      [3, 7, 2],
      [5, 4, 9],
    ]);
  });

  test('a copied sheet has the whole chart of its own cells', () {
    final data = book();
    insert(data);
    final copy = SmlSheets.copy(data, data.firstSheet, 'Copy');
    data.sheets.add(copy);
    copy.cellA1('C4').value = 1.0;
    final next = reopened(data);
    expect(partOf(next, 1), isNot(contains('My Data')));
    expect(values(next.sheets[1].drawings.single).last, [5, 4, 1]);
    expect(values(next.sheets[0].drawings.single).last, [5, 4, 9]);
  });
}
