import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

WmlTable _table(WordEditorController controller) =>
    controller.document.sections.first.blocks.whereType<WmlTable>().single;

Future<void> _show(
  WidgetTester tester,
  Future<void> Function(BuildContext) open,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => open(context),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Future<void> _editorFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

void main() {
  setUpAll(OfficeHostFonts.ensureRegistered);

  testWidgets('Insert Table validates dimensions and creates empty cells', (
    tester,
  ) async {
    final controller = WordEditorController();
    addTearDown(controller.dispose);
    await _show(
      tester,
      (context) => showWordInsertTableDialog(context, controller),
    );
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '0');
    await tester.tap(find.text('Insert'));
    await tester.pumpAndSettle();
    expect(
      controller.document.sections.first.blocks.whereType<WmlTable>(),
      isEmpty,
    );
    await tester.enterText(fields.at(0), '2');
    await tester.enterText(fields.at(1), '4');
    await tester.enterText(fields.at(2), '60,5');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final table = _table(controller);
    expect(table.grid, [60.5, 60.5, 60.5, 60.5]);
    expect(table.rows, hasLength(2));
    expect(
      table.rows.first.cells.every(
        (cell) => (cell.blocks.single as WmlParagraph).text.isEmpty,
      ),
      isTrue,
    );
    expect(controller.tableAtCaret?.col, 0);
    controller.undo();
    expect(
      controller.document.sections.first.blocks.whereType<WmlTable>(),
      isEmpty,
    );
  });

  testWidgets('Draw Table records unequal rows and columns from strokes', (
    tester,
  ) async {
    final controller = WordEditorController();
    addTearDown(controller.dispose);
    await _show(
      tester,
      (context) => showWordDrawTableDialog(context, controller),
    );
    final surface = find.byKey(const ValueKey('word-table-drawing-surface'));
    final origin = tester.getTopLeft(surface);
    Future<void> stroke(Offset from, Offset to) async {
      final gesture = await tester.startGesture(
        origin + from,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveTo(origin + to);
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await stroke(const Offset(20, 20), const Offset(280, 190));
    await stroke(const Offset(100, 20), const Offset(100, 190));
    await stroke(const Offset(20, 75), const Offset(280, 75));
    expect(find.text('2 rows × 2 columns'), findsOneWidget);
    await tester.tap(find.text('Undo stroke'));
    await tester.pumpAndSettle();
    expect(find.text('1 rows × 2 columns'), findsOneWidget);
    await stroke(const Offset(20, 85), const Offset(280, 85));
    await tester.tap(find.text('Insert'));
    await tester.pumpAndSettle();
    final table = _table(controller);
    expect(table.grid, [80, 180]);
    expect(table.rows.map((row) => row.height), [65, 105]);
  });

  testWidgets('right-click cell layout edits its physical row and column', (
    tester,
  ) async {
    final controller = WordEditorController(
      config: const OfficeSurfaceConfig(showRulers: false),
    )..insertTable(rows: 2, columns: 2, focusFirstCell: true);
    final table = _table(controller);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QudsWordEditor(
            controller: controller,
            enableLiveProofing: false,
          ),
        ),
      ),
    );
    await _editorFrames(tester);
    final canvas = tester.renderObject<RenderWordCanvas>(
      find.byType(WordCanvas),
    );
    final cell = controller.documentLaidOut.pages.first.frames.firstWhere(
      (box) =>
          identical(box.table, table) && box.tableRow == 1 && box.tableCol == 1,
    );
    final gesture = await tester.startGesture(
      canvas.localToGlobal(
        canvas.windowForPagePoint(0, Offset(cell.x + 10, cell.y + 8)),
      ),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await _editorFrames(tester);
    expect(find.text('Table Layout…'), findsOneWidget);
    await tester.tap(find.text('Cell Layout…'));
    await _editorFrames(tester);
    await tester.enterText(find.byType(TextFormField).at(0), '140');
    await tester.enterText(find.byType(TextFormField).at(1), '48');
    await tester.tap(find.text('Exact row height'));
    final background = find.widgetWithText(TextFormField, 'Cell background');
    await tester.ensureVisible(background);
    await tester.enterText(background, '#DDEEFF');
    final wrapping = find.widgetWithText(
      DropdownButtonFormField<String>,
      'Text wrapping',
    );
    await tester.ensureVisible(wrapping);
    await tester.tap(wrapping);
    await _editorFrames(tester);
    await tester.tap(find.text('Keep on one line').last);
    await _editorFrames(tester);
    await tester.tap(find.text('Apply'));
    await _editorFrames(tester);
    expect(table.grid, [96, 140]);
    expect(table.rows[0].height, isNull);
    expect(table.rows[1].exactHeight, 48);
    expect(table.rows[1].cells[1].fillColor, 'DDEEFF');
    expect(table.rows[1].cells[1].noWrap, isTrue);
    expect(table.rows[0].cells[0].fillColor, isNull);
    controller.undo();
    expect(table.grid, [96, 96]);
    expect(table.rows[1].heightIsExact, isFalse);
    expect(table.rows[1].cells[1].fillColor, isNull);
    controller.redo();
    expect(table.rows[1].exactHeight, 48);
    expect(table.rows[1].cells[1].noWrap, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  test(
    'splitting one cell preserves other rows and round-trips through DOCX',
    () {
      final controller = WordEditorController()
        ..insertTable(rows: 2, columns: 2, focusFirstCell: true);
      final table = _table(controller);
      final other = table.rows.last.cells.first;
      controller.splitTableCell();
      expect(table.grid, [48, 48, 96]);
      expect(table.rows.first.cells, hasLength(3));
      expect(table.rows.last.cells, hasLength(2));
      expect(other.gridSpan, 2);
      controller.undo();
      expect(table.grid, [96, 96]);
      expect(other.gridSpan, 1);
      controller.redo();
      final loaded = WordEditorController()..loadBytes(controller.saveBytes());
      expect(_table(loaded).rows.last.cells.first.gridSpan, 2);
      loaded.dispose();
      controller.dispose();
    },
  );

  testWidgets('Option+Tab inserts a native DOCX tab and Tab moves cells', (
    tester,
  ) async {
    final focus = FocusNode();
    final controller = WordEditorController()
      ..insertTable(rows: 1, columns: 2, focusFirstCell: true);
    final table = _table(controller);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QudsWordEditor(
            controller: controller,
            focusNode: focus,
            enableLiveProofing: false,
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(controller.tableAtCaret?.col, 0);
    expect(
      (table.rows.single.cells.first.blocks.single as WmlParagraph).text,
      '\t',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(controller.tableAtCaret?.col, 1);
    final reopened = WordEditorController();
    reopened.loadBytes(controller.saveBytes());
    expect(
      (_table(reopened).rows.single.cells.first.blocks.single as WmlParagraph)
          .text,
      '\t',
    );
    reopened.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    focus.dispose();
    controller.dispose();
  }, variant: const TargetPlatformVariant({TargetPlatform.macOS}));

  test('table and cell layout survive undo, redo, and DOCX round trip', () {
    final controller = WordEditorController()..insertTable(rows: 2, columns: 2);
    final table = _table(controller);
    final cell = table.rows.first.cells.first;
    final paragraph = cell.blocks.single as WmlParagraph;
    controller.applyTableLayout(
      table,
      alignment: WmlJustification.center,
      cellMargin: 7,
      borders: false,
      rightToLeft: true,
      width: 240,
    );
    final section = controller.sectionAtCaret;
    final tableCells = controller.documentLaidOut.pages.first.frames.where(
      (box) => identical(box.table, table),
    );
    expect(
      tableCells.map((box) => box.x).reduce((a, b) => a < b ? a : b),
      closeTo(section.margins.left + (section.columnWidth - 240) / 2, 0.01),
    );
    controller.applyTableCellLayout(
      table,
      cell,
      rowHeight: 60,
      exactHeight: true,
      allowRowBreak: false,
      columnWidth: 150,
      textAlignment: WmlJustification.right,
    );
    expect(table.grid, [150, 120]);
    expect(paragraph.properties.justification, WmlJustification.right);
    controller.undo();
    expect(table.grid, [120, 120]);
    expect(paragraph.properties.justification, WmlJustification.left);
    controller.undo();
    expect(table.properties.cellMargin, 4);
    controller.redo();
    controller.redo();
    final reopened = WordEditorController();
    reopened.loadBytes(controller.saveBytes());
    final loaded = _table(reopened);
    expect(loaded.grid, [150, 120]);
    expect(loaded.properties.cellMargin, 7);
    expect(loaded.properties.alignment, WmlJustification.center);
    expect(loaded.properties.borders, isFalse);
    expect(loaded.properties.rightToLeft, isTrue);
    expect(loaded.rows.first.exactHeight, 60);
    expect(loaded.rows.first.cantSplit, isTrue);
    expect(
      (loaded.rows.first.cells.first.blocks.single as WmlParagraph)
          .properties
          .justification,
      WmlJustification.right,
    );
    reopened.dispose();
    controller.dispose();
  });
}
