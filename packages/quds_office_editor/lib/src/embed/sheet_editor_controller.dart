part of 'office_controller.dart';

/// Spreadsheet controller: selection, formula bar, cell IME.
class SheetEditorController extends OfficeController {
  /// SheetEditorController API.
  SheetEditorController({
    SmlWorkbook? workbook,
    String? formulaLocale,
    super.config,
    int? activeSheet,
    this.columnMetricsResolver = SheetFontMetrics.measure,
  }) : workbook = workbook ?? SmlWorkbook() {
    this.workbook.formulaLocale =
        formulaLocale ?? this.workbook.formulaLocale ?? Intl.getCurrentLocale();
    cellEditor = InlineCellEditor(
      onCommit: _commitFormula,
      onChanged: _onCellEditorChanged,
      commitOnNewline: true,
    );
    this.workbook.resolveColumnMetrics(columnMetricsResolver);
    _activeSheet = _initialSheetIndex(activeSheet);
    if (this.workbook.sheets.isNotEmpty) _restoreSheetView();
    recalculateWorkbook();
  }

  /// fromBytes API.
  factory SheetEditorController.fromBytes(
    Uint8List bytes, {
    String? password,
    String? formulaLocale,
    OfficeSurfaceConfig? config,
    SmlColumnMetricsResolver columnMetricsResolver = SheetFontMetrics.measure,
  }) {
    final SheetEditorController controller = SheetEditorController(
      config: config,
      columnMetricsResolver: columnMetricsResolver,
      formulaLocale: formulaLocale,
    );
    controller.loadBytes(bytes, password: password);
    return controller;
  }

  /// workbook API.
  SmlWorkbook workbook;

  /// Resolves actual font availability; null measurements preserve fallback.
  final SmlColumnMetricsResolver columnMetricsResolver;

  /// Reprojects dimensions after a host registers fonts. This view-only change
  /// preserves source width precision, explicit edits, dirty state and history.
  bool refreshColumnMetrics() {
    final resolved = workbook.resolveColumnMetrics(columnMetricsResolver);
    if (resolved) notifyListeners();
    return resolved;
  }

  int _activeSheet = 0;

  @override
  set config(OfficeSurfaceConfig value) {
    if (!value.allowsMutation) _cancelResize();
    super.config = value;
  }

  @override
  void syncConfig(OfficeSurfaceConfig value) {
    if (!value.allowsMutation) _cancelResize();
    super.syncConfig(value);
  }

  @override
  void setMode(OfficeInteractionMode mode) {
    if (mode != OfficeInteractionMode.editing) _cancelResize();
    super.setMode(mode);
  }

  /// selection API.
  final SelectionMatrix selection = SelectionMatrix();

  /// cellEditor API.
  late final InlineCellEditor cellEditor;

  SmlWorksheet? _cellEditSheet;
  SmlCell? _cellEditCell;
  String? _cellTextBeforeEdit;
  String? _cellTextLastObserved;

  @override
  bool get _hasPendingEdits =>
      cellEditor.editing &&
      _cellTextBeforeEdit != null &&
      cellEditor.formulaBar != _cellTextBeforeEdit;

  @override
  bool get canUndo => super.canUndo || _hasPendingEdits;

  /// selectedDrawingIndex API.
  int? selectedDrawingIndex;
  var _applyingPoint = false;
  int? _pointStart;
  int? _pointEnd;
  SmlCellRef? _pointAnchor;

  /// functionSuggestions API.
  List<FormulaFnDoc> functionSuggestions = const <FormulaFnDoc>[];

  static const protectedMessage = 'The sheet is protected.';
  static const occupiedMessage = 'The cells for the result are not empty.';
  static const invalidMessage =
      'This value does not match the data validation restrictions.';

  /// Last data-validation failure, or null.
  String? get lastValidationError => _lastValidationError;
  String? _lastValidationError;
  set lastValidationError(String? message) {
    _lastValidationError = message;
    if (message != null) onInputProblem?.call(message, refused: true);
  }

  /// Tells the host why input was refused, or what a rule of the sheet says
  /// about a value that was kept all the same. The message is one of this
  /// class and of [SmlStructureError], or was written by the sheet's author.
  void Function(String message, {required bool refused})? onInputProblem;

  /// functionSuggestionIndex API.
  var functionSuggestionIndex = 0;
  var _suppressFunctionSuggestions = false;
  String? _suppressedFunctionPrefix;

  /// activeSheetIndex API.
  int get activeSheetIndex => _activeSheet;

  /// sheet API.
  SmlWorksheet get sheet {
    if (workbook.sheets.isEmpty) {
      workbook.sheets.add(SmlWorksheet(name: 'Sheet1', sheetId: 1));
    }
    final active =
        workbook.sheets[_activeSheet.clamp(0, workbook.sheets.length - 1)];
    final metrics = workbook.columnMetrics;
    if (metrics != null) active.applyColumnMetrics(metrics.maximumDigitWidthPx);
    return active;
  }

  @override
  /// kind API.
  OpcPackageKind get kind => OpcPackageKind.sheet;

  /// The selected cell that typing goes into, or the origin of its merge.
  SmlCellRef get activeCell =>
      sheet.mergeAtRef(selection.active)?.origin ?? selection.active;

  /// Goes to the next cell of the selection, as Enter and Tab do: down its
  /// columns, or [across] its rows. False if only one cell is selected.
  bool stepInSelection({required bool across, bool back = false}) {
    final range = selection.range;
    final merge = sheet.mergeAt(range.minCol, range.minRow);
    if (range.isSingleCell ||
        merge != null && merge.c1 >= range.maxCol && merge.r1 >= range.maxRow) {
      return false;
    }
    final step = back ? -1 : 1;
    var SmlCellRef(:col, :row) = activeCell;
    // Everything may be hidden or merged; the selection may be a whole sheet.
    for (var i = 0; i < 100000; i++) {
      if (across) {
        col += step;
        if (col < range.minCol || col > range.maxCol) {
          col = back ? range.maxCol : range.minCol;
          row += step;
        }
      } else {
        row += step;
        if (row < range.minRow || row > range.maxRow) {
          row = back ? range.maxRow : range.minRow;
          col += step;
        }
      }
      if (row < range.minRow) row = range.maxRow;
      if (row > range.maxRow) row = range.minRow;
      if (col < range.minCol) col = range.maxCol;
      if (col > range.maxCol) col = range.minCol;
      if (sheet.isRowHidden(row) ||
          sheet.isColumnHidden(col) ||
          sheet.isCovered(col, row)) {
        continue;
      }
      selection.active = SmlCellRef(col, row);
      ensureCellVisible(selection.active);
      notifyListeners();
      break;
    }
    return true;
  }

  /// Name-box address: a merged block uses its origin cell only.
  String get selectionAddress {
    final SmlMerge? merge = sheet.mergeAtRef(activeCell);
    if (merge != null) {
      final SmlRange range = selection.range;
      final bool onlyThisMerge =
          range.minCol >= merge.c0 &&
          range.maxCol <= merge.c1 &&
          range.minRow >= merge.r0 &&
          range.maxRow <= merge.r1;
      if (onlyThisMerge) {
        return merge.origin.a1;
      }
    }
    final SmlRange range = selection.range;
    if (range.minCol == range.maxCol && range.minRow == range.maxRow) {
      return SmlCellRef(range.minCol, range.minRow).a1;
    }
    return '${SmlCellRef(range.minCol, range.minRow).a1}:${SmlCellRef(range.maxCol, range.maxRow).a1}';
  }

  /// Name-box label: a defined name when the selection is that range.
  String get nameBoxText {
    final SmlRange range = selection.range;
    for (final SmlNamedRange named in workbook.namedRanges) {
      if (named.sheetName.isNotEmpty && named.sheetName != sheet.name) {
        continue;
      }
      final SmlRange namedRange = named.range;
      if (namedRange.minCol == range.minCol &&
          namedRange.maxCol == range.maxCol &&
          namedRange.minRow == range.minRow &&
          namedRange.maxRow == range.maxRow) {
        return named.name;
      }
    }
    return selectionAddress;
  }

  /// Selects the workbook name [name], switching sheets when it names one.
  bool selectNamedRange(String name) {
    final SmlNamedRange? named = workbook.namedRange(name);
    if (named == null) {
      return false;
    }
    final int index = workbook.sheets.indexWhere(
      (SmlWorksheet candidate) => candidate.name == named.sheetName,
    );
    if (index >= 0) {
      _activeSheet = index;
    }
    selection
      ..kind = SheetSelectionKind.cells
      ..anchor = named.range.start
      ..focus = named.range.end;
    notifyListeners();
    return true;
  }

  /// formulaBarText API.
  String get formulaBarText {
    if (cellEditor.editing) {
      return cellEditor.formulaBar;
    }
    return _editableCellText(sheet.cell(activeCell));
  }

  /// The formula of [cell], or its value as someone would type it here.
  String _editableCellText(SmlCell cell) {
    final formula = cell.formula;
    if (formula != null && formula.isNotEmpty) {
      return formula.startsWith('=') ? formula : '=$formula';
    }
    final format = workbook.styles?.numberFormatCodeAt(cell.styleIndex);
    final value = cell.value;
    if (format == '@' && value is String) return value;
    return writeTypedCell(
      value,
      locale: workbook.formulaLocale ?? Intl.getCurrentLocale(),
      format: format ?? 'General',
      uses1904Dates: workbook.uses1904Dates,
    );
  }

  /// cellDisplayText API.
  String cellDisplayText(SmlCell cell) {
    if (cellEditor.editing &&
        cell.ref.col == activeCell.col &&
        cell.ref.row == activeCell.row) {
      return cellEditor.formulaBar;
    }
    if (cell.formula != null && cell.formula!.isNotEmpty) {
      return _formatDisplayedValue(
        FormulaEvaluator.evaluateCell(workbook, sheet, cell),
        cell.styleIndex,
      );
    }
    return _formatDisplayedValue(cell.value, cell.styleIndex);
  }

  String _formatDisplayedValue(Object? value, int styleIndex) {
    final SmlStyleSheet? styles = workbook.styles;
    if (styles != null) {
      return styles.format(
        value,
        styleIndex,
        locale: workbook.formulaLocale,
        uses1904Dates: workbook.uses1904Dates,
      );
    }
    return _formatCellValue(value);
  }

  /// recalculateWorkbook API.
  void recalculateWorkbook() {
    FormulaEvaluator.recalculate(workbook);
    SheetChartData.refreshWorkbook(workbook);
  }

  static String _formatCellValue(Object? value) {
    if (value == null) {
      return '';
    }
    if (value is num) {
      if (value == value.roundToDouble()) {
        return value.round().toString();
      }
      return value.toString();
    }
    return value.toString();
  }

  /// loadBytes API.
  void loadBytes(Uint8List bytes, {String? password}) {
    _acceptOpenedWorkbook(
      SheetDeserializer().read(OfficeRepair.open(bytes, password: password)),
      recalculate: true,
    );
  }

  /// loadBytesAsync API.
  Future<void> loadBytesAsync(
    Uint8List bytes, {
    String? password,
    void Function(OfficeOpenProgress progress)? onProgress,
  }) async {
    final SmlWorkbook opened = await OfficeIsolateOpen.workbook(
      bytes,
      password: password,
      formulaLocale: workbook.formulaLocale,
      onProgress: onProgress,
    );
    _acceptOpenedWorkbook(opened, recalculate: false);
  }

  void _acceptOpenedWorkbook(SmlWorkbook opened, {required bool recalculate}) {
    _cancelResize();
    cancelCellEdit();
    opened.formulaLocale ??= workbook.formulaLocale;
    workbook = opened;
    workbook.resolveColumnMetrics(columnMetricsResolver);
    _activeSheet = _initialSheetIndex();
    selectedDrawingIndex = null;
    _restoreSheetView();
    if (recalculate) {
      recalculateWorkbook();
    }
    _dirty = false;
    notifyListeners();
  }

  /// Publishes an already validated automation result as one undoable edit.
  /// Existing undo commands retain their references to the original workbook.
  bool applyAutomationWorkbook(SmlWorkbook updated, {required int revision}) {
    if (isDisposed ||
        !config.allowsMutation ||
        cellEditor.editing ||
        contentRevision != revision ||
        updated.sheets.isEmpty) {
      return false;
    }
    final before = workbook;
    final active = _activeSheet;
    final anchor = selection.anchor;
    final focus = selection.focus;
    final selectionKind = selection.kind;
    final drawing = selectedDrawingIndex;
    final viewOrigin = viewport.origin;
    final viewScale = viewport.scale;
    final sheetName = sheet.name;
    updated.formulaLocale ??= before.formulaLocale;
    updated.resolveColumnMetrics(columnMetricsResolver);
    final matchingSheet = updated.sheets.indexWhere(
      (candidate) => candidate.name == sheetName && !candidate.hidden,
    );
    commands.commit(
      _CallbackCommand(
        executeFn: () {
          workbook = updated;
          _activeSheet = _initialSheetIndex(matchingSheet);
          selectedDrawingIndex = null;
          _restoreSheetView();
        },
        undoFn: () {
          workbook = before;
          _activeSheet = active;
          selectedDrawingIndex = drawing;
          selection
            ..anchor = anchor
            ..focus = focus
            ..kind = selectionKind;
          viewport
            ..origin = viewOrigin
            ..scale = viewScale;
        },
      ),
    );
    findSession.clear();
    return true;
  }

  int _initialSheetIndex([int? requested]) {
    final sheets = workbook.sheets;
    final index = requested ?? workbook.importedActiveSheetIndex;
    if (index != null &&
        index >= 0 &&
        index < sheets.length &&
        !sheets[index].hidden) {
      return index;
    }
    final selected = sheets.indexWhere(
      (sheet) => !sheet.hidden && sheet.viewTabSelected == true,
    );
    if (selected >= 0) return selected;
    final firstVisible = sheets.indexWhere((sheet) => !sheet.hidden);
    return firstVisible < 0 ? 0 : firstVisible;
  }

  void _restoreSheetView() {
    final current = sheet;
    final scale = ((current.viewZoomPercent ?? 100) / 100).clamp(
      viewport.clampMin,
      viewport.clampMax,
    );
    viewport.scale = scale;
    final paneStart = current.frozenPaneTopLeft;
    final start = paneStart ?? current.viewTopLeft;
    viewport.origin = start == null
        ? Offset.zero
        : Offset(
                current.columnLeft(start.col) -
                    current.columnLeft(
                      paneStart == null ? 0 : current.freezeCols,
                    ),
                current.rowTop(start.row) -
                    current.rowTop(paneStart == null ? 0 : current.freezeRows),
              ) *
              scale;
    selection.selectCell(
      current.viewSelection ?? start ?? const SmlCellRef(0, 0),
    );
  }

