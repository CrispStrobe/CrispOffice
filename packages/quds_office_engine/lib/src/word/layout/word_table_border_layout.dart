part of 'word_layout.dart';

const _cellBorderUnits = 100000;

typedef _CellBorderSpan = ({
  WmlCellEdge side,
  double start,
  double end,
  _VisibleInk ink,
});

typedef _BorderReplacement = ({int start, int end, _VisibleInk? ink});

class _CellEdge {
  _CellEdge(this.box, this.side, this.direct, this.start, this.end, this.order);

  final LaidOutBox box;
  final WmlCellEdge side;
  final bool? direct;
  final int start;
  final int end;
  final int order;
  List<_BorderReplacement>? replacements;

  bool get blocksOpposingStroke =>
      direct == false && box.cellBorders[side]?.style != 'none';

  void replace(int start, int end, _VisibleInk? ink) {
    (replacements ??= []).add((start: start, end: end, ink: ink));
  }
}

void _resolveSharedCellBorders(
  WmlTable table,
  List<Iterable<LaidOutBox>> pageFrames,
) {
  var hasDirectEdges = false;
  for (final row in table.rows) {
    // Omitted grid positions are not yet placed by the table renderer.
    if (row.gridBefore != 0 || row.gridAfter != 0) return;
    for (final cell in row.cells) {
      hasDirectEdges |=
          cell.borderTop != null ||
          cell.borderRight != null ||
          cell.borderBottom != null ||
          cell.borderLeft != null;
    }
  }
  if (!hasDirectEdges) return;

  // Quantize shared coordinates to absorb floating-point layout differences
  // between the two cells meeting at a boundary.
  int key(double coordinate) => (coordinate * _cellBorderUnits).round();
  for (final frames in pageFrames) {
    final lines = <(bool, int), (List<_CellEdge>, List<_CellEdge>)>{};
    var order = 0;
    for (final box in frames) {
      if (!identical(box.table, table) ||
          box.kind != LaidOutBoxKind.tableCell ||
          box.strokeColor == '00000000' ||
          box.tableCellInsetLeft > 0 ||
          box.tableCellInsetRight > 0 ||
          box.width <= 0 ||
          box.height <= 0) {
        continue;
      }
      final cell = table.rows[box.tableRow!].cells[box.tableCol!];
      final left = key(box.x);
      final right = key(box.x + box.width);
      final top = key(box.y);
      final bottom = key(box.y + box.height);
      if (right <= left || bottom <= top) continue;
      order++;
      void visit(
        bool horizontal,
        int at,
        int start,
        int end,
        WmlCellEdge side,
        bool? direct,
        bool leading,
      ) {
        final line = lines.putIfAbsent((horizontal, at), () => ([], []));
        (leading ? line.$1 : line.$2).add(
          _CellEdge(box, side, direct, start, end, order),
        );
      }

      visit(true, top, left, right, WmlCellEdge.top, cell.borderTop, true);
      visit(
        true,
        bottom,
        left,
        right,
        WmlCellEdge.bottom,
        cell.borderBottom,
        false,
      );
      visit(false, left, top, bottom, WmlCellEdge.left, cell.borderLeft, true);
      visit(
        false,
        right,
        top,
        bottom,
        WmlCellEdge.right,
        cell.borderRight,
        false,
      );
    }
    for (final (leading, trailing) in lines.values) {
      _resolveBorderLine(leading, trailing);
    }
  }
}

void _resolveBorderLine(List<_CellEdge> a, List<_CellEdge> b) {
  if (a.isEmpty || b.isEmpty) return;
  int byStart(_CellEdge first, _CellEdge second) =>
      first.start.compareTo(second.start);
  a.sort(byStart);
  b.sort(byStart);
  var i = 0;
  var j = 0;
  while (i < a.length && j < b.length) {
    final lhs = a[i];
    final rhs = b[j];
    final start = math.max(lhs.start, rhs.start);
    final end = math.min(lhs.end, rhs.end);
    if (start < end && (lhs.direct != null || rhs.direct != null)) {
      // The later cell paints both sides of the shared stroke above its fill.
      final earlier = lhs.order < rhs.order ? lhs : rhs;
      final later = identical(earlier, lhs) ? rhs : lhs;
      earlier.replace(start, end, null);
      later.replace(start, end, _winningEdgeInk(earlier, later));
    }
    if (lhs.end <= rhs.end) i++;
    if (rhs.end <= lhs.end) j++;
  }
  for (final edge in a) {
    _applyBorderReplacements(edge);
  }
  for (final edge in b) {
    _applyBorderReplacements(edge);
  }
}

_VisibleInk? _winningEdgeInk(_CellEdge first, _CellEdge second) {
  if (first.blocksOpposingStroke || second.blocksOpposingStroke) return null;
  final firstInk = _visibleEdge(first);
  final secondInk = _visibleEdge(second);
  if (firstInk == null) return secondInk;
  if (secondInk == null || _compareEdgeInk(firstInk, secondInk) >= 0) {
    return firstInk;
  }
  return secondInk;
}

