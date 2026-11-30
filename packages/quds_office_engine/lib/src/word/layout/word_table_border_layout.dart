part of 'word_layout.dart';

/// Adjacent edges share a physical line only when both extents coincide.
typedef _CellBoundary = (bool horizontal, int at, int start, int end);
typedef _CellEdge = ({LaidOutBox box, WmlCellEdge side, bool? direct});

void _resolveSharedCellBorders(
  WmlTable table,
  List<Iterable<LaidOutBox>> pageFrames,
) {
  var hasDirectEdges = false;
  for (final row in table.rows) {
    final spacing =
        row.cellSpacingTwips ??
        row.tableSpacingExceptionTwips ??
        table.properties.cellSpacingTwips ??
        table.properties.styleCellSpacingTwips ??
        0;
    if (spacing > 0 || row.gridBefore != 0 || row.gridAfter != 0) return;
    for (final cell in row.cells) {
      // A merged owner can encounter several different opposing strokes.
      if (cell.vMerge != WmlVMerge.none) return;
      hasDirectEdges |=
          cell.borderTop != null ||
          cell.borderRight != null ||
          cell.borderBottom != null ||
          cell.borderLeft != null;
    }
  }
  if (!hasDirectEdges) return;

  // Adjacent cells can reach the same grid position in a different order.
  int key(double coordinate) => (coordinate * 100000).round();
  for (final frames in pageFrames) {
    final edges = <_CellBoundary, _CellEdge>{};
    for (final box in frames) {
      if (!identical(box.table, table) ||
          box.kind != LaidOutBoxKind.tableCell ||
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
      void visit(_CellBoundary boundary, WmlCellEdge side, bool? direct) {
        final edge = (box: box, side: side, direct: direct);
        final previous = edges.remove(boundary);
        if (previous == null || previous.side == side) {
          edges[boundary] = edge;
        } else if (previous.direct != null || direct != null) {
          _paintSharedEdge(previous, edge);
        }
      }

      visit((true, top, left, right), WmlCellEdge.top, cell.borderTop);
      visit((true, bottom, left, right), WmlCellEdge.bottom, cell.borderBottom);
      visit((false, left, top, bottom), WmlCellEdge.left, cell.borderLeft);
      visit((false, right, top, bottom), WmlCellEdge.right, cell.borderRight);
    }
  }
}

void _paintSharedEdge(_CellEdge first, _CellEdge second) {
  bool isNil(_CellEdge edge) =>
      edge.direct == false && edge.box.cellBorders[edge.side]?.style != 'none';

  final firstInk = _visibleEdge(first);
  final secondInk = _visibleEdge(second);
  final winner = isNil(first) || isNil(second)
      ? null
      : firstInk == null
      ? secondInk
      : secondInk == null || _compareEdgeInk(firstInk, secondInk) >= 0
      ? firstInk
      : secondInk;

  if (firstInk != null) _setEdgeStroke(first, false);
  if (winner == null) {
    if (secondInk != null) _setEdgeStroke(second, false);
    return;
  }
  if (winner == secondInk) return;

  // Draw from the later cell so its fill cannot cover half the shared stroke.
  _setEdgeStroke(second, true);
  second.box.cellBorders = {
    ...second.box.cellBorders,
    second.side: WmlCellBorder(
      style: winner.style,
      color: winner.color,
      width: winner.width,
    ),
  };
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