  @override
  /// afterHistoryChange API.
  void afterHistoryChange() {
    recalculateWorkbook();
  }

  @override
  void undo() {
    if (!config.enableUndo || !config.allowsMutation) {
      return;
    }
    commitCellEdit();
    super.undo();
  }

  @override
  void redo() {
    if (!config.enableUndo || !config.allowsMutation) {
      return;
    }
    commitCellEdit();
    super.redo();
  }

  @override
  void commitPendingEdits() {
    if (_hasPendingEdits) {
      final SmlWorksheet target = _cellEditSheet ?? sheet;
      final SmlCell cell = _cellEditCell ?? target.cell(activeCell);
      lastValidationError = config.allowsMutation
          ? _cellInputError(target, cell, cellEditor.formulaBar)
          : 'The editor is read-only.';
      if (lastValidationError != null) {
        // Retain the visible draft if a save cannot apply it to the workbook.
        notifyListeners();
        throw StateError(lastValidationError!);
      }
    }
    commitCellEdit();
  }

  @override
  /// saveBytes API.
  Uint8List saveBytes({String? password}) {
    commitPendingEdits();
    final Uint8List bytes = SheetSerializer().writeBytes(
      workbook,
      password: password,
    );
    markClean();
    return bytes;
  }

  @override
  /// saveBytesAsync API.
  Future<Uint8List> saveBytesAsync({String? password}) {
    commitPendingEdits();
    return OfficeIsolateSave.workbook(workbook, password: password);
  }

  /// Selects the clamped worksheet index after committing any changed draft.
  /// Rejected drafts remain on their original worksheet. Selecting the current
  /// worksheet is a no-op, including its selection, viewport and editor state.
  void setActiveSheet(int index) {
    final int next = index.clamp(0, workbook.sheets.length - 1);
    if (next == _activeSheet) {
      return;
    }
    commitPendingEdits();
    _activeSheet = next;
    selectedDrawingIndex = null;
    selection.selectCell(const SmlCellRef(0, 0));
    viewport.origin = Offset.zero;
    notifyListeners();
  }

  /// Renames a worksheet and all supported local references as one history
  /// entry. Invalid/unsupported renames leave pending cell input untouched.
  /// A valid pending formula is committed before its references are rewritten.
  bool renameSheet(String name, {int? sheetIndex}) {
    if (!config.allowsMutation) return false;
    final index = sheetIndex ?? _activeSheet;
    if (index < 0 || index >= workbook.sheets.length) {
      throw RangeError.index(index, workbook.sheets, 'sheetIndex');
    }
    final target = workbook.sheets[index];
    final checked = SheetRename.prepare(workbook, target, name);
    if (checked.isEmpty) return false;
    // Validate the buffered formula before committing it, so a malformed
    // qualifier cannot create a cell command ahead of a rejected rename.
    if (cellEditor.editing &&
        cellEditor.formulaBar.trimLeft().startsWith('=')) {
      SheetRename.rewriteFormula(cellEditor.formulaBar, target.name, name);
    }
    commitPendingEdits();
    final edit = SheetRename.prepare(workbook, target, name);
    commands.commit(
      _CallbackCommand(
        executeFn: () {
          edit.apply();
          recalculateWorkbook();
        },
        undoFn: () {
          edit.undo();
          recalculateWorkbook();
        },
      ),
    );
    notifyListeners();
    return true;
  }

  /// setSheetRightToLeft API.
  void setSheetRightToLeft(bool value) {
    if (!config.allowsMutation) {
      return;
    }
    final SmlWorksheet target = sheet;
    final bool before = target.rightToLeft;
    if (before == value) {
      return;
    }
    commands.commit(
      _CallbackCommand(
        executeFn: () => target.rightToLeft = value,
        undoFn: () => target.rightToLeft = before,
      ),
    );
  }

  /// toggleSheetRightToLeft API.
  void toggleSheetRightToLeft() {
    setSheetRightToLeft(!sheet.rightToLeft);
  }

  /// hasFrozenPanes API.
  bool get hasFrozenPanes => sheet.freezeRows > 0 || sheet.freezeCols > 0;

  /// unfreezePanes API.
  void unfreezePanes() {
    _setFrozenPanes(0, 0);
  }

  /// Excel Freeze Panes: lock rows above and columns left of the selection.
  ///
  /// A full row freezes from that row (no columns). A full column freezes
  /// from that column (no rows). A cell freezes from its row and column.
  void freezePanesFromSelection() {
    if (!config.allowsMutation) {
      return;
    }
    var rows = 0;
    var cols = 0;
    if (selection.isFullRowSelection && selection.isFullColumnSelection) {
      unfreezePanes();
      return;
    }
    if (selection.isFullRowSelection) {
      rows = selection.anchor.row < selection.focus.row
          ? selection.anchor.row
          : selection.focus.row;
    } else if (selection.isFullColumnSelection) {
      cols = selection.anchor.col < selection.focus.col
          ? selection.anchor.col
          : selection.focus.col;
    } else {
      rows = selection.focus.row;
      cols = selection.focus.col;
    }
    if (rows <= 0 && cols <= 0) {
      unfreezePanes();
      return;
    }
    _setFrozenPanes(rows, cols);
  }

  /// toggleFreezePanes API.
  void toggleFreezePanes() {
    if (hasFrozenPanes) {
      unfreezePanes();
    } else {
      freezePanesFromSelection();
    }
  }

  /// freezeTopRow API.
  void freezeTopRow() {
    _setFrozenPanes(1, 0);
  }

  /// freezeFirstColumn API.
  void freezeFirstColumn() {
    _setFrozenPanes(0, 1);
  }

  void _setFrozenPanes(int rows, int cols) {
    if (!config.allowsMutation) {
      return;
    }
    final SmlWorksheet target = sheet;
    final int beforeRows = target.freezeRows;
    final int beforeCols = target.freezeCols;
    final int afterRows = rows.clamp(0, SmlWorksheet.excelRowCount - 1);
    final int afterCols = cols.clamp(0, SmlWorksheet.excelColumnCount - 1);
    if (beforeRows == afterRows && beforeCols == afterCols) {
      return;
    }
    void apply(int rowCount, int colCount) {
      target
        ..freezeRows = rowCount
        ..freezeCols = colCount;
      if (identical(sheet, target)) {
        clampSheetViewport();
      }
    }

    commands.commit(
      _CallbackCommand(
        executeFn: () => apply(afterRows, afterCols),
        undoFn: () => apply(beforeRows, beforeCols),
      ),
    );
  }

  /// canMergeAndCenter API.
  bool get canMergeAndCenter {
    if (!config.allowsMutation ||
        selection.isFullRowSelection ||
        selection.isFullColumnSelection) {
      return false;
    }
    return sheet.canMerge(selection.range) || sheet.canUnmerge(selection.range);
  }

  /// canUnmergeCells API.
  bool get canUnmergeCells =>
      config.allowsMutation && sheet.canUnmerge(selection.range);

  /// True when the selection is (or sits inside) a merged rectangle.
  bool get hasMergedSelection => sheet.canUnmerge(selection.range);

  /// Excel Merge & Center.
  void mergeAndCenter() {
    if (!canMergeAndCenter) {
      return;
    }
    final SmlRange range = selection.range;
    _mutateSheetGrid((SmlWorksheet target) {
      if (range.isSingleCell) {
        target.toggleMergeAndCenter(range);
      } else {
        target.mergeAndCenter(range);
      }
    });
    final SmlMerge? merge = sheet.mergeAt(range.minCol, range.minRow);
    if (merge != null) {
      selection.selectCell(merge.origin);
    }
    notifyListeners();
  }

  /// unmergeCells API.
  void unmergeCells() {
    if (!canUnmergeCells) {
      return;
    }
    final SmlRange range = selection.range;
    _mutateSheetGrid((SmlWorksheet target) => target.unmerge(range));
    notifyListeners();
  }

  /// toggleMergeAndCenter API.
  void toggleMergeAndCenter() {
    if (!canMergeAndCenter) {
      return;
    }
    if (hasMergedSelection &&
        (selection.range.isSingleCell ||
            (sheet.merges.length == 1 &&
                sheet.merges.first.equalsRange(selection.range)))) {
      unmergeCells();
      return;
    }
    mergeAndCenter();
  }

  static const List<String> sheetFillPalette = <String>[
    '000000',
    'FFFFFF',
    'FF0000',
    '00B050',
    '0070C0',
    'FFC000',
    '7030A0',
    'F4B183',
    'BDD7EE',
    'C6EFCE',
    '',
  ];

  /// fillRgb of the active cell.
  String get selectionFillRgb => sheet.cell(activeCell).fillRgb;

  /// fontRgb of the active cell.
  String get selectionFontRgb => sheet.cell(activeCell).fontRgb;

  /// Bold state of the active cell.
  bool get selectionFontBold => sheet.cell(activeCell).fontBold;

  /// Font size of the active cell.
  double get selectionFontSize => sheet.cell(activeCell).fontSize;

  /// Font family of the active cell.
  String get selectionFontFamily {
    final String family = sheet.cell(activeCell).fontFamily.trim();
    return family.isEmpty ? 'Calibri' : family;
  }

  /// Sets a finite font family on the selected cells.
  void setSelectionFontFamily(String family) {
    final String next = family.trim();
    if (next.isEmpty || next.length > 256) return;
    _applySelectionStyle(
      (SmlCell cell) => cell.fontFamily = next,
      needsChange: (SmlCell? cell) =>
          (cell?.fontFamily.trim().isEmpty ?? true) ||
          cell!.fontFamily.trim() != next,
    );
  }

  /// Sets bold on the selected cells as one reversible formatting command.
  void setSelectionFontBold(bool bold) {
    _applySelectionStyle(
      (SmlCell cell) => cell.fontBold = bold,
      needsChange: (SmlCell? cell) => (cell?.fontBold ?? false) != bold,
    );
  }

  /// Sets a finite, positive font size in points on the selected cells.
  void setSelectionFontSize(double size) {
    if (!size.isFinite || size <= 0) {
      return;
    }
    _applySelectionStyle(
      (SmlCell cell) => cell.fontSize = size,
      needsChange: (SmlCell? cell) => (cell?.fontSize ?? 11) != size,
    );
  }

  /// Sets horizontal alignment on the selected cells.
  void setSelectionHorizontalAlign(SmlHAlign align) {
    _applySelectionStyle(
      (SmlCell cell) => cell.horizontalAlign = align,
      needsChange: (SmlCell? cell) =>
          (cell?.horizontalAlign ?? SmlHAlign.general) != align,
    );
  }

  /// Resets the host ribbon's six formatting fields: bold, size, horizontal
  /// alignment, fill color, font color, and style index. Other modeled cell
  /// properties are outside this command's scope. Clearing colors is explicit,
  /// even when an imported native fill or font has an empty modeled RGB.
  void clearSelectionFormatting() {
    _applySelectionStyle((SmlCell cell) {
      cell
        ..fontBold = false
        ..fontSize = 11
        ..fontFamily = ''
        ..horizontalAlign = SmlHAlign.general
        ..fillRgb = ''
        ..fontRgb = ''
        ..styleIndex = 0;
    });
  }

  void _applySelectionStyle(
    void Function(SmlCell) update, {
    bool Function(SmlCell?)? needsChange,
  }) {
    if (!config.allowsMutation) {
      return;
    }
    final SmlWorksheet target = sheet;
    final SmlRange range = selection.range;
    final bool hasChange = range.cells.any(
      (SmlCellRef ref) =>
          !target.isCovered(ref.col, ref.row) &&
          !_isFilteredOut(ref.row) &&
          (needsChange?.call(target.cellOrNull(ref)) ?? true),
    );
    if (!hasChange) {
      return;
    }
    _mutateSheetGrid((SmlWorksheet owner) {
      for (final SmlCellRef ref in range.cells) {
        if (!owner.isCovered(ref.col, ref.row) && !_isFilteredOut(ref.row)) {
          update(owner.cell(ref));
        }
      }
    });
    notifyListeners();
  }

  /// setSelectionFillRgb API.
  void setSelectionFillRgb(String rgb) {
    if (!config.allowsMutation) {
      return;
    }
    final String next = SmlStyleSheet.normalizeRgb(rgb);
    final SmlRange range = selection.range;
    _mutateSheetGrid((SmlWorksheet target) {
      for (final SmlCellRef ref in range.cells) {
        if (target.isCovered(ref.col, ref.row) || _isFilteredOut(ref.row)) {
          continue;
        }
        target.cell(ref).fillRgb = next;
      }
    });
    notifyListeners();
  }

  /// setSelectionFontRgb API.
  void setSelectionFontRgb(String rgb) {
    if (!config.allowsMutation) {
      return;
    }
    final String next = SmlStyleSheet.normalizeRgb(rgb);
    final SmlRange range = selection.range;
    _mutateSheetGrid((SmlWorksheet target) {
      for (final SmlCellRef ref in range.cells) {
        if (target.isCovered(ref.col, ref.row) || _isFilteredOut(ref.row)) {
          continue;
        }
        target.cell(ref).fontRgb = next;
      }
    });
    notifyListeners();
  }

  /// cycleSelectionFillRgb API.
  void cycleSelectionFillRgb() {
    final int i = sheetFillPalette.indexOf(selectionFillRgb.toUpperCase());
    setSelectionFillRgb(sheetFillPalette[(i + 1) % sheetFillPalette.length]);
  }

  /// cycleSelectionFontRgb API.
  void cycleSelectionFontRgb() {
    final int i = sheetFillPalette.indexOf(selectionFontRgb.toUpperCase());
    setSelectionFontRgb(sheetFillPalette[(i + 1) % sheetFillPalette.length]);
  }

  /// selectedDrawing API.
  SmlDrawing? get selectedDrawing {
    final int? index = selectedDrawingIndex;
    if (index == null || index < 0 || index >= sheet.drawings.length) {
      return null;
    }
    return sheet.drawings[index];
  }

  /// selectDrawing API.
  void selectDrawing(int? index) {
    if (!config.allowsSelection) {
      selectedDrawingIndex = null;
      notifyListeners();
      return;
    }
    selectedDrawingIndex = index;
    notifyListeners();
  }

