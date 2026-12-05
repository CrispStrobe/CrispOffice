part of 'word_table.dart';

/// The native grid for two adjacent tables. Refinement keeps the original
/// row, cell, and paragraph objects so the editor can undo the join in place.
final class WordTableJoinPlan {
  WordTableJoinPlan._(
    Iterable<double> widths, [
    this._firstEdges,
    this._secondEdges,
  ]) : grid = List.unmodifiable(widths);

  final List<double> grid;
  final List<int>? _firstEdges;
  final List<int>? _secondEdges;

  bool get requiresRefinement => _firstEdges != null;

  /// Apply before installing the joined table, using the original row spans.
  void refineRows(WmlTable first, WmlTable second) {
    if (_firstEdges case final edges?) {
      _refineTableRows(first.rows, edges);
      _refineTableRows(second.rows, _secondEdges!);
    }
  }
}

WordTableJoinPlan? _commonJoinGrid(WmlTable first, WmlTable second) {
  final a = _joinGridEdges(first.grid);
  final b = _joinGridEdges(second.grid);
  if (a == null || b == null || a.last != b.last) return null;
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
  return WordTableJoinPlan._(
    [
      for (var i = 1; i < edges.length; i++)
        twipsToPoints(edges[i] - edges[i - 1]),
    ],
    a.map((edge) => index[edge]!).toList(),
    b.map((edge) => index[edge]!).toList(),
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

void _refineTableRows(Iterable<WmlTableRow> rows, List<int> edges) {
  for (final row in rows) {
    var start = 0;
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
  }
}
