import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  SheetEditorController sales() {
    final sheet = SmlWorksheet(name: 'Sales', sheetId: 1);
    for (final (row, values) in [
      ['City', 'Bread', 'Milk'],
      ['Bonn', 3, 5],
      ['Cairo', 7, 4],
      ['Rome', 2, 9],
    ].indexed) {
      for (final (col, value) in values.indexed) {
        sheet.cell(SmlCellRef(col, row))
          ..value = value is num ? value.toDouble() : value
          ..type = value is num ? SmlCellType.number : SmlCellType.string;
      }
    }
    final controller = SheetEditorController(
      workbook: SmlWorkbook(sheets: [sheet]),
    );
    addTearDown(controller.dispose);
    return controller;
  }

  List<String> series(SheetEditorController controller) => [
    for (final item
        in controller.selectedDrawing!.visual.importedBarChart!.series)
      item.name,
  ];

  test('one selected cell makes a chart of all around it, beside it', () {
    final controller = sales();
    controller.selection.selectCell(const SmlCellRef(1, 2));
    expect(controller.insertChart(SheetChartShape.columns), isTrue);
    expect(series(controller), ['Bread', 'Milk']);
    expect(controller.selectedDrawing!.col, greaterThan(2));
    controller.undo();
    expect(controller.sheet.drawings, isEmpty);
    controller.redo();
    expect(series(controller), ['Bread', 'Milk']);
  });

  test('cells without numbers make no chart', () {
    final controller = sales();
    controller.selection.selectCell(const SmlCellRef(8, 8));
    expect(controller.insertChart(SheetChartShape.columns), isFalse);
    expect(controller.sheet.drawings, isEmpty);
  });

  test('changes of a chart are undone and done again with all series', () {
    final controller = sales();
    controller.selection.selectCell(const SmlCellRef(0, 0));
    controller.insertChart(SheetChartShape.columns);
    final drawing = controller.selectedDrawing!;
    String saved() => SheetDrawingIo.chartXml(
      controller.workbook,
      controller.sheet,
      drawing,
    ).xml;
    final before = saved();
    controller.mutateSelectedDrawing(
      (visual) => visual.kind = OfficeVisualKind.chartLine,
    );
    final line = saved();
    expect(line, contains('lineChart'));
    expect('<c:ser>'.allMatches(line), hasLength(2));
    controller.mutateSelectedDrawing(
      (visual) => visual.chart.showLegend = false,
    );
    expect(saved(), isNot(contains('<c:legend>')));
    controller
      ..undo()
      ..undo();
    expect(saved(), before);
    expect(series(controller), ['Bread', 'Milk']);
    controller.redo();
    expect(saved(), line);
  });

  test('a chart takes another shape, and its own again', () {
    final controller = sales();
    controller.selection.selectCell(const SmlCellRef(0, 0));
    controller.insertChart(SheetChartShape.stackedColumns);
    SheetChartShape? shape() =>
        SheetChartShape.of(controller.selectedDrawing!.visual);
    controller.changeChartShape(SheetChartShape.points);
    expect(shape(), SheetChartShape.points);
    controller.changeChartShape(SheetChartShape.columnsWithLine);
    expect(shape(), SheetChartShape.columnsWithLine);
    controller
      ..undo()
      ..undo();
    expect(shape(), SheetChartShape.stackedColumns);
    expect(series(controller), ['Bread', 'Milk']);
    controller.redo();
    expect(shape(), SheetChartShape.points);
  });
}