  /// deleteSelectedDrawing API.
  void deleteSelectedDrawing() {
    final int? index = selectedDrawingIndex;
    if (index == null || !config.allowsMutation) {
      return;
    }
    if (index < 0 || index >= sheet.drawings.length) {
      return;
    }
    final SmlDrawing drawing = sheet.drawings[index];
    commands.commit(
      _CallbackCommand(
        executeFn: () {
          sheet.drawings.remove(drawing);
          selectedDrawingIndex = null;
        },
        undoFn: () {
          if (!sheet.drawings.contains(drawing)) {
            sheet.drawings.insert(
              index.clamp(0, sheet.drawings.length),
              drawing,
            );
          }
          selectedDrawingIndex = sheet.drawings.indexOf(drawing);
        },
      ),
    );
    notifyListeners();
  }

  /// nudgeSelectedDrawing API.
  void nudgeSelectedDrawing(int dc, int dr) {
    final SmlDrawing? drawing = selectedDrawing;
    if (drawing == null || !config.allowsMutation) {
      return;
    }
    if (dc == 0 && dr == 0) {
      return;
    }
    final int prevCol = drawing.col;
    final int prevRow = drawing.row;
    commands.commit(
      _CallbackCommand(
        executeFn: () {
          drawing.col = (drawing.col + dc).clamp(0, 16383);
          drawing.row = (drawing.row + dr).clamp(0, 1048575);
        },
        undoFn: () {
          drawing.col = prevCol;
          drawing.row = prevRow;
        },
      ),
    );
    notifyListeners();
  }

  ({int col, int row, double ox, double oy, double w, double h})? _drawingSnap;

  /// beginDrawingTransform API.
  void beginDrawingTransform() {
    final SmlDrawing? drawing = selectedDrawing;
    if (drawing == null) {
      return;
    }
    _drawingSnap = (
      col: drawing.col,
      row: drawing.row,
      ox: drawing.offsetX,
      oy: drawing.offsetY,
      w: drawing.visual.width,
      h: drawing.visual.height,
    );
  }

  /// previewDrawingMove API.
  void previewDrawingMove(double dx, double dy) {
    final SmlDrawing? drawing = selectedDrawing;
    if (drawing == null || !config.allowsMutation) {
      return;
    }
    _placeDrawing(
      drawing,
      sheet.columnLeft(drawing.col) + drawing.offsetX + dx,
      sheet.rowTop(drawing.row) + drawing.offsetY + dy,
    );
    notifyListeners();
  }

  /// previewDrawingResize API.
  void previewDrawingResize({
    required double left,
    required double top,
    required double width,
    required double height,
  }) {
    final SmlDrawing? drawing = selectedDrawing;
    if (drawing == null || !config.allowsMutation) {
      return;
    }
    drawing.visual.width = width.clamp(40, 1200);
    drawing.visual.height = height.clamp(40, 800);
    _placeDrawing(drawing, left, top);
    notifyListeners();
  }

  /// commitDrawingTransform API.
  void commitDrawingTransform() {
    final SmlDrawing? drawing = selectedDrawing;
    final snap = _drawingSnap;
    _drawingSnap = null;
    if (drawing == null || snap == null || !config.allowsMutation) {
      return;
    }
    final int col = drawing.col;
    final int row = drawing.row;
    final double ox = drawing.offsetX;
    final double oy = drawing.offsetY;
    final double w = drawing.visual.width;
    final double h = drawing.visual.height;
    if (col == snap.col &&
        row == snap.row &&
        ox == snap.ox &&
        oy == snap.oy &&
        w == snap.w &&
        h == snap.h) {
      return;
    }
    commands.commit(
      _CallbackCommand(
        executeFn: () {
          drawing
            ..col = col
            ..row = row
            ..offsetX = ox
            ..offsetY = oy;
          drawing.visual
            ..width = w
            ..height = h;
        },
        undoFn: () {
          drawing
            ..col = snap.col
            ..row = snap.row
            ..offsetX = snap.ox
            ..offsetY = snap.oy;
          drawing.visual
            ..width = snap.w
            ..height = snap.h;
        },
      ),
    );
    notifyListeners();
  }

  void _placeDrawing(SmlDrawing drawing, double x, double y) {
    final double px = x.clamp(
      0,
      sheet.columnLeft(SmlWorksheet.excelColumnCount - 1),
    );
    final double py = y.clamp(0, sheet.rowTop(SmlWorksheet.excelRowCount - 1));
    drawing.col = sheet.columnAt(px);
    drawing.row = sheet.rowAt(py);
    drawing.offsetX = px - sheet.columnLeft(drawing.col);
    drawing.offsetY = py - sheet.rowTop(drawing.row);
  }

  /// updateSelectedDrawing API.
  void updateSelectedDrawing({
    String? title,
    OfficeVisualKind? kind,
    List<ChartPoint>? points,
    double? width,
    double? height,
  }) {
    final SmlDrawing? drawing = selectedDrawing;
    if (drawing == null || !config.allowsMutation) {
      return;
    }
    final OfficeVisual visual = drawing.visual;
    final OfficeVisualKind prevKind = visual.kind;
    final String prevTitle = visual.title;
    final List<ChartPoint> prevPoints = List<ChartPoint>.from(visual.points);
    final double prevW = visual.width;
    final double prevH = visual.height;
    commands.commit(
      _CallbackCommand(
        executeFn: () {
          if (title != null) {
            visual.title = title;
          }
          if (kind != null) {
            visual.kind = kind;
          }
          if (points != null) {
            visual.points
              ..clear()
              ..addAll(points);
          }
          if (width != null) {
            visual.width = width;
          }
          if (height != null) {
            visual.height = height;
          }
        },
        undoFn: () {
          visual
            ..kind = prevKind
            ..title = prevTitle
            ..width = prevW
            ..height = prevH;
          visual.points
            ..clear()
            ..addAll(prevPoints);
        },
      ),
    );
    notifyListeners();
  }

  /// mutateSelectedDrawing API.
  void mutateSelectedDrawing(void Function(OfficeVisual visual) edit) {
    final SmlDrawing? drawing = selectedDrawing;
    if (drawing == null || !config.allowsMutation) {
      return;
    }
    final OfficeVisual visual = drawing.visual;
    final OfficeVisual before = visual.copy();
    edit(visual);
    final OfficeVisual after = visual.copy();
    commands.commit(
      _CallbackCommand(
        executeFn: () => visual.restoreFrom(after),
        undoFn: () => visual.restoreFrom(before),
      ),
    );
    notifyListeners();
  }

  /// cycleSelectedDrawingKind API.
  void cycleSelectedDrawingKind() {
    final SmlDrawing? drawing = selectedDrawing;
    if (drawing == null) {
      return;
    }
    updateSelectedDrawing(
      kind: WordEditorController._nextVisualKind(drawing.visual.kind),
    );
  }

  @override
  /// selectAll API.
  void selectAll() {
    if (!config.allowsSelection) {
      return;
    }
    if (cellEditor.editing) {
      cellEditor.selectAll();
      notifyListeners();
      return;
    }
    selectedDrawingIndex = null;
    var maxCol = 0;
    var maxRow = 0;
    var any = false;
    for (final SmlCell cell in sheet.allCells) {
      if ((cell.value == null || cell.asString.isEmpty) &&
          (cell.formula == null || cell.formula!.isEmpty)) {
        continue;
      }
      any = true;
      if (cell.ref.col > maxCol) {
        maxCol = cell.ref.col;
      }
      if (cell.ref.row > maxRow) {
        maxRow = cell.ref.row;
      }
    }
    for (final SmlDrawing drawing in sheet.drawings) {
      any = true;
      if (drawing.col > maxCol) {
        maxCol = drawing.col;
      }
      if (drawing.row > maxRow) {
        maxRow = drawing.row;
      }
    }
    if (!any) {
      selection.selectCell(const SmlCellRef(0, 0));
    } else {
      selection.anchor = const SmlCellRef(0, 0);
      selection.focus = SmlCellRef(maxCol, maxRow);
    }
    notifyListeners();
  }

  /// moveSelection API.
  void moveSelection(int dc, int dr, {bool extend = false}) {
    if (!config.allowsSelection) {
      return;
    }
    if (selectedDrawingIndex != null && !extend) {
      nudgeSelectedDrawing(dc, dr);
      return;
    }
    selectedDrawingIndex = null;
    final from = extend ? selection.focus : activeCell;
    var col = from.col + dc;
    var row = from.row + dr;
    final SmlMerge? current = sheet.mergeAtRef(from);
    if (current != null && !extend) {
      if (dc > 0) {
        col = current.c1 + 1;
      } else if (dc < 0) {
        col = current.c0 - 1;
      }
      if (dr > 0) {
        row = current.r1 + 1;
      } else if (dr < 0) {
        row = current.r0 - 1;
      }
    }
    if (dr != 0) row = _shownRow(row, dr);
    if (dc != 0) col = _shownColumn(col, dc);
    moveSelectionTo(SmlCellRef(col, row), extend: extend);
  }

  /// Whether the filter hides [row]. Commands on a selection leave such rows
  /// alone, as in Excel, because nobody sees what happens to them.
  bool _isFilteredOut(int row) =>
      sheet.autoFilter?.isRowExcludedFromSubtotal(sheet, row) ?? false;

  /// [row], or the next one in the direction [step] that can be seen. At the
  /// end of the sheet, the nearest in the other direction.
  int _shownRow(int row, int step) {
    bool hidden(int row) =>
        sheet.isRowHidden(row) ||
        (sheet.autoFilter?.isRowHidden(sheet, row) ?? false);
    for (final by in [step.sign, -step.sign]) {
      for (
        var at = row.clamp(0, SmlWorksheet.excelRowCount - 1);
        at >= 0 && at < SmlWorksheet.excelRowCount;
        at += by
      ) {
        if (!hidden(at)) return at;
      }
    }
    return row;
  }

  /// As [_shownRow], for columns.
  int _shownColumn(int col, int step) {
    for (final by in [step.sign, -step.sign]) {
      for (
        var at = col.clamp(0, SmlWorksheet.excelColumnCount - 1);
        at >= 0 && at < SmlWorksheet.excelColumnCount;
        at += by
      ) {
        if (!sheet.isColumnHidden(at)) return at;
      }
    }
    return col;
  }

  /// jumpSelectionByOccupancy API.
  void jumpSelectionByOccupancy(int dc, int dr, {bool extend = false}) {
    if (!config.allowsSelection) {
      return;
    }
    selectedDrawingIndex = null;
    final to = sheet.sameOccupancy(
      extend ? selection.focus : activeCell,
      dc,
      dr,
    );
    moveSelectionTo(
      dr == 0
          ? SmlCellRef(_shownColumn(to.col, dc), to.row)
          : SmlCellRef(to.col, _shownRow(to.row, dr)),
      extend: extend,
    );
  }

  /// moveSelectionTo API.
  void moveSelectionTo(SmlCellRef ref, {bool extend = false}) {
    if (!config.allowsSelection) {
      return;
    }
    selectedDrawingIndex = null;
    final SmlCellRef next = SmlCellRef(
      ref.col.clamp(0, SmlWorksheet.excelColumnCount - 1),
      ref.row.clamp(0, SmlWorksheet.excelRowCount - 1),
    );
    if (extend) {
      final SmlMerge? merge = sheet.mergeAtRef(next);
      if (merge == null) {
        selection.extendTo(next);
      } else {
        final bool preferMax =
            next.col >= selection.anchor.col &&
            next.row >= selection.anchor.row;
        selection.extendTo(
          preferMax ? SmlCellRef(merge.c1, merge.r1) : merge.origin,
        );
      }
    } else {
      final SmlMerge? merge = sheet.mergeAtRef(next);
      if (merge == null) {
        selection.selectCell(next);
      } else {
        selection.selectCell(merge.origin);
      }
    }
    ensureCellVisible();
    notifyListeners();
  }

  /// panSheet API.
  void panSheet(Offset delta, {bool zoom = false}) {
    if (zoom) {
      viewport.setScale(viewport.scale * (delta.dy > 0 ? 0.9 : 1.1));
    } else {
      viewport.pan(delta);
    }
    clampSheetViewport();
    notifyListeners();
  }

  /// visibleRowPage API.
  int get visibleRowPage {
    final double inner = viewport.extent.height - 48;
    final double h = sheet.rowHeightAt(selection.focus.row) * viewport.scale;
    if (inner <= 0 || h <= 0) {
      return 10;
    }
    return (inner / h).floor().clamp(1, 200);
  }

  /// visibleColPage API.
  int get visibleColPage {
    final double inner = viewport.extent.width - 28;
    final double w = sheet.columnWidth(selection.focus.col) * viewport.scale;
    if (inner <= 0 || w <= 0) {
      return 8;
    }
    return (inner / w).floor().clamp(1, 64);
  }

  /// scrollTarget API.
  SmlCellRef scrollTarget([SmlCellRef? ref]) {
    final SmlCellRef cell = ref ?? selection.focus;
    if (selection.isFullRowSelection) {
      return SmlCellRef(lastUsedCell().col, cell.row);
    }
    if (selection.isFullColumnSelection) {
      return SmlCellRef(cell.col, lastUsedCell().row);
    }
    return cell;
  }

  /// lastUsedCell API.
  SmlCellRef lastUsedCell() {
    var maxC = 0;
    var maxR = 0;
    var any = false;
    for (final SmlCell cell in sheet.allCells) {
      if ((cell.value == null || cell.asString.isEmpty) &&
          (cell.formula == null || cell.formula!.isEmpty)) {
        continue;
      }
      any = true;
      if (cell.ref.col > maxC) {
        maxC = cell.ref.col;
      }
      if (cell.ref.row > maxR) {
        maxR = cell.ref.row;
      }
    }
    return any ? SmlCellRef(maxC, maxR) : const SmlCellRef(0, 0);
  }

  /// lastUsedColOnRow API.
  int lastUsedColOnRow(int row) {
    final SmlRow? data = sheet.rows[row];
    if (data == null || data.cells.isEmpty) {
      return 0;
    }
    var maxC = 0;
    for (final SmlCell cell in data.cells.values) {
      if ((cell.value == null || cell.asString.isEmpty) &&
          (cell.formula == null || cell.formula!.isEmpty)) {
        continue;
      }
      if (cell.ref.col > maxC) {
        maxC = cell.ref.col;
      }
    }
    return maxC;
  }

