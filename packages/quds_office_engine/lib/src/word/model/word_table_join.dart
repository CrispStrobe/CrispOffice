part of 'word_table.dart';

/// The native grid for two adjacent tables. Refinement keeps the original
/// row, cell, and paragraph objects so the editor can undo the join in place.
final class WordTableJoinPlan {
  WordTableJoinPlan._(
    Iterable<double> widths, [
    this._firstEdges,
    this._secondEdges,
    this.hasUnequalWidths = false,
  ]) : grid = List.unmodifiable(widths);

  final List<double> grid;
  final bool hasUnequalWidths;
  final List<int>? _firstEdges;
  final List<int>? _secondEdges;

  bool get requiresRefinement => _firstEdges != null;

  /// Apply before installing the joined table, using the original row spans.
  void refineRows(WmlTable first, WmlTable second) {
    if (_firstEdges case final edges?) {
      _refineTableRows(first.rows, edges, columns: grid.length);
      _refineTableRows(second.rows, _secondEdges!, columns: grid.length);
    }
  }
}

WordTableJoinPlan? _commonJoinGrid(WmlTable first, WmlTable second) {
  final firstEdges = _joinGridEdges(first.grid);
  final secondEdges = _joinGridEdges(second.grid);
  if (firstEdges == null || secondEdges == null) return null;
  final width = math.max(firstEdges.last, secondEdges.last);
  final unequal = firstEdges.last != secondEdges.last;
  final props = first.properties;
  if (unequal && props.preferredWidthPercent != null) return null;

  List<int> align(List<int> source) {
    final gap = width - source.last;
    if (gap == 0) return source;
    // The grid is in logical column order. Alignment and table indent
    // determine which physical edge the narrower rows keep.
    final left = switch (props.alignment) {
      WmlJustification.center => (gap / 2).round(),
      WmlJustification.right => gap,
      WmlJustification.left
          when props.rightToLeft && (props.leadingIndent?.isFinite ?? false) =>
        gap,
      _ => 0,
    };
    final offset = props.rightToLeft ? gap - left : left;
    return [for (final edge in source) edge + offset];
  }

  final a = align(firstEdges);
  final b = align(secondEdges);
  final edges = {...a, ...b}.toList()..sort();
  // The Writer layout uses at most 64 physical columns.
  if (edges.length > 65) return null;
  final index = {for (final (i, edge) in edges.indexed) edge: i};
  for (final table in [first, second]) {
    for (final row in table.rows) {
      for (final cell in row.cells) {
        for (final section in [
          ...cell.topBorderSections,
          ...cell.bottomBorderSections,
        ]) {
          if (section.start < 0 ||
              section.end <= section.start ||
              section.end > cell.gridSpan) {
            return null;
          }
        }
      }
    }
  }
  final grid = [
    for (var i = 1; i < edges.length; i++)
      twipsToPoints(edges[i] - edges[i - 1]),
  ];
  final spacingLimit = grid.reduce(math.min) / 5;
  if (unequal &&
      [first, second].any(
        (table) => table.rows.any(
          (row) =>
              twipsToPoints(WordTable.cellSpacingTwips(table, row: row)) >
              spacingLimit,
        ),
      )) {
    // The layout bounds spacing by its narrowest grid column. Decline a
    // join that could change the row's effective spacing.
    return null;
  }
  return WordTableJoinPlan._(
    grid,
    a.map((edge) => index[edge]!).toList(),
    b.map((edge) => index[edge]!).toList(),
    unequal,
  );
}

List<int>? _joinGridEdges(List<double> widths) {
  if (widths.length > 64) return null;
  const maxExact = 0x1FFFFFFFFFFFFF;
  final edges = [0];
  for (final width in widths) {
    final twips = width * 20;
    if (twips < 0.5 || twips > maxExact - edges.last) return null;
    edges.add(edges.last + pointsToTwips(width));
  }
  return edges;
}

bool _hasJoinSensitiveFormulas(WmlTable table) {
  bool formula(String? value) => value?.trimLeft().startsWith('=') ?? false;
  return WordTree.paragraphs([table]).any(
    (paragraph) =>
        formula(paragraph.properties.fieldInstruction) ||
        paragraph.inlines.any(
          (inline) => switch (inline) {
            WmlRun(:final fieldInstruction) => formula(fieldInstruction),
            WmlFieldBoundary(
              kind: WmlFieldBoundaryKind.instruction,
              :final text,
            ) =>
              formula(text),
            _ => false,
          },
        ),
  );
}

void _refineTableRows(
  Iterable<WmlTableRow> rows,
  List<int> edges, {
  int? columns,
}) {
  for (final row in rows) {
    var start = row.gridBefore;
    row.gridBefore = edges[start];
    for (final cell in row.cells) {
      final end = start + WordTable.spanOf(cell);
      final newStart = edges[start];
      final top = cell.topBorderSections;
      final bottom = cell.bottomBorderSections;
      cell.gridSpan = edges[end] - newStart;
      List<WordTableBorderSection> remap(
        List<WordTableBorderSection> sections,
      ) {
        if (sections.isEmpty) return sections;
        return [
          for (final section in sections)
            (
              start: edges[start + section.start] - newStart,
              end: edges[start + section.end] - newStart,
              border: section.border,
            ),
        ];
      }

      cell
        ..topBorderSections = remap(top)
        ..bottomBorderSections = remap(bottom);
      start = end;
    }
    row.gridAfter = (columns ?? edges.last) - edges[start];
  }
}