void _applyBorderReplacements(_CellEdge edge) {
  final replacements = edge.replacements;
  if (replacements == null) return;
  final original = _visibleEdge(edge);
  final runs = <_BorderReplacement>[];
  void add(int start, int end, _VisibleInk? ink) {
    if (start >= end || ink == null) return;
    if (runs.isNotEmpty && runs.last.end == start && runs.last.ink == ink) {
      runs.last = (start: runs.last.start, end: end, ink: ink);
    } else {
      runs.add((start: start, end: end, ink: ink));
    }
  }

  var cursor = edge.start;
  for (final patch in replacements) {
    add(cursor, patch.start, original);
    add(patch.start, patch.end, patch.ink);
    cursor = patch.end;
  }
  add(cursor, edge.end, original);

  if (runs.length == 1 &&
      runs.single.start == edge.start &&
      runs.single.end == edge.end) {
    final ink = runs.single.ink!;
    _setEdgeStroke(edge, true);
    if (ink != original) {
      edge.box.cellBorders = {
        ...edge.box.cellBorders,
        edge.side: WmlCellBorder(
          style: ink.style,
          color: ink.color,
          width: ink.width,
        ),
      };
    }
    return;
  }
  _setEdgeStroke(edge, false);
  if (runs.isEmpty) return;
  final horizontal =
      edge.side == WmlCellEdge.top || edge.side == WmlCellEdge.bottom;
  final length = horizontal ? edge.box.width : edge.box.height;
  double offset(int position) => position == edge.end
      ? length
      : ((position - edge.start) / _cellBorderUnits).clamp(0, length);
  (edge.box._partialCellBorders ??= []).addAll([
    for (final run in runs)
      (
        side: edge.side,
        start: offset(run.start),
        end: offset(run.end),
        ink: run.ink!,
      ),
  ]);
}

typedef _VisibleInk = ({String style, String color, double width});

_VisibleInk? _visibleEdge(_CellEdge edge) {
  final box = edge.box;
  final visible = switch (edge.side) {
    WmlCellEdge.top => box.strokeTop,
    WmlCellEdge.right => box.strokeRight,
    WmlCellEdge.bottom => box.strokeBottom,
    WmlCellEdge.left => box.strokeLeft,
  };
  if (!visible || box.strokeColor == '00000000') return null;
  final ink = box.cellBorders[edge.side];
  final color = ink?.color ?? box.strokeColor;
  final width = ink?.width ?? box.strokeWidth;
  if (!width.isFinite || width <= 0 || color.isEmpty) return null;
  return (style: ink?.style ?? box.strokePattern, color: color, width: width);
}

void _setEdgeStroke(_CellEdge edge, bool visible) {
  switch (edge.side) {
    case WmlCellEdge.top:
      edge.box.strokeTop = visible;
    case WmlCellEdge.right:
      edge.box.strokeRight = visible;
    case WmlCellEdge.bottom:
      edge.box.strokeBottom = visible;
    case WmlCellEdge.left:
      edge.box.strokeLeft = visible;
  }
}

// MS-OI29500 2.1.169 gives style numbers separately from tie precedence.
const _borderNumbers = {
  'single': 1,
  'thick': 2,
  'double': 3,
  'dotted': 4,
  'dashed': 5,
  'dotDash': 8,
  'dotDotDash': 9,
  'triple': 10,
  'thinThickSmallGap': 11,
  'thickThinSmallGap': 12,
  'thinThickThinSmallGap': 13,
  'thinThickMediumGap': 14,
  'thickThinMediumGap': 15,
  'thinThickThinMediumGap': 16,
  'thinThickLargeGap': 17,
  'thickThinLargeGap': 18,
  'thinThickThinLargeGap': 19,
  'wave': 20,
  'doubleWave': 21,
  'dashSmallGap': 22,
  'dashDotStroked': 23,
  'threeDEmboss': 24,
  'threeDEngrave': 25,
  'outset': 26,
  'inset': 27,
};

int _compareEdgeInk(_VisibleInk first, _VisibleInk second) {
  int number(_VisibleInk ink) => _borderNumbers[ink.style] ?? 1;
  int weight(_VisibleInk ink) => ink.style == 'dotted' || ink.style == 'dashed'
      ? 1
      : (ink.width * 8).round() * number(ink);
  final byWeight = weight(first).compareTo(weight(second));
  if (byWeight != 0) return byWeight;
  final byStyle = number(first).compareTo(number(second));
  if (byStyle != 0) return byStyle;

  int brightness(String color) {
    final rgb = parseHexInt(color) ?? 0;
    final red = (rgb >> 16) & 255;
    final green = (rgb >> 8) & 255;
    final blue = rgb & 255;
    return ((red + blue + 2 * green) << 18) | ((blue + 2 * green) << 8) | green;
  }

  return brightness(second.color).compareTo(brightness(first.color));
}