  /// ensureCellVisible API.
  void ensureCellVisible([SmlCellRef? ref]) {
    final SmlCellRef cell = ref ?? scrollTarget();
    final double scale = viewport.scale <= 0 ? 1 : viewport.scale;
    final double headW = config.showGridHeaders ? 28 : 0;
    final double headH = config.showGridHeaders ? 20 : 0;
    final double barH = config.showFormulaBar ? 28 : 0;
    final Size view = viewport.extent;
    final double frozenW = sheet.columnLeft(sheet.freezeCols) * scale;
    final double frozenH = sheet.rowTop(sheet.freezeRows) * scale;
    final double viewW = view.width > headW + 1 ? view.width - headW : 1;
    final double viewH = view.height > barH + headH + 1
        ? view.height - barH - headH
        : 1;
    final double left = sheet.columnLeft(cell.col) * scale;
    final double right = left + sheet.columnWidth(cell.col) * scale;
    final double top = sheet.rowTop(cell.row) * scale;
    final double bottom = top + sheet.rowHeightAt(cell.row) * scale;
    var ox = viewport.origin.dx;
    var oy = viewport.origin.dy;
    if (cell.col >= sheet.freezeCols) {
      if (left - ox < frozenW) {
        ox = left - frozenW;
      } else if (right > ox + viewW) {
        ox = right - viewW;
      }
    }
    if (cell.row >= sheet.freezeRows) {
      if (top - oy < frozenH) {
        oy = top - frozenH;
      } else if (bottom > oy + viewH) {
        oy = bottom - viewH;
      }
    }
    viewport.origin = Offset(ox, oy);
    clampSheetViewport();
  }

  /// clampSheetViewport API.
  void clampSheetViewport() {
    final double scale = viewport.scale <= 0 ? 1 : viewport.scale;
    final double headW = config.showGridHeaders ? 28 : 0;
    final double headH = config.showGridHeaders ? 20 : 0;
    final double barH = config.showFormulaBar ? 28 : 0;
    final Size view = viewport.extent.width <= 0 || viewport.extent.height <= 0
        ? const Size(800, 600)
        : viewport.extent;
    viewport.clampTo(
      content: SheetScrollExtent.contentSize(
        sheet: sheet,
        selection: selection,
        scale: scale,
        headW: headW,
        headH: headH,
        barH: barH,
      ),
      view: view,
    );
  }

  /// The columns that change with [col]: all selected ones if it is one.
  List<int> columnsForResize(int col) {
    if (selection.isFullColumnSelection &&
        selection.contains(SmlCellRef(col, 0))) {
      final int c0 = selection.anchor.col < selection.focus.col
          ? selection.anchor.col
          : selection.focus.col;
      final int c1 = selection.anchor.col > selection.focus.col
          ? selection.anchor.col
          : selection.focus.col;
      return <int>[for (int c = c0; c <= c1; c++) c];
    }
    return <int>[col];
  }

  /// The rows that change with [row]: all selected ones if it is one.
  List<int> rowsForResize(int row) {
    if (selection.isFullRowSelection &&
        selection.contains(SmlCellRef(0, row))) {
      final int r0 = selection.anchor.row < selection.focus.row
          ? selection.anchor.row
          : selection.focus.row;
      final int r1 = selection.anchor.row > selection.focus.row
          ? selection.anchor.row
          : selection.focus.row;
      return <int>[for (int r = r0; r <= r1; r++) r];
    }
    return <int>[row];
  }

  Map<int, SmlColumnSnapshot>? _resizeFromCols;
  Map<int, SmlRowHeightSnapshot>? _resizeFromRows;
  SmlWorksheet? _columnResizeSheet;
  SmlWorksheet? _rowResizeSheet;

  void _cancelResize() {
    final columns = _resizeFromCols;
    final columnTarget = _columnResizeSheet;
    if (columns != null && columnTarget != null) {
      for (final entry in columns.entries) {
        columnTarget.restoreColumn(entry.key, entry.value, widthOnly: true);
      }
    }
    final rows = _resizeFromRows;
    final rowTarget = _rowResizeSheet;
    if (rows != null && rowTarget != null) {
      rows.forEach(rowTarget.restoreRowHeight);
    }
    _resizeFromCols = null;
    _resizeFromRows = null;
    _columnResizeSheet = null;
    _rowResizeSheet = null;
  }

  /// Gives columns a width in pixels, or the default one for null.
  void resizeColumns(Map<int, double?> widths) {
    if (!config.allowsMutation ||
        widths.isEmpty ||
        _protectionForbids('formatColumns')) {
      return;
    }
    for (final entry in widths.entries) {
      _previewColumns([
        entry.key,
      ], entry.value ?? sheet.effectiveDefaultColumnWidthPx);
    }
    commitResize();
    notifyListeners();
  }

  /// Gives rows a height in pixels, or the default one for null.
  void resizeRows(Map<int, double?> heights) {
    if (!config.allowsMutation ||
        heights.isEmpty ||
        _protectionForbids('formatRows')) {
      return;
    }
    for (final entry in heights.entries) {
      _previewRows([
        entry.key,
      ], entry.value ?? sheet.effectiveDefaultRowHeightPx);
    }
    commitResize();
    notifyListeners();
  }

  /// Whether the selection has hidden columns to show, or rows if [rows].
  bool hasHidden({required bool rows}) {
    final range = _hiddenRange;
    return rows
        ? sheet.hiddenRows.any(
            (row) => row >= range.minRow && row <= range.maxRow,
          )
        : sheet.columnProperties.keys.any(
            (col) =>
                col >= range.minCol &&
                col <= range.maxCol &&
                sheet.isColumnHidden(col),
          );
  }

  /// The selection with hidden rows and columns before the sheet's first one
  /// that can be seen, because nobody can select those.
  SmlRange get _hiddenRange {
    var SmlRange(:minCol, :minRow, :maxCol, :maxRow) = selection.range;
    while (minCol > 0 && sheet.isColumnHidden(minCol - 1)) {
      minCol--;
    }
    while (minRow > 0 && sheet.isRowHidden(minRow - 1)) {
      minRow--;
    }
    final range = selection.range;
    return SmlRange(
      SmlCellRef(
        minCol == 0 ? 0 : range.minCol,
        minRow == 0 ? 0 : range.minRow,
      ),
      SmlCellRef(maxCol, maxRow),
    );
  }

  /// Hides the selected columns, or shows the hidden ones among them.
  void setColumnsHidden(bool hidden) {
    final target = sheet;
    final range = hidden ? selection.range : _hiddenRange;
    // A sheet without any column could not be used any more.
    if (!config.allowsMutation ||
        hidden && range.maxCol - range.minCol + 1 >= _visibleColumns) {
      return;
    }
    final cols = [
      for (var col = range.minCol; col <= range.maxCol; col++)
        if (target.isColumnHidden(col) != hidden) col,
    ];
    if (cols.isEmpty || _protectionForbids('formatColumns')) return;
    commitCellEdit();
    final before = {for (final col in cols) col: target.captureColumn(col)};
    commands.commit(
      _CallbackCommand(
        executeFn: () {
          for (final col in cols) {
            target.setColumnHidden(col, hidden: hidden);
          }
        },
        undoFn: () {
          for (final entry in before.entries) {
            target.restoreColumn(entry.key, entry.value);
          }
        },
      ),
    );
    if (hidden) {
      final col = _shownColumn(range.maxCol + 1, 1);
      selection.selectCell(SmlCellRef(col, selection.focus.row));
      ensureCellVisible();
    }
    notifyListeners();
  }

  int get _visibleColumns =>
      SmlWorksheet.excelColumnCount -
      sheet.columnProperties.keys.where(sheet.isColumnHidden).length;

  /// Hides the selected rows, or shows the hidden ones among them.
  void setRowsHidden(bool hidden) {
    final target = sheet;
    final range = hidden ? selection.range : _hiddenRange;
    if (!config.allowsMutation ||
        hidden &&
            range.maxRow - range.minRow == SmlWorksheet.excelRowCount - 1) {
      return;
    }
    final before = {...target.hiddenRows};
    final after = hidden
        ? {
            ...before,
            for (var row = range.minRow; row <= range.maxRow; row++) row,
          }
        : before
              .where((row) => row < range.minRow || row > range.maxRow)
              .toSet();
    if (before.length == after.length || _protectionForbids('formatRows')) {
      return;
    }
    commitCellEdit();
    void write(Set<int> rows) => target.hiddenRows
      ..clear()
      ..addAll(rows);
    commands.commit(
      _CallbackCommand(
        executeFn: () {
          write(after);
          recalculateWorkbook();
        },
        undoFn: () {
          write(before);
          recalculateWorkbook();
        },
      ),
    );
    if (hidden) {
      selection.selectCell(
        SmlCellRef(selection.focus.col, _shownRow(range.maxRow + 1, 1)),
      );
      ensureCellVisible();
    }
    notifyListeners();
  }

  /// previewColumnWidth API.
  void previewColumnWidth(int col, double px) {
    if (!config.allowsMutation) return;
    _previewColumns(columnsForResize(col), px);
    notifyListeners();
  }

  void _previewColumns(List<int> cols, double px) {
    final target = sheet;
    if (_resizeFromRows != null ||
        (_columnResizeSheet != null &&
            !identical(_columnResizeSheet, target))) {
      commitResize();
    }
    final original = _resizeFromCols ??= <int, SmlColumnSnapshot>{};
    _columnResizeSheet = target;
    for (final int c in cols) {
      original.putIfAbsent(c, () => target.captureColumn(c));
      target.setColumnWidth(c, px);
    }
  }

  /// previewRowHeight API.
  void previewRowHeight(int row, double px) {
    if (!config.allowsMutation) return;
    _previewRows(rowsForResize(row), px);
    notifyListeners();
  }

  void _previewRows(List<int> rows, double px) {
    final target = sheet;
    if (_resizeFromCols != null ||
        (_rowResizeSheet != null && !identical(_rowResizeSheet, target))) {
      commitResize();
    }
    final original = _resizeFromRows ??= <int, SmlRowHeightSnapshot>{};
    _rowResizeSheet = target;
    for (final int r in rows) {
      original.putIfAbsent(r, () => target.captureRowHeight(r));
      target.setRowHeight(r, px);
    }
  }

  /// Commits to the worksheet captured at preview, even after tab navigation.
  /// Losing mutation permission restores previews without history or dirtiness.
  void commitResize() {
    if (!config.allowsMutation) {
      _cancelResize();
      return;
    }
    if (_resizeFromCols != null) {
      final target = _columnResizeSheet!;
      if (!workbook.sheets.any((candidate) => identical(candidate, target))) {
        _cancelResize();
        return;
      }
      final from = _resizeFromCols!;
      final to = <int, SmlColumnSnapshot>{
        for (final int c in from.keys) c: target.captureColumn(c),
      };
      _resizeFromCols = null;
      _columnResizeSheet = null;
      var changed = false;
      for (final int c in from.keys) {
        if ((target.projectedColumnWidth(to[c]!) -
                    target.projectedColumnWidth(from[c]!))
                .abs() >=
            0.5) {
          changed = true;
          break;
        }
      }
      for (final entry in from.entries) {
        target.restoreColumn(entry.key, entry.value, widthOnly: true);
      }
      if (!changed) return;
      commands.commit(
        _CallbackCommand(
          executeFn: () {
            for (final entry in to.entries) {
              target.restoreColumn(entry.key, entry.value, widthOnly: true);
            }
          },
          undoFn: () {
            for (final entry in from.entries) {
              target.restoreColumn(entry.key, entry.value, widthOnly: true);
            }
          },
        ),
      );
      return;
    }
    if (_resizeFromRows != null) {
      final target = _rowResizeSheet!;
      if (!workbook.sheets.any((candidate) => identical(candidate, target))) {
        _cancelResize();
        return;
      }
      final from = _resizeFromRows!;
      final to = <int, SmlRowHeightSnapshot>{
        for (final int r in from.keys) r: target.captureRowHeight(r),
      };
      _resizeFromRows = null;
      _rowResizeSheet = null;
      final changed = from.keys.any(
        (r) =>
            ((to[r]!.pixels ?? target.effectiveDefaultRowHeightPx) -
                    (from[r]!.pixels ?? target.effectiveDefaultRowHeightPx))
                .abs() >=
            0.5,
      );
      from.forEach(target.restoreRowHeight);
      if (!changed) return;
      commands.commit(
        _CallbackCommand(
          executeFn: () => to.forEach(target.restoreRowHeight),
          undoFn: () => from.forEach(target.restoreRowHeight),
        ),
      );
    }
  }

  /// nudgeColumnWidth API.
  void nudgeColumnWidth(double delta) {
    if (!config.allowsMutation) {
      return;
    }
    final int col = selection.focus.col;
    previewColumnWidth(col, sheet.columnWidth(col) + delta);
    commitResize();
  }

  /// nudgeRowHeight API.
  void nudgeRowHeight(double delta) {
    if (!config.allowsMutation) {
      return;
    }
    final int row = selection.focus.row;
    previewRowHeight(row, sheet.rowHeightAt(row) + delta);
    commitResize();
  }

  @override
  /// canCopy API.
  bool get canCopy => true;

  @override
  /// copyToClipboard API.
  Future<void> copyToClipboard() async {
    await OfficeClipboard.instance.write(_captureSheetClipboard());
  }

  @override
  /// cutToClipboard API.
  Future<void> cutToClipboard() async {
    if (!canCut) {
      return;
    }
    final payload = _captureSheetClipboard(cut: true);
    await OfficeClipboard.instance.write(payload);
    if (cellEditor.editing) {
      _replaceCellEditorSelection('');
      return;
    }
    clearSelectedCells();
  }

  @override
  /// pasteFromClipboard API.
  Future<void> pasteFromClipboard({
    OfficePasteMode mode = OfficePasteMode.keepSource,
  }) async {
    if (!canPaste) {
      return;
    }
    final OfficeClipboardPayload payload = await OfficeClipboard.instance
        .read();
    if (payload.isEmpty) {
      return;
    }
    if (cellEditor.editing) {
      _replaceCellEditorSelection(payload.plain);
      return;
    }
    _pasteSheetCells(
      payload.cells.any((row) => row.any((cell) => cell.source != null))
          ? payload.cells
          : [
              for (final row in OfficeClipboardPayload.parseTsv(payload.plain))
                [for (final text in row) OfficeClipboardCell(text: text)],
            ],
      formulas: mode == OfficePasteMode.keepSource,
      from: payload.workbook,
      moved: payload.cut,
    );
  }

