part of 'word_table.dart';

typedef _CellSplitGrid = ({
  List<double> widths,
  List<int> formerEdges,
  List<int> targetEdges,
});

bool _canConfigureCellSplit(WmlTable table, int row, int col) =>
    row >= 0 &&
    row < table.rows.length &&
    col >= 0 &&
    col < table.rows[row].cells.length &&
    table.rows[row].cells[col].vMerge == WmlVMerge.none &&
    table.rows[row].cells[col].contentControlWrappers.isEmpty &&
    WordTable.supportsGridAddressing(table);

_CellSplitGrid? _cellSplitGrid(
  WmlTable table,
  int row,
  int col,
  int rows,
  int columns,
) {
  if (rows < 1 ||
      rows > 50 ||
      columns < 1 ||
      columns > 64 ||
      (rows == 1 && columns == 1) ||
      !_canConfigureCellSplit(table, row, col)) {
    return null;
  }
  final sourceRow = table.rows[row];
  final sourceCell = sourceRow.cells[col];
  final height = sourceRow.height;
  if (rows > 1 &&
      height != null &&
      (!(height * 20).isFinite ||
          (height > 0 && pointsToTwips(height) < rows))) {
    return null;
  }
  final start = WordTable.gridStart(sourceRow, col);
  final end = start + WordTable.spanOf(sourceCell);
  final former = <double>[0];
  final count = WordTable.columnCount(table);
  for (var index = 0; index < count; index++) {
    final width = index < table.grid.length ? table.grid[index] : 96.0;
    final next = former.last + width;
    if (!width.isFinite ||
        width <= 0 ||
        !next.isFinite ||
        next <= former.last) {
      return null;
    }
    former.add(next);
  }
  final left = former[start];
  final targetWidth = former[end] - left;
  final target = <double>[left];
  final edges = former.toSet();
  for (var index = 1; index < columns; index++) {
    final cut = left + targetWidth * (index / columns);
    final neighbor = former
        .skip(start + 1)
        .take(end - start - 1)
        .where((edge) => (cut - edge).abs() < 0.0000001)
        .firstOrNull;
    final edge = neighbor ?? cut;
    if (edge <= target.last || edge >= former[end]) return null;
    edges.add(edge);
    target.add(edge);
  }
  target.add(former[end]);
  if (sourceCell.padding == null) {
    final padding = sourceRow
        .resolveCellInsets(
          table.properties.cellInsets,
          rightToLeft: table.properties.rightToLeft,
        )
        .horizontal;
    for (var index = 1; index < target.length; index++) {
      if (target[index] - target[index - 1] <= padding) return null;
    }
  }
  if (edges.length - 1 > 64 && edges.length > former.length) return null;
  final ordered = edges.toList()..sort();
  final indices = {for (final (index, edge) in ordered.indexed) edge: index};
  final widths = [
    for (var index = 1; index < ordered.length; index++)
      ordered[index] - ordered[index - 1],
  ];
  if (widths.any(
    (width) => !(width * 20).isFinite || pointsToTwips(width) == 0,
  )) {
    return null;
  }
  return (
    widths: widths,
    formerEdges: former.map((edge) => indices[edge]!).toList(),
    targetEdges: target.map((edge) => indices[edge]!).toList(),
  );
}

void _applyCellSplit(
  WmlTable table,
  int rowIndex,
  int column,
  int rowCount,
  _CellSplitGrid grid,
) {
  final sourceRow = table.rows[rowIndex];
  final originalCells = List<WmlTableCell>.of(sourceRow.cells);
  final sourceCell = originalCells[column];
  final blank = _blankSplitCell(sourceCell);
  for (final row in table.rows) {
    var start = 0;
    for (final cell in row.cells) {
      final end = start + WordTable.spanOf(cell);
      cell.gridSpan = grid.formerEdges[end] - grid.formerEdges[start];
      start = end;
    }
  }
  table.grid
    ..clear()
    ..addAll(grid.widths);

  WmlTableCell part(int index, {required bool keepContent}) {
    final cell = keepContent ? sourceCell : WordTable.emptyCellLike(blank);
    final start = grid.targetEdges[index];
    final end = grid.targetEdges[index + 1];
    cell.gridSpan = end - start;
    if (grid.targetEdges.length > 2) {
      cell
        ..width = grid.widths
            .getRange(start, end)
            .fold<double>(0, (a, b) => a + b)
        ..sourceWidthXml = null
        ..sourceWidthPoints = null;
    } else if (!keepContent) {
      cell
        ..sourceWidthXml = sourceCell.sourceWidthXml
        ..sourceWidthPoints = sourceCell.sourceWidthPoints;
    }
    return cell;
  }

  List<WmlTableCell> parts({required bool firstRow}) => [
    for (var i = 0; i < grid.targetEdges.length - 1; i++)
      part(i, keepContent: firstRow && i == 0),
  ];

  sourceRow.cells.replaceRange(column, column + 1, parts(firstRow: true));
  if (rowCount == 1) return;
  final height = sourceRow.height;
  final twips = height == null ? null : pointsToTwips(height);
  double? heightAt(int index) {
    if (twips == null) return null;
    return twipsToPoints(
      (((index + 1) / rowCount) * twips).round() -
          ((index / rowCount) * twips).round(),
    );
  }

  sourceRow.height = heightAt(0);
  for (final (index, cell) in originalCells.indexed) {
    if (index != column && cell.vMerge == WmlVMerge.none) {
      cell.vMerge = WmlVMerge.restart;
    }
  }
  table.rows.insertAll(rowIndex + 1, [
    for (var index = 1; index < rowCount; index++)
      WmlTableRow(
        height: heightAt(index),
        heightIsExact: sourceRow.heightIsExact,
        cellSpacingTwips: sourceRow.cellSpacingTwips,
        tableSpacingExceptionTwips: sourceRow.tableSpacingExceptionTwips,
        tableMarginException: sourceRow.tableMarginException,
        cantSplit: sourceRow.cantSplit,
        repeatHeader: sourceRow.repeatHeader,
        cells: [
          for (final (index, original) in originalCells.indexed)
            if (index == column)
              ...parts(firstRow: false)
            else
              WmlTableCell(
                gridSpan: original.gridSpan,
                width: original.width,
                sourceWidthXml: original.sourceWidthXml,
                sourceWidthPoints: original.sourceWidthPoints,
                padding: original.padding,
                sourceCellMargins: original.sourceCellMargins,
                vMerge: WmlVMerge.cont,
                blocks: [WmlParagraph()],
              ),
        ],
      ),
  ]);
}

WmlTableCell _blankSplitCell(WmlTableCell source) {
  final copy = WordTable.emptyCellLike(source);
  final paragraph = source.blocks.whereType<WmlParagraph>().firstOrNull;
  final run = paragraph?.inlines
      .whereType<WmlRun>()
      .firstOrNull
      ?.properties
      .copy();
  if (run != null) {
    run
      ..sourcePropertiesXml = null
      ..hasEmptyFormattingRevision = false;
  }
  final props = paragraph?.properties;
  // Carry visual defaults without copying fields, bookmarks, revisions,
  // list numbering or other document identities into empty cells.
  return copy
    ..blocks = [
      WmlParagraph(
        properties: props == null
            ? null
            : WmlParagraphProps(
                styleId: props.styleId,
                justification: props.justification,
                explicitJustification: props.explicitJustification,
                rightToLeft: props.rightToLeft,
                proofingLanguage: props.proofingLanguage,
              ),
        inlines: [WmlRun(properties: run)],
      ),
    ];
}