  OfficeClipboardPayload _captureSheetClipboard({bool cut = false}) {
    if (cellEditor.editing) {
      final String text = cellEditor.hasSelection
          ? cellEditor.formulaBar.substring(
              cellEditor.selectionStart,
              cellEditor.selectionEnd,
            )
          : cellEditor.formulaBar;
      return OfficeClipboardPayload.fromPlain(text);
    }
    final SmlRange range = selection.range;
    var r0 = range.start.row < range.end.row ? range.start.row : range.end.row;
    var r1 = range.start.row > range.end.row ? range.start.row : range.end.row;
    var c0 = range.start.col < range.end.col ? range.start.col : range.end.col;
    var c1 = range.start.col > range.end.col ? range.start.col : range.end.col;
    if (r1 - r0 > 1000 || c1 - c0 > 256) {
      var usedR = selection.focus.row;
      var usedC = selection.focus.col;
      for (final int row in sheet.rows.keys) {
        if (row > usedR) {
          usedR = row;
        }
        for (final int col in sheet.rows[row]!.cells.keys) {
          if (col > usedC) {
            usedC = col;
          }
        }
      }
      if (r1 > usedR) {
        r1 = usedR;
      }
      if (c1 > usedC) {
        c1 = usedC;
      }
    }
    final List<List<OfficeClipboardCell>> rows = <List<OfficeClipboardCell>>[];
    for (int r = r0; r <= r1; r++) {
      if (r1 > r0 && _isFilteredOut(r)) continue;
      final List<OfficeClipboardCell> row = <OfficeClipboardCell>[];
      for (int c = c0; c <= c1; c++) {
        final ref = SmlCellRef(c, r);
        final SmlCell cell = sheet.cellOrNull(ref)?.copy() ?? SmlCell(ref: ref);
        row.add(
          OfficeClipboardCell(
            value: cell.value,
            formula: cell.formula,
            type: cell.type,
            text: cellDisplayText(cell),
            source: cell,
          ),
        );
      }
      rows.add(row);
    }
    return OfficeClipboardPayload(
      kind: OfficeClipboardKind.cells,
      plain: OfficeClipboardPayload.writeTsv([
        for (final row in rows) [for (final cell in row) cell.text],
      ]),
      cells: rows,
      workbook: workbook,
      cut: cut,
    );
  }

  @override
  String? get textBeforeCaret {
    if (!config.allowsMutation) return null;
    if (!cellEditor.editing) return selectedDrawingIndex == null ? '' : null;
    return cellEditor.textBeforeCaret;
  }

  @override
  void typeText(String text, {int delete = 0}) {
    if (textBeforeCaret == null) return;
    if (cellEditor.editing) {
      cellEditor.type(text, delete: delete);
    } else if (text.isNotEmpty) {
      beginCellEdit(initial: text, replace: true);
    }
  }

  void _replaceCellEditorSelection(String insert) {
    cellEditor.replaceRange(
      cellEditor.selectionStart,
      cellEditor.selectionEnd,
      insert,
    );
  }

  /// Writes [rows] from the first selected cell on, or, if the selection is a
  /// multiple of them, into all of it. [formulas] keeps formulas and formats,
  /// otherwise only the values are written. Cells that were [moved] keep their
  /// references. Rows that the filter hides are passed over.
  void _pasteSheetCells(
    List<List<OfficeClipboardCell>> rows, {
    required bool formulas,
    SmlWorkbook? from,
    bool moved = false,
  }) {
    final width = rows.fold(0, (width, row) => math.max(width, row.length));
    if (width == 0) return;
    final range = selection.range;
    var height = range.maxRow - range.minRow + 1;
    var columns = range.maxCol - range.minCol + 1;
    // Whole rows and columns are filled as far as the sheet is used.
    final used = sheet.usedExtent();
    if (height == SmlWorksheet.excelRowCount) height = used.row + 1;
    if (columns == SmlWorksheet.excelColumnCount) columns = used.col + 1;
    final targetRows = <int>[
      for (var row = range.minRow; row < range.minRow + height; row++)
        if (!_isFilteredOut(row)) row,
    ];
    if (targetRows.isEmpty) return;
    if (targetRows.length < rows.length ||
        targetRows.length % rows.length != 0 ||
        columns % width != 0) {
      columns = width;
      while (targetRows.length > rows.length) {
        targetRows.removeLast();
      }
      for (
        var row = targetRows.last + 1;
        targetRows.length < rows.length && row < SmlWorksheet.excelRowCount;
        row++
      ) {
        if (!_isFilteredOut(row)) targetRows.add(row);
      }
    }
    columns = math.min(columns, SmlWorksheet.excelColumnCount - range.minCol);
    String? error;
    _mutateSheetGrid((target) {
      for (final (r, row) in targetRows.indexed) {
        final cells = rows[r % rows.length];
        for (var c = 0; c < columns; c++) {
          if (c % width >= cells.length) continue;
          final ref = SmlCellRef(range.minCol + c, row);
          if (target.isCovered(ref.col, ref.row)) continue;
          final cell = cells[c % width];
          final into = target.cell(ref);
          final problem = _cellInputError(
            target,
            into,
            cell.source?.asString ?? cell.text,
            // A copied number is not read again as text of this region.
            known: cell.source == null ? null : (cell.source!.value,),
          );
          if (problem != null) {
            error ??= problem;
          } else {
            _pasteSheetCell(
              target,
              into,
              cell,
              formulas: formulas,
              from: from,
              moved: moved,
            );
          }
        }
      }
    });
    lastValidationError = error;
    final last = SmlCellRef(range.minCol + columns - 1, targetRows.last);
    selection
      ..selectCell(range.start)
      ..extendTo(last);
    notifyListeners();
  }

  void _pasteSheetCell(
    SmlWorksheet target,
    SmlCell into,
    OfficeClipboardCell cell, {
    required bool formulas,
    SmlWorkbook? from,
    bool moved = false,
  }) {
    final source = cell.source;
    if (source == null) {
      FormulaEvaluator.applyInput(workbook, target, into, cell.text);
      return;
    }
    if (source.formula case final formula? when formulas) {
      final shifted = moved
          ? formula
          : FormulaRefShift.shift(
              formula,
              rows: into.ref.row - source.ref.row,
              columns: into.ref.col - source.ref.col,
            );
      FormulaEvaluator.applyInput(
        workbook,
        target,
        into,
        shifted.startsWith('=') ? shifted : '=$shifted',
      );
    } else {
      // Ends the array of a formula that was here.
      FormulaEvaluator.applyInput(workbook, target, into, '');
      final value = source.value;
      into
        ..value = value
        ..type = source.type != SmlCellType.formula
            ? source.type
            : value is bool
            ? SmlCellType.boolean
            : value is num
            ? SmlCellType.number
            : SmlCellType.string
        ..sourceRichString = formulas ? source.sourceRichString : null;
    }
    if (!formulas) return;
    into.assignFormat(source);
    if (from == null || identical(from, workbook)) return;
    // The number of a style means something else in another workbook.
    into
      ..styleIndex = (workbook.styles ??= SmlStyleSheet()).xfFor(
        numFmtCode: from.styles?.numberFormatCodeAt(source.styleIndex),
        align: source.horizontalAlign,
        fillRgb: source.fillRgb,
        fillColorExplicit: source.hasExplicitFillColorEdit,
        fontRgb: source.fontRgb,
        fontColorExplicit: source.hasExplicitFontColorEdit,
        bold: source.fontBold,
        size: source.fontSize,
        fontFamily: source.fontFamily,
        wrapText: source.wrapText,
        italic: source.fontItalic,
      )
      ..hasExplicitStyleIndex = true;
  }

  /// Fills the selection with its first row, or with its first column if
  /// [right]. A single row or column takes the cells before it.
  void fillSelection({bool right = false}) {
    if (!config.allowsMutation || cellEditor.editing) return;
    selectedDrawingIndex = null;
    final range = selection.range;
    final single = right
        ? range.minCol == range.maxCol
        : range.minRow == range.maxRow;
    var row = range.minRow;
    var col = range.minCol;
    if (single && right) col--;
    if (single && !right) {
      row--;
      while (row >= 0 && _isFilteredOut(row)) {
        row--;
      }
    }
    if (row < 0 || col < 0) return;
    while (row < range.maxRow && _isFilteredOut(row)) {
      row++;
    }
    final used = sheet.usedExtent();
    final lastRow = right
        ? range.maxRow == SmlWorksheet.excelRowCount - 1
              ? used.row
              : range.maxRow
        : row;
    final lastCol = right
        ? col
        : range.maxCol == SmlWorksheet.excelColumnCount - 1
        ? used.col
        : range.maxCol;
    OfficeClipboardCell source(int c, int r) {
      final ref = SmlCellRef(c, r);
      return OfficeClipboardCell(
        source: sheet.cellOrNull(ref)?.copy() ?? SmlCell(ref: ref),
      );
    }

    final cells = [
      for (var r = row; r <= lastRow; r++)
        if (!_isFilteredOut(r))
          [for (var c = col; c <= lastCol; c++) source(c, r)],
    ];
    if (cells.isEmpty) return;
    _pasteSheetCells(cells, formulas: true);
  }

  /// The rows of [range] that are shown. Of whole columns, those in use.
  List<int> _filledRows(SmlRange range) {
    final last = range.maxRow == SmlWorksheet.excelRowCount - 1
        ? sheet.usedExtent().row
        : range.maxRow;
    return [
      for (var row = range.minRow; row <= last; row++)
        if (!_isFilteredOut(row)) row,
    ];
  }

  List<int> _filledCols(SmlRange range) {
    final last = range.maxCol == SmlWorksheet.excelColumnCount - 1
        ? sheet.usedExtent().col
        : range.maxCol;
    return [for (var col = range.minCol; col <= last; col++) col];
  }

  /// Continues the cells of [source] into the others of [target], which is
  /// longer to one side, as dragging the corner of a selection does.
  void fillFrom(
    SmlRange source,
    SmlRange target, {
    SmlFillMode mode = SmlFillMode.auto,
  }) {
    if (!config.allowsMutation || cellEditor.editing) return;
    final down =
        target.minCol == source.minCol && target.maxCol == source.maxCol;
    final across =
        target.minRow == source.minRow && target.maxRow == source.maxRow;
    if (down == across) return;
    selectedDrawingIndex = null;
    final along = down ? _filledRows(target) : _filledCols(target);
    final first = down ? source.minRow : source.minCol;
    final last = down ? source.maxRow : source.maxCol;
    final start = along.indexWhere((at) => at >= first);
    if (start < 0 || along[start] > last) return;
    String? error;
    _mutateSheetGrid((sheet) {
      for (final line in down ? _filledCols(source) : _filledRows(source)) {
        SmlCellRef ref(int at) =>
            down ? SmlCellRef(line, at) : SmlCellRef(at, line);
        final problem = _continueCells(
          sheet,
          [
            for (final at in along)
              if (at >= first && at <= last) ref(at),
          ],
          [
            for (final (i, at) in along.indexed)
              if (at < first || at > last) (cell: ref(at), index: i - start),
          ],
          mode,
        );
        error ??= problem;
      }
    });
    lastValidationError = error;
    selection
      ..selectCell(target.start)
      ..extendTo(target.end);
    notifyListeners();
  }

  /// Continues the selection down as far as the column beside it goes, or the
  /// cells below it. False if there is nothing to go by.
  bool fillDownBesideNeighbor() {
    final range = selection.range;
    bool full(int col, int row) =>
        col >= 0 &&
        row < SmlWorksheet.excelRowCount &&
        (sheet.cellOrNull(SmlCellRef(col, row))?.hasContent ?? false);
    for (final col in [range.minCol - 1, range.maxCol + 1]) {
      var last = range.maxRow;
      while (full(col, last + 1)) {
        last++;
      }
      // Cells that are in use already are not written over.
      for (var row = range.maxRow + 1; row <= last; row++) {
        for (var c = range.minCol; c <= range.maxCol; c++) {
          if (full(c, row)) last = row - 1;
        }
      }
      if (last == range.maxRow) continue;
      fillFrom(range, SmlRange(range.start, SmlCellRef(range.maxCol, last)));
      return true;
    }
    return false;
  }

  /// Writes what follows the cells of [source] into [target]. Returns why it
  /// did not, if some of them do not allow it.
  String? _continueCells(
    SmlWorksheet sheet,
    List<SmlCellRef> source,
    List<({SmlCellRef cell, int index})> target,
    SmlFillMode mode,
  ) {
    String? error;
    final series = SmlFillSeries(
      [
        for (final ref in source)
          sheet.cellOrNull(ref)?.copy() ?? SmlCell(ref: ref),
      ],
      styles: workbook.styles,
      locale: workbook.formulaLocale ?? Intl.getCurrentLocale(),
      uses1904Dates: workbook.uses1904Dates,
      mode: mode,
    );
    for (final (cell: ref, :index) in target) {
      if (sheet.isCovered(ref.col, ref.row)) continue;
      var cell = series.cellAt(index);
      if (series.valueAt(index) case (:final value)?) {
        cell = cell.copy()
          ..value = value
          ..sourceRichString = null;
      }
      final into = sheet.cell(ref);
      final problem = _cellInputError(
        sheet,
        into,
        cell.asString,
        known: (cell.value,),
      );
      if (problem != null) {
        error ??= problem;
        continue;
      }
      _pasteSheetCell(
        sheet,
        into,
        OfficeClipboardCell(source: cell),
        formulas: true,
      );
    }
    return error;
  }

  /// clearSelectedCells API.
  void clearSelectedCells() {
    if (!config.allowsMutation || cellEditor.editing) {
      return;
    }
    if (selectedDrawingIndex != null) {
      deleteSelectedDrawing();
      return;
    }
    if (_refusesChange(selection.range)) return;
    commands.beginBatch();
    for (final SmlRow row in sheet.rows.values) {
      for (final SmlCell cell in row.cells.values) {
        if (selection.contains(cell.ref) &&
            !_isFilteredOut(cell.ref.row) &&
            (cell.value != null || cell.formula != null)) {
          _clearCell(cell);
        }
      }
    }
    final SmlCell focus = sheet.cell(selection.focus);
    if (focus.value != null || focus.formula != null) {
      _clearCell(focus);
    }
    commands.endBatch();
    recalculateWorkbook();
    notifyListeners();
  }

  /// Inserts as many rows as are selected, or [count], before the selection,
  /// or [after] it, or before [index].
  void insertSheetRows({required bool after, int? index, int? count}) {
    final range = selection.range;
    _changeStructure(
      rows: true,
      at: index ?? (after ? range.maxRow + 1 : range.minRow),
      count: count ?? (index != null ? 1 : range.maxRow - range.minRow + 1),
    );
  }

  /// Inserts as many columns as are selected, or [count], before the
  /// selection, or [after] it, or before [index].
  void insertSheetCols({required bool after, int? index, int? count}) {
    final range = selection.range;
    _changeStructure(
      rows: false,
      at: index ?? (after ? range.maxCol + 1 : range.minCol),
      count: count ?? (index != null ? 1 : range.maxCol - range.minCol + 1),
    );
  }

  /// Deletes the selected rows, or [count] from [index] on. Selected rows that
  /// the filter hides stay.
  void deleteSheetRows({int? index, int? count}) {
    final range = selection.range;
    final at = index ?? range.minRow;
    final rows = count ?? (index != null ? 1 : range.maxRow - range.minRow + 1);
    _changeStructure(
      rows: true,
      at: at,
      count: rows,
      delete: true,
      kept: [
        if (index == null)
          if (sheet.autoFilter?.range case final filter?)
            for (
              var row = math.max(at, filter.minRow);
              row <= math.min(at + rows - 1, filter.maxRow);
              row++
            )
              if (_isFilteredOut(row)) row,
      ],
    );
  }

  /// Deletes the selected columns, or [count] from [index] on.
  void deleteSheetCols({int? index, int? count}) {
    final range = selection.range;
    _changeStructure(
      rows: false,
      at: index ?? range.minCol,
      count: count ?? (index != null ? 1 : range.maxCol - range.minCol + 1),
      delete: true,
    );
  }

  /// Inserts or deletes rows or columns with everything that refers to them.
  void _refuseProtected() {
    lastValidationError = protectedMessage;
    notifyListeners();
  }

  /// Refuses [action] if the sheet is protected and does not allow it.
  bool _protectionForbids(String action) {
    if (sheet.protection?.allows(action) ?? true) return false;
    _refuseProtected();
    return true;
  }

  void _changeStructure({
    required bool rows,
    required int at,
    required int count,
    bool delete = false,
    List<int> kept = const [],
  }) {
    if (!config.allowsMutation || count <= 0) return;
    lastValidationError = null;
    commitCellEdit();
    if (lastValidationError != null) return;
    final target = sheet;
    final limit = rows
        ? SmlWorksheet.excelRowCount
        : SmlWorksheet.excelColumnCount;
    if (at < 0 || at >= limit) return;
    if (_protectionForbids(
      '${delete ? 'delete' : 'insert'}${rows ? 'Rows' : 'Columns'}',
    )) {
      return;
    }
    if (delete && target.protection?.enabled == true) {
      // Permission to delete rows is not permission to delete locked cells.
      final locked = target.allCells.any((cell) {
        final index = rows ? cell.ref.row : cell.ref.col;
        return index >= at &&
            index < at + count &&
            !kept.contains(index) &&
            cell.locked &&
            cell.hasContent;
      });
      if (locked) return _refuseProtected();
    }
    // From the end on, so that the first ones do not move the others.
    final edits = <SmlStructureEdit>[];
    var end = math.min(at + count, limit);
    for (final stop in [...kept.reversed, at - 1]) {
      if (end > stop + 1) {
        edits.add(
          SmlStructureEdit(
            workbook,
            target,
            rows: rows,
            at: stop + 1,
            count: end - stop - 1,
            delete: delete,
          ),
        );
      }
      end = stop;
    }
    if (edits.isEmpty) return;
    void run(Iterable<SmlStructureEdit> steps, {required bool undo}) {
      final done = <SmlStructureEdit>[];
      try {
        for (final step in steps) {
          undo ? step.undo() : step.apply();
          done.add(step);
        }
      } on SmlStructureError {
        for (final step in done.reversed) {
          step.undo();
        }
        rethrow;
      }
      recalculateWorkbook();
    }

    try {
      commands.commit(
        _CallbackCommand(
          executeFn: () => run(edits, undo: false),
          undoFn: () => run(edits.reversed, undo: true),
        ),
      );
    } on SmlStructureError catch (error) {
      lastValidationError = '${error.message}';
      notifyListeners();
      return;
    }
    selectedDrawingIndex = null;
    selection.selectCell(
      rows
          ? SmlCellRef(selection.focus.col, at)
          : SmlCellRef(at, selection.focus.row),
    );
    notifyListeners();
  }

  /// Function API.
  void _mutateSheetGrid(void Function(SmlWorksheet) mutate) {
    final SmlWorksheet target = sheet;
    final _SheetGridSnap before = _SheetGridSnap.capture(target);
    _SheetGridSnap? after;
    commands.commit(
      _CallbackCommand(
        executeFn: () {
          final _SheetGridSnap? capturedAfter = after;
          if (capturedAfter == null) {
            mutate(target);
            recalculateWorkbook();
            after = _SheetGridSnap.capture(target);
            return;
          }
          capturedAfter.restore(target);
          recalculateWorkbook();
        },
        undoFn: () {
          // Cells may have been created since, and later steps refer to them.
          after = _SheetGridSnap.capture(target);
          before.restore(target);
          recalculateWorkbook();
        },
      ),
    );
  }

  void _clearCell(SmlCell cell) {
    final Object? prevValue = cell.value;
    final String? prevFormula = cell.formula;
    final SmlCellType prevType = cell.type;
    commands.commit(
      _CallbackCommand(
        executeFn: () {
          cell.value = null;
          cell.formula = null;
          cell.type = SmlCellType.string;
        },
        undoFn: () {
          cell.value = prevValue;
          cell.formula = prevFormula;
          cell.type = prevType;
        },
      ),
    );
  }

  /// beginCellEdit API.
  void beginCellEdit({String? initial, bool replace = false, int? caret}) {
    if (!config.allowsMutation) {
      return;
    }
    commitCellEdit();
    final SmlCell lockedCell = sheet.cell(activeCell);
    if (sheet.protection?.enabled == true && lockedCell.locked) {
      lastValidationError = protectedMessage;
      notifyListeners();
      return;
    }
    if (selectedDrawingIndex != null && initial == null) {
      cycleSelectedDrawingKind();
      return;
    }
    selectedDrawingIndex = null;
    _clearPoint();
    final SmlCell cell = sheet.cell(activeCell);
    _cellEditSheet = sheet;
    _cellEditCell = cell;
    _cellTextBeforeEdit = _editableCellText(cell);
    _cellTextLastObserved = _cellTextBeforeEdit;
    final String seed = initial ?? (replace ? '' : _cellTextBeforeEdit!);
    cellEditor.begin(seed, caret: caret);
    _refreshFunctionSuggestions();
    notifyListeners();
  }

  /// canPointEditRefs API.
  bool get canPointEditRefs {
    if (!cellEditor.editing) {
      return false;
    }
    final String text = cellEditor.formulaBar.trimLeft();
    return text.isEmpty || text.startsWith('=');
  }

  /// Inserts or replaces a cell/range reference while the formula is open.
  void pointEditRef(SmlCellRef ref, {bool extend = false}) {
    if (!canPointEditRefs) {
      return;
    }
    final String lexeme = extend && _pointAnchor != null
        ? _refLexeme(_pointAnchor!, ref)
        : ref.a1;
    if (!extend) {
      _pointAnchor = ref;
    }
    final bool prefixEquals = cellEditor.formulaBar.isEmpty;
    final (int start, int end) = _pointReplaceRange();
    final String insert = prefixEquals ? '=$lexeme' : lexeme;
    _applyingPoint = true;
    cellEditor.replaceRange(start, end, insert);
    _applyingPoint = false;
    _pointStart = prefixEquals ? 1 : start;
    _pointEnd = _pointStart! + lexeme.length;
    notifyListeners();
  }

  void _onCellEditorChanged() {
    if (cellEditor.editing && _cellTextLastObserved != cellEditor.formulaBar) {
      _cellTextLastObserved = cellEditor.formulaBar;
      _contentRevision++;
    }
    if (!_applyingPoint) {
      _clearPoint();
      _suppressFunctionSuggestions = false;
    }
    _refreshFunctionSuggestions();
    notifyListeners();
  }

  /// highlightedFunction API.
  FormulaFnDoc? get highlightedFunction {
    if (functionSuggestions.isEmpty) {
      return null;
    }
    return functionSuggestions[functionSuggestionIndex.clamp(
      0,
      functionSuggestions.length - 1,
    )];
  }

  /// highlightFunctionSuggestion API.
  void highlightFunctionSuggestion(int index) {
    if (functionSuggestions.isEmpty) {
      return;
    }
    functionSuggestionIndex = index.clamp(0, functionSuggestions.length - 1);
    notifyListeners();
  }

  /// moveFunctionSuggestion API.
  void moveFunctionSuggestion(int delta) {
    if (functionSuggestions.isEmpty) {
      return;
    }
    highlightFunctionSuggestion(functionSuggestionIndex + delta);
  }

  /// dismissFunctionSuggestions API.
  void dismissFunctionSuggestions() {
    _suppressedFunctionPrefix = FormulaFunctionGuide.queryAt(
      cellEditor.formulaBar,
      cellEditor.caretIndex,
    )?.prefix;
    _suppressFunctionSuggestions = true;
    functionSuggestions = const <FormulaFnDoc>[];
    functionSuggestionIndex = 0;
    notifyListeners();
  }

  /// applyFunctionSuggestion API.
  bool applyFunctionSuggestion([int? index]) {
    if (functionSuggestions.isEmpty) {
      return false;
    }
    final FormulaNameQuery? query = FormulaFunctionGuide.queryAt(
      cellEditor.formulaBar,
      cellEditor.caretIndex,
    );
    if (query == null) {
      return false;
    }
    final FormulaFnDoc doc =
        functionSuggestions[(index ?? functionSuggestionIndex).clamp(
          0,
          functionSuggestions.length - 1,
        )];
    cellEditor.replaceRange(query.start, query.end, '${doc.name}(');
    return true;
  }

  /// deleteEditBackward API.
  void deleteEditBackward() {
    if (cellEditor.editing) {
      cellEditor.deleteBackward();
    }
  }

  /// deleteEditForward API.
  void deleteEditForward() {
    if (cellEditor.editing) {
      cellEditor.deleteForward();
    }
  }

  void _refreshFunctionSuggestions() {
    if (!cellEditor.editing) {
      functionSuggestions = const <FormulaFnDoc>[];
      functionSuggestionIndex = 0;
      return;
    }
    final FormulaNameQuery? query = FormulaFunctionGuide.queryAt(
      cellEditor.formulaBar,
      cellEditor.caretIndex,
    );
    if (query == null) {
      functionSuggestions = const <FormulaFnDoc>[];
      functionSuggestionIndex = 0;
      _suppressFunctionSuggestions = false;
      return;
    }
    if (_suppressFunctionSuggestions &&
        query.prefix == _suppressedFunctionPrefix) {
      functionSuggestions = const <FormulaFnDoc>[];
      return;
    }
    if (!_suppressFunctionSuggestions &&
        query.prefix != _suppressedFunctionPrefix) {
      functionSuggestionIndex = 0;
    }
    _suppressFunctionSuggestions = false;
    functionSuggestions = FormulaFunctionGuide.search(query.prefix);
    functionSuggestionIndex = functionSuggestionIndex.clamp(
      0,
      functionSuggestions.isEmpty ? 0 : functionSuggestions.length - 1,
    );
  }

  void _clearPoint() {
    _pointStart = null;
    _pointEnd = null;
    _pointAnchor = null;
  }

  (int, int) _pointReplaceRange() {
    if (cellEditor.hasSelection) {
      return (cellEditor.selectionStart, cellEditor.selectionEnd);
    }
    if (_pointStart != null && _pointEnd != null) {
      return (_pointStart!, _pointEnd!);
    }
    final String text = cellEditor.formulaBar;
    final int caret = cellEditor.caretIndex;
    for (final FormulaRefSpan span in FormulaRefScanner.scan(text)) {
      if (caret >= span.start && caret <= span.end) {
        return (span.start, span.end);
      }
    }
    return (caret, caret);
  }

  static String _refLexeme(SmlCellRef a, SmlCellRef b) {
    if (a.col == b.col && a.row == b.row) {
      return a.a1;
    }
    return '${a.a1}:${b.a1}';
  }

  /// placeEditCaret API.
  void placeEditCaret(int index, {bool extend = false}) {
    if (!cellEditor.editing) {
      return;
    }
    cellEditor.setCaret(index, extend: extend);
  }

  /// moveEditCaret API.
  void moveEditCaret(int delta, {bool extend = false}) {
    if (!cellEditor.editing) {
      return;
    }
    cellEditor.moveCaret(delta, extend: extend);
  }

  /// commitCellEdit API.
  void commitCellEdit() {
    _clearPoint();
    functionSuggestions = const <FormulaFnDoc>[];
    cellEditor.end();
  }

  /// cancelCellEdit API.
  void cancelCellEdit() {
    if (!cellEditor.editing) {
      return;
    }
    if (_hasPendingEdits) {
      _contentRevision++;
    }
    _clearPoint();
    functionSuggestions = const <FormulaFnDoc>[];
    cellEditor.editing = false;
    cellEditor.bridge.detach();
    _clearCellEditTracking();
    notifyListeners();
  }

  @override
  /// detachInput API.
  void detachInput() {
    if (cellEditor.editing) {
      cancelCellEdit();
    }
  }

  void _commitFormula(String text) {
    final SmlWorksheet target = _cellEditSheet ?? sheet;
    final SmlCell cell = _cellEditCell ?? target.cell(activeCell);
    final bool discardedDraft =
        _cellTextBeforeEdit != null && text != _cellTextBeforeEdit;
    _clearCellEditTracking();
    if (text == _editableCellText(cell)) {
      lastValidationError = null;
      notifyListeners();
      return;
    }
    lastValidationError = _cellInputError(target, cell, text);
    if (lastValidationError != null) {
      if (discardedDraft) {
        _contentRevision++;
      }
      notifyListeners();
      return;
    }
    // Such a rule has a message, but leaves the decision to the user.
    if (_brokenRule(target, cell, text) case final rule?
        when rule.showErrorMessage != false) {
      onInputProblem?.call(_ruleMessage(rule), refused: false);
    }
    final before = cell.copy();
    commands.commit(
      _CallbackCommand(
        executeFn: () {
          FormulaEvaluator.applyInput(workbook, target, cell, text);
          if (cell.formula == null && text.contains('\n')) cell.wrapText = true;
        },
        undoFn: () {
          cell.assign(before);
        },
      ),
    );
    recalculateWorkbook();
    notifyListeners();
  }

  void _clearCellEditTracking() {
    _cellEditSheet = null;
    _cellEditCell = null;
    _cellTextBeforeEdit = null;
    _cellTextLastObserved = null;
  }

  String? _cellInputError(
    SmlWorksheet target,
    SmlCell cell,
    String text, {
    (Object?,)? known,
  }) {
    if (target.protection?.enabled == true && cell.locked) {
      return protectedMessage;
    }
    final rule = _brokenRule(target, cell, text, known: known);
    return rule == null || rule.onlyWarns ? null : _ruleMessage(rule);
  }

  static String _ruleMessage(SmlDataValidation rule) =>
      rule.error.isEmpty ? invalidMessage : rule.error;

  /// The rule that [cell] would break if [text] was typed into it.
  SmlDataValidation? _brokenRule(
    SmlWorksheet target,
    SmlCell cell,
    String text, {
    (Object?,)? known,
  }) {
    if (!target.activeValidations.any(
      (rule) => rule.range.containsRef(cell.ref),
    )) {
      return null;
    }
    var value = known != null
        ? known.$1
        : text.trimLeft().startsWith('=')
        ? evaluateFormula(
            text.trim(),
            FormulaContext(workbook: workbook, sheet: target, origin: cell.ref),
          )
        : readTypedCell(
            text,
            locale: workbook.formulaLocale ?? Intl.getCurrentLocale(),
            uses1904Dates: workbook.uses1904Dates,
          ).value;
    if (value is FormulaSpill) value = value.rows.first.first;
    return SmlValidationCheck(workbook, target).broken(cell.ref, value, text);
  }

  /// Fixes the reference at the caret in the next way, as F4 does.
  void cycleEditReference() {
    if (!cellEditor.editing) return;
    final text = cellEditor.formulaBar;
    if (!text.trimLeft().startsWith('=')) return;
    final next = FormulaRefShift.cycle(text, cellEditor.caretIndex);
    if (next == null) return;
    cellEditor.replaceRange(0, text.length, next.formula);
    cellEditor.setCaret(next.caret);
  }

  /// Starts typing today's date in the active cell, or the time.
  void insertNow({bool time = false, DateTime? now}) {
    final at = now ?? DateTime.now();
    final day = DateTime.utc(at.year, at.month, at.day)
        .difference(
          workbook.uses1904Dates
              ? DateTime.utc(1904)
              : DateTime.utc(1899, 12, 30),
        )
        .inDays;
    final text = writeTypedCell(
      time ? (at.hour * 60 + at.minute) / 1440 : day,
      locale: workbook.formulaLocale ?? Intl.getCurrentLocale(),
      format: time ? 'hh:mm' : 'yyyy-mm-dd',
      uses1904Dates: workbook.uses1904Dates,
    );
    if (cellEditor.editing) {
      cellEditor.replaceRange(
        cellEditor.selectionStart,
        cellEditor.selectionEnd,
        text,
      );
    } else {
      beginCellEdit(initial: text, replace: true);
    }
  }

  /// Writes what is typed into all selected cells, as Ctrl+Enter does.
  void commitEditToSelection() {
    if (!cellEditor.editing) return;
    final text = cellEditor.formulaBar;
    final origin = _cellEditCell?.ref ?? activeCell;
    final target = _cellEditSheet ?? sheet;
    final range = selection.range;
    if (range.isSingleCell || !identical(target, sheet)) {
      commitPendingEdits();
      return;
    }
    final used = sheet.usedExtent();
    final cells = <(SmlCellRef, String)>[
      for (
        var row = range.minRow;
        row <=
            (selection.isFullColumnSelection
                ? math.max(used.row, origin.row)
                : range.maxRow);
        row++
      )
        for (
          var col = range.minCol;
          col <=
              (selection.isFullRowSelection
                  ? math.max(used.col, origin.col)
                  : range.maxCol);
          col++
        )
          if (!target.isCovered(col, row) && !_isFilteredOut(row))
            (
              SmlCellRef(col, row),
              text.trimLeft().startsWith('=')
                  ? FormulaRefShift.shift(
                      text,
                      rows: row - origin.row,
                      columns: col - origin.col,
                    )
                  : text,
            ),
    ];
    for (final (ref, text) in cells) {
      final problem = _cellInputError(
        target,
        target.cellOrNull(ref) ?? SmlCell(ref: ref),
        text,
      );
      if (problem != null) {
        // Nothing is written, and the draft can be corrected.
        lastValidationError = problem;
        notifyListeners();
        return;
      }
    }
    cancelCellEdit();
    lastValidationError = null;
    _mutateSheetGrid((sheet) {
      for (final (ref, text) in cells) {
        final cell = sheet.cell(ref);
        FormulaEvaluator.applyInput(workbook, sheet, cell, text);
        if (cell.formula == null && text.contains('\n')) cell.wrapText = true;
      }
    });
    notifyListeners();
  }

  /// Puts [function], such as `SUM`, below or beside the numbers that it is
  /// about. For a single cell, that is the block of numbers above it or before
  /// it, and the formula can still be changed. For a selection, each of its
  /// columns gets a result, in its last row if that is empty.
  void insertTotals([String function = 'SUM']) {
    if (!config.allowsMutation) return;
    commitPendingEdits();
    bool number(int col, int row) {
      if (col < 0 || row < 0) return false;
      final cell = sheet.cellOrNull(SmlCellRef(col, row));
      return cell != null &&
          (function == 'COUNTA'
              ? cell.hasContent
              : FormulaEvaluator.evaluateCell(workbook, sheet, cell) is num);
    }

    String call(int c0, int r0, int c1, int r1) {
      final (first, last) = (SmlCellRef(c0, r0).a1, SmlCellRef(c1, r1).a1);
      return '=$function(${first == last ? first : '$first:$last'})';
    }

    final range = selection.range;
    if (range.isSingleCell) {
      final SmlCellRef(:col, :row) = activeCell;
      // A gap between the numbers and the total is common.
      var bottom = row - 1;
      while (bottom >= 0 && row - bottom < 3 && !number(col, bottom)) {
        bottom--;
      }
      if (number(col, bottom)) {
        var top = bottom;
        while (number(col, top - 1)) {
          top--;
        }
        beginCellEdit(initial: call(col, top, col, row - 1), replace: true);
        return;
      }
      var left = col;
      while (number(left - 1, row)) {
        left--;
      }
      final text = left == col ? '=$function()' : call(left, row, col - 1, row);
      beginCellEdit(
        initial: text,
        replace: true,
        caret: left == col ? text.length - 1 : null,
      );
      return;
    }
    final used = sheet.usedExtent();
    final bottom = math.min(range.maxRow, used.row);
    final right = math.min(range.maxCol, used.col);
    final empty = [
      for (var col = range.minCol; col <= right; col++)
        if (sheet.cellOrNull(SmlCellRef(col, range.maxRow))?.hasContent ??
            false)
          col,
    ].isEmpty;
    // A single row of numbers is added up at its end.
    final across = range.minRow == range.maxRow;
    final results = <SmlCellRef, String>{};
    if (across) {
      final gap =
          !(sheet
                  .cellOrNull(SmlCellRef(range.maxCol, range.maxRow))
                  ?.hasContent ??
              false);
      final at = gap ? range.maxCol : range.maxCol + 1;
      if (at < SmlWorksheet.excelColumnCount) {
        results[SmlCellRef(at, range.minRow)] = call(
          range.minCol,
          range.minRow,
          at - 1,
          range.minRow,
        );
      }
    } else {
      final row = empty && !selection.isFullColumnSelection
          ? range.maxRow
          : bottom + 1;
      for (var col = range.minCol; col <= right; col++) {
        if (row > range.minRow && row < SmlWorksheet.excelRowCount) {
          if ([
            for (var r = range.minRow; r < row; r++)
              if (number(col, r)) r,
          ].isNotEmpty) {
            results[SmlCellRef(col, row)] = call(
              col,
              range.minRow,
              col,
              row - 1,
            );
          }
        }
      }
    }
    if (results.isEmpty) return;
    for (final MapEntry(key: ref, value: text) in results.entries) {
      final cell = sheet.cellOrNull(ref) ?? SmlCell(ref: ref);
      if (cell.hasContent || _cellInputError(sheet, cell, text) != null) {
        // Never write over something the user did not select.
        lastValidationError =
            _cellInputError(sheet, cell, text) ?? occupiedMessage;
        notifyListeners();
        return;
      }
    }
    _mutateSheetGrid((sheet) {
      for (final MapEntry(key: ref, value: text) in results.entries) {
        FormulaEvaluator.applyInput(workbook, sheet, sheet.cell(ref), text);
      }
    });
    notifyListeners();
  }

  /// Whether a protected sheet keeps the content of [range] from changing.
  bool _refusesChange(SmlRange range) {
    if (sheet.protection?.enabled != true ||
        !sheet.allCells.any(
          (cell) =>
              cell.locked && cell.hasContent && range.containsRef(cell.ref),
        )) {
      return false;
    }
    _refuseProtected();
    return true;
  }

  /// What the selected cells hold: how many have content, how many of those
  /// are numbers, and the sum of these. Null for a single cell.
  ({int filled, int numbers, num sum})? get selectionSummary {
    final range = selection.range;
    final merge = sheet.mergeAt(range.minCol, range.minRow);
    if (range.isSingleCell ||
        merge != null && merge.c1 >= range.maxCol && merge.r1 >= range.maxRow) {
      return null;
    }
    final key = (contentRevision, sheet, selectionAddress);
    if (key == _summaryKey) return _summary;
    var filled = 0;
    var numbers = 0;
    num sum = 0;
    for (final ref in FormulaContext.scanStoredCells(sheet, range, () {})) {
      if (sheet.isRowHidden(ref.row)) continue;
      final value = FormulaEvaluator.evaluateCell(
        workbook,
        sheet,
        sheet.cellOrNull(ref)!,
      );
      if (value == null || value == '') continue;
      filled++;
      if (value is num) {
        numbers++;
        sum += value;
      }
    }
    _summaryKey = key;
    return _summary = (filled: filled, numbers: numbers, sum: sum);
  }

  Object? _summaryKey;
  ({int filled, int numbers, num sum})? _summary;

  /// [value] as the active cell would show it.
  String formatLikeActiveCell(num value) {
    final cell = sheet.cellOrNull(activeCell);
    return _formatDisplayedValue(value, cell?.styleIndex ?? 0);
  }

  /// What the list of [cell] offers, or nothing if it has none.
  List<String> validationItems(SmlCellRef cell) {
    final check = SmlValidationCheck(workbook, sheet);
    return [
      for (final rule in sheet.activeValidations)
        if (rule.kind == SmlValidationKind.list && rule.range.containsRef(cell))
          ...check.items(rule, cell, label: cellDisplayText),
    ];
  }

  @override
  /// semanticsLabel API.
  String get semanticsLabel {
    final SmlDrawing? drawing = selectedDrawing;
    if (drawing != null) {
      final String title = drawing.visual.title.isEmpty
          ? config.strings.pictureLabel
          : drawing.visual.title;
      return '${config.strings.sheetEditor}, $title';
    }
    return config.strings.sheetEditor;
  }

  @override
  /// semanticsValue API.
  String get semanticsValue {
    final SmlDrawing? drawing = selectedDrawing;
    if (drawing != null) {
      final OfficeVisual v = drawing.visual;
      return '${v.kind.name} ${v.width.round()}×${v.height.round()}. ${config.strings.pictureHint}';
    }
    return '${config.strings.cellLabel} $selectionAddress $formulaBarText';
  }

  @override
  /// documentProperties API.
  OfficeDocumentProperties get documentProperties => workbook.properties;

  @override
  set documentProperties(OfficeDocumentProperties value) {
    workbook.properties = value;
    notifyListeners();
  }

  @override
  /// documentStats API.
  OfficeTextStats get documentStats => OfficeTextStats.ofWorkbook(workbook);

  @override
  /// collectFindHits API.
  List<OfficeFindHit> collectFindHits(OfficeFindOptions options) =>
      OfficeFind.inWorkbook(workbook, options);

  @override
  /// applyReplace API.
  int applyReplace(OfficeFindOptions options, {OfficeFindHit? only}) {
    final int count = OfficeFind.replaceWorkbook(workbook, options, only: only);
    if (count > 0) {
      recalculateWorkbook();
      notifyListeners();
    }
    return count;
  }

  @override
  /// exportPdf API.
  Uint8List exportPdf({
    OfficePrintSettings settings = const OfficePrintSettings(),
    SfntFont? font,
    OfficeFontSet? fonts,
  }) {
    return OfficePrint.workbook(
      workbook,
      settings: settings,
      font: font,
      fonts: fonts,
    );
  }

  @override
  /// revealFindHit API.
  void revealFindHit(OfficeFindHit hit) {
    final String? a1 = hit.a1;
    final SmlCellRef? target = a1 == null ? null : SmlCellRef.parse(a1);
    // A find result can move the selected cell without changing worksheets.
    // Finish the draft before either move; setActiveSheet intentionally does
    // nothing when its effective target is already the active worksheet.
    commitPendingEdits();
    final String? sheetName = hit.sheetName;
    if (sheetName != null) {
      for (int i = 0; i < workbook.sheets.length; i++) {
        if (workbook.sheets[i].name == sheetName) {
          setActiveSheet(i);
          break;
        }
      }
    }
    if (target != null) {
      selectedDrawingIndex = null;
      selection.selectCell(target);
      ensureCellVisible(target);
    }
    notifyListeners();
  }

  /// The selection, or the block of cells around a single selected one.
  SmlRange get _tableRange {
    final range = selection.range;
    return range.minRow == range.maxRow && range.minCol == range.maxCol
        ? SmlAnalysis.region(sheet, range.start)
        : range;
  }

  /// Sorts the rows below the header of [range], or else of the selection.
  void sortSelection({int? column, bool ascending = true, SmlRange? range}) {
    if (!config.allowsMutation) {
      return;
    }
    commitPendingEdits();
    final SmlRange rows = range ?? _tableRange;
    // The first selected row is the header; one body row cannot move.
    if (rows.maxRow - rows.minRow < 2 || _refusesChange(rows)) {
      return;
    }
    _mutateSheetGrid(
      (target) => SmlAnalysis.sort(target, rows, <SmlSortKey>[
        SmlSortKey(
          column:
              column ??
              (range == null && selection.range.minCol >= rows.minCol
                  ? selection.range.minCol
                  : rows.minCol),
          ascending: ascending,
        ),
      ]),
    );
  }

  /// Puts a filter on the selection, or on the block of cells around a single
  /// selected one. With [hide] it hides these values of a column.
  void filterSelection({int relativeCol = 0, Set<String>? hide}) {
    if (!config.allowsMutation) {
      return;
    }
    commitPendingEdits();
    if (sheet.autoFilter == null) {
      final range = _tableRange;
      _commitFilter(
        (target) => target.autoFilter = SmlAutoFilter(range: range),
      );
    }
    if (hide != null) hideFilterValues(relativeCol, hide);
  }

  /// Hides the rows with [values] in a column of the filter, and shows others.
  void hideFilterValues(int relativeCol, Set<String> values) {
    if (!config.allowsMutation || sheet.autoFilter == null) return;
    _commitFilter(
      (target) => target.autoFilter!.hideValues(target, relativeCol, values),
    );
  }

  /// clearFilter API.
  void clearFilter() {
    if (!config.allowsMutation || sheet.autoFilter == null) return;
    _commitFilter((target) {
      // Shows the rows that a filter from a file has hidden, too.
      target.autoFilter!.hideValues(target, 0, const {});
      target.autoFilter = null;
    });
  }

  /// Changes the filter as one step that can be undone.
  void _commitFilter(void Function(SmlWorksheet sheet) change) {
    final target = sheet;
    ({SmlAutoFilter? filter, Map<int, Set<String>> values, Set<int> rows})
    capture() => (
      filter: target.autoFilter,
      values: {
        for (final entry in {...?target.autoFilter?.hiddenValues}.entries)
          entry.key: {...entry.value},
      },
      rows: {...target.hiddenRows},
    );
    final before = capture();
    void restore() {
      target.autoFilter = before.filter;
      target.autoFilter?.hiddenValues
        ?..clear()
        ..addAll({
          for (final entry in before.values.entries)
            entry.key: {...entry.value},
        });
      target.hiddenRows
        ..clear()
        ..addAll(before.rows);
      recalculateWorkbook();
    }

    commands.commit(
      _CallbackCommand(
        executeFn: () {
          change(target);
          recalculateWorkbook();
        },
        undoFn: restore,
      ),
    );
    notifyListeners();
  }

  /// Changes [list] of the workbook as one step that can be undone.
  void _commitList<T>(List<T> list, void Function(List<T> list) change) {
    final before = [...list];
    List<T>? after;
    void write(List<T> items) => list
      ..clear()
      ..addAll(items);
    commands.commit(
      _CallbackCommand(
        executeFn: () {
          if (after case final after?) return write(after);
          change(list);
          after = [...list];
        },
        undoFn: () => write(before),
      ),
    );
    notifyListeners();
  }

  /// addValidation API.
  void addValidation(SmlDataValidation rule) {
    if (!config.allowsMutation) {
      return;
    }
    _commitList(sheet.validations, (rules) => rules.add(rule));
  }

  /// The rule for input into [cell], if there is one.
  SmlDataValidation? validationAt(SmlCellRef cell) {
    for (final rule in sheet.activeValidations) {
      if (rule.range.containsRef(cell)) return rule;
    }
    return null;
  }

  /// Makes [rule] the only one for the selected cells, or lets them take
  /// anything. The range of [rule] does not matter.
  void setValidation(SmlDataValidation? rule) {
    if (!config.allowsMutation) return;
    commitPendingEdits();
    if (_refusesOverwrite()) return;
    final target = sheet;
    final range = selection.range;
    final before = (
      [...target.validations],
      [...target.importedExtendedValidations],
      target.replacesExtendedValidations,
    );
    commands.commit(
      _CallbackCommand(
        executeFn: () => target.setValidation(range, rule),
        undoFn: () {
          target.validations
            ..clear()
            ..addAll(before.$1);
          target.importedExtendedValidations
            ..clear()
            ..addAll(before.$2);
          target.replacesExtendedValidations = before.$3;
        },
      ),
    );
    notifyListeners();
  }

  /// A limit of a rule for values of [kind], as someone types it here: a
  /// number, date or time of the region, or a formula. Null if it is none.
  String? readValidationLimit(SmlValidationKind kind, String text) {
    final typed = text.trim();
    if (typed.startsWith('=')) {
      final formula = typed.substring(1).trim();
      try {
        parseFormula(formula);
        return formula;
      } on Object {
        return null;
      }
    }
    final value = readTypedCell(
      typed,
      locale: workbook.formulaLocale ?? Intl.getCurrentLocale(),
      uses1904Dates: workbook.uses1904Dates,
    ).value;
    if (value is! num) return null;
    final whole = value == value.truncateToDouble();
    if (!whole &&
        (kind == SmlValidationKind.whole ||
            kind == SmlValidationKind.textLength)) {
      return null;
    }
    return whole ? value.toStringAsFixed(0) : '$value';
  }

  /// [limit] of a rule for values of [kind], as [readValidationLimit] reads it.
  String validationLimitText(SmlValidationKind kind, String limit) {
    if (limit.trim().isEmpty) return '';
    final number =
        double.tryParse(limit) ??
        (kind == SmlValidationKind.date
            ? SmlDataValidation.dateSerial(limit)
            : null);
    if (number == null) return limit.startsWith('=') ? limit : '=$limit';
    return writeTypedCell(
      number,
      locale: workbook.formulaLocale ?? Intl.getCurrentLocale(),
      format: switch (kind) {
        SmlValidationKind.date => 'yyyy-mm-dd',
        SmlValidationKind.time => 'h:mm:ss',
        _ => 'General',
      },
      uses1904Dates: workbook.uses1904Dates,
    );
  }

  /// addConditionalFormat API.
  void addConditionalFormat(SmlConditionalRule rule) {
    if (!config.allowsMutation) {
      return;
    }
    commands.beginBatch();
    _commitList(sheet.conditionalFormats, (rules) => rules.add(rule));
    _mutateSheetGrid(SmlAnalysis.applyConditional);
    commands.endBatch();
    notifyListeners();
  }

  /// defineName API.
  void defineName(String name, {SmlRange? range, String? sheetName}) {
    if (!config.allowsMutation) {
      return;
    }
    final String sheetTitle = sheetName ?? sheet.name;
    final SmlRange chosen = range ?? selection.range;
    _commitList(
      workbook.namedRanges,
      (names) => names
        ..removeWhere(
          (existing) => existing.name.toLowerCase() == name.toLowerCase(),
        )
        ..add(SmlNamedRange(name: name, sheetName: sheetTitle, range: chosen)),
    );
    recalculateWorkbook();
  }

  /// setPrintArea API.
  void setPrintArea(SmlRange? range) {
    if (!config.allowsMutation) {
      return;
    }
    final target = sheet;
    final before = target.printArea;
    final after = range ?? selection.range;
    commands.commit(
      _CallbackCommand(
        executeFn: () => target.printArea = after,
        undoFn: () => target.printArea = before,
      ),
    );
    notifyListeners();
  }

  /// Removes the rows of the selection that repeat an earlier one, below its
  /// header, and moves up the others. Returns how many there were.
  int removeDuplicatesInSelection() {
    if (!config.allowsMutation) {
      return 0;
    }
    commitPendingEdits();
    final SmlRange range = _tableRange;
    final int removed = SmlAnalysis.duplicateRows(sheet, range).length;
    if (removed > 0) {
      _mutateSheetGrid((target) => SmlAnalysis.removeDuplicates(target, range));
    }
    return removed;
  }

  /// setCellComment API.
  void setCellComment(
    String text, {
    SmlCellRef? ref,
    String author = 'CrispOffice',
  }) {
    if (!config.allowsMutation) {
      return;
    }
    final SmlCellRef at = ref ?? activeCell;
    _commitList(sheet.comments, (comments) {
      comments.removeWhere((comment) => comment.ref.a1 == at.a1);
      if (text.isNotEmpty) {
        comments.add(SmlComment(ref: at, text: text, author: author));
      }
    });
  }

  /// protectSheet API.
  void protectSheet({bool enabled = true, String password = ''}) {
    if (!config.allowsMutation) {
      return;
    }
    if (!enabled) {
      final protection = sheet.protection;
      if (protection != null && protection.isPassword(password) != true) {
        lastValidationError = 'Incorrect password.';
        notifyListeners();
        return;
      }
      removeSheetProtection();
      return;
    }
    setSheetProtection(SmlSheetProtection.withPassword(password));
  }

  /// Takes the protection off. The caller has made sure that it has no password,
  /// or asked for it: see [SmlSheetProtection.isPassword].
  void removeSheetProtection() {
    if (!config.allowsMutation || sheet.protection?.enabled != true) return;
    _commitProtection(SmlSheetProtection(enabled: false));
  }

  /// Protects the sheet with a [protection] that was made before, because
  /// hashing a password takes a while.
  void setSheetProtection(SmlSheetProtection protection) {
    if (!config.allowsMutation || !protection.enabled) return;
    commitPendingEdits();
    _commitProtection(protection);
  }

  void _commitProtection(SmlSheetProtection protection) {
    final target = sheet;
    final before = target.protection;
    commands.commit(
      _CallbackCommand(
        executeFn: () => target.protection = protection,
        // Undo is no way around a password.
        undoFn: () {
          if (!protection.needsPassword) target.protection = before;
        },
      ),
    );
    notifyListeners();
  }

  /// setCellLocked API.
  void setCellLocked(bool locked, {SmlRange? range}) {
    if (!config.allowsMutation) {
      return;
    }
    final SmlRange target = range ?? selection.range;
    if (sheet.protection?.enabled == true) return _refuseProtected();
    _mutateSheetGrid((sheet) {
      for (final SmlCellRef ref in target.cells) {
        sheet.cell(ref).locked = locked;
      }
    });
    notifyListeners();
  }

  /// Commands that write many cells do not work on protected sheets.
  bool _refusesOverwrite() {
    if (sheet.protection?.enabled != true) return false;
    _refuseProtected();
    return true;
  }

  /// fillSeries API.
  void fillSeries({SmlRange? range}) {
    if (!config.allowsMutation) {
      return;
    }
    commitPendingEdits();
    final target = range ?? selection.range;
    if (_refusesOverwrite()) return;
    final across = target.minRow == target.maxRow;
    _mutateSheetGrid((sheet) {
      for (final line in across ? [target.minRow] : _filledCols(target)) {
        final cells = [
          if (across)
            for (final col in _filledCols(target)) SmlCellRef(col, line)
          else
            for (final row in _filledRows(target)) SmlCellRef(line, row),
        ];
        bool full(SmlCellRef ref) => sheet.cellOrNull(ref)?.hasContent ?? false;
        final start = cells.indexWhere(full);
        if (start < 0) continue;
        var end = start;
        while (end < cells.length && full(cells[end])) {
          end++;
        }
        _continueCells(sheet, cells.sublist(start, end), [
          for (var i = end; i < cells.length; i++)
            if (!full(cells[i])) (cell: cells[i], index: i - start),
        ], SmlFillMode.series);
      }
    });
    notifyListeners();
  }

  /// applyValidationChoice API.
  void applyValidationChoice(String value) {
    if (!config.allowsMutation) {
      return;
    }
    _commitFormula(value);
  }

  /// toggleFilterValue API.
  void toggleFilterValue(int relativeCol, String value) {
    if (!config.allowsMutation || sheet.autoFilter == null) {
      return;
    }
    final hidden = sheet.autoFilter!.hiddenIn(sheet, relativeCol);
    if (!hidden.remove(value)) hidden.add(value);
    hideFilterValues(relativeCol, hidden);
  }

  /// addTable API.
  void addTable({String name = 'Table1', SmlRange? range}) {
    if (!config.allowsMutation) {
      return;
    }
    final table = SmlTable(name: name, range: range ?? selection.range);
    _commitList(sheet.tables, (tables) => tables.add(table));
  }

  /// addSparkline API.
  void addSparkline({SmlRange? source, SmlCellRef? anchor}) {
    if (!config.allowsMutation) {
      return;
    }
    final spark = SmlSparkline(
      source: source ?? selection.range,
      anchor: anchor ?? activeCell,
    );
    _commitList(sheet.sparklines, (sparklines) => sparklines.add(spark));
  }

  /// goalSeek API.
  bool goalSeek({
    required SmlCellRef target,
    required SmlCellRef changing,
    required double goal,
  }) {
    if (!config.allowsMutation) {
      return false;
    }
    if (_refusesOverwrite()) return false;
    var ok = false;
    _mutateSheetGrid(
      (sheet) => ok = SmlSolver.goalSeek(
        workbook: workbook,
        sheet: sheet,
        target: target,
        changing: changing,
        goal: goal,
      ),
    );
    notifyListeners();
    return ok;
  }

  /// importCsv API.
  SmlRange importCsv(String csv, {SmlCellRef? origin}) {
    final at = origin ?? activeCell;
    var range = SmlRange(at, at);
    if (!config.allowsMutation || _refusesOverwrite()) return range;
    _mutateSheetGrid(
      (sheet) => range = SmlPowerQuery.fromCsv(sheet, csv, origin: at),
    );
    notifyListeners();
    return range;
  }

  /// Writes [rows] of texts from the active cell on. With [typed] they are read
  /// as if someone typed them here, but no text becomes a formula, and numbers
  /// that would lose digits stay text, such as `00123`. False if the sheet does
  /// not allow it, or if they do not fit.
  bool importRows(List<List<String>> rows, {bool typed = true}) {
    if (!config.allowsMutation || rows.isEmpty) return false;
    commitPendingEdits();
    if (_refusesOverwrite()) return false;
    final at = activeCell;
    final width = rows.fold(0, (most, row) => math.max(most, row.length));
    if (width == 0) return false;
    if (at.row + rows.length > SmlWorksheet.excelRowCount ||
        at.col + width > SmlWorksheet.excelColumnCount) {
      lastValidationError = SmlStructureError(
        SmlStructureProblem.offSheet,
      ).message.toString();
      notifyListeners();
      return false;
    }
    final code = RegExp(r'^\s*(?:[=+@]|0\d+\s*$)|\d{16}');
    _mutateSheetGrid((sheet) {
      for (final (r, row) in rows.indexed) {
        for (final (c, text) in row.indexed) {
          final ref = SmlCellRef(at.col + c, at.row + r);
          if (text.isEmpty) {
            final old = sheet.cellOrNull(ref);
            if (old != null) {
              FormulaEvaluator.applyInput(workbook, sheet, old, '');
            }
          } else if (typed && !code.hasMatch(text)) {
            FormulaEvaluator.applyInput(workbook, sheet, sheet.cell(ref), text);
          } else {
            sheet.cell(ref)
              ..formula = null
              ..type = SmlCellType.string
              ..value = text;
          }
        }
      }
    });
    selection
      ..selectCell(at)
      ..extendTo(SmlCellRef(at.col + width - 1, at.row + rows.length - 1));
    notifyListeners();
    return true;
  }

  /// insertPivot API.
  void insertPivot({
    required SmlRange source,
    required int rowField,
    required int dataField,
    SmlCellRef? origin,
    String? dataName,
  }) {
    if (!config.allowsMutation) {
      return;
    }
    final SmlPivotTable pivot = SmlPivotTable(
      source: source,
      rowField: rowField,
      dataField: dataField,
      dataName: dataName,
    );
    if (_refusesOverwrite()) return;
    final at = origin ?? activeCell;
    commands.beginBatch();
    _commitList(sheet.pivots, (pivots) => pivots.add(pivot));
    _mutateSheetGrid((sheet) => pivot.materialize(sheet, at));
    commands.endBatch();
    notifyListeners();
  }
}
