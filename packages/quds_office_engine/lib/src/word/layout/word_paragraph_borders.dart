part of 'word_layout.dart';

/// The width that stands for [line] among the lines of tables. Word tells
/// the width of one line of two or three, which have as much between them.
double _borderInk(WmlParagraphBorder line) => switch (line.style) {
  'double' => line.width * 3,
  'triple' => line.width * 5,
  _ => line.width,
};

double _borderThickness(WmlParagraphBorder line) {
  final width = _borderInk(line);
  final parts = WordTableDoubleBorder.forStyle(line.style)?.components(width);
  return parts == null ? width : parts.inner + parts.gap + parts.outer;
}

/// The room that [line] takes beside the text.
double _borderRoom(WmlParagraphBorder? line) =>
    line == null ? 0 : line.space + _borderThickness(line);

/// What neighbours must have in common to stand in one box.
typedef _BorderGroup = ({
  WmlParagraphBorders borders,
  double left,
  double right,
});

_BorderGroup? _borderGroup(WmlParagraphProps properties) {
  final borders = properties.borders;
  if (borders == null) return null;
  return (
    borders: borders,
    left: _borderLeft(properties.indent),
    right: properties.indent.right,
  );
}

/// Where the box of a paragraph begins: at its leftmost line.
double _borderLeft(WmlIndent indent) =>
    indent.left - math.max(0, indent.hanging);

/// The room between two paragraphs of a [group], in place of the lines that
/// each of them has alone.
double _sharedBorderRoom(_BorderGroup group) {
  final (:top, left: _, :bottom, right: _, :between) = group.borders;
  return _borderRoom(bottom) +
      _borderRoom(top) -
      (between == null ? 0 : _borderRoom(between) + between.space);
}

/// The ground and the lines of the box of a paragraph, ready to be painted.
typedef WordParagraphBox = ({
  double x,
  double y,
  double width,
  double height,
  String? fill,
  List<
    ({double x1, double y1, double x2, double y2, double weight, String color})
  >
  lines,
});

/// The boxes of paragraphs among the frames of a page.
extension WordParagraphBoxes on List<LaidOutBox> {
  /// What is to be painted for the paragraph box at [index]. Neighbours with
  /// the same borders share them.
  WordParagraphBox paragraphBoxAt(int index) {
    final box = this[index];
    final borders = box._paragraphBorders;
    if (borders == null) {
      return (
        x: box.x,
        y: box.y,
        width: box.width,
        height: box.height,
        fill: box.fillColor,
        lines: const [],
      );
    }
    final before = _joinedParagraphBox(index, -1);
    final joinsNext = _joinedParagraphBox(index, 1) != null;
    final (:top, :left, :bottom, :right, :between) = borders;
    double middle(WmlParagraphBorder line) =>
        line.space + _borderThickness(line) / 2;
    final textTop = box.y + box._borderTop;
    final textBottom = box.y + box.height - box._borderBottom;
    final x1 = box.x - (left == null ? 0 : middle(left));
    final x2 = box.x + box.width + (right == null ? 0 : middle(right));
    final y1 = before != null
        ? before.y + before.height - before._borderBottom
        : textTop - (top == null ? 0 : middle(top));
    final y2 = textBottom + (bottom == null || joinsNext ? 0 : middle(bottom));
    WmlCellBorder ink(WmlParagraphBorder line) => WmlCellBorder(
      style: line.style,
      color: line.color,
      width: _borderInk(line),
    );
    Iterable<
      ({
        double x1,
        double y1,
        double x2,
        double y2,
        double weight,
        String color,
      })
    >
    drawn(
      double y,
      double height, {
      WmlParagraphBorder? top,
      WmlParagraphBorder? left,
      WmlParagraphBorder? bottom,
      WmlParagraphBorder? right,
    }) => LaidOutBox(
      x: x1,
      y: y,
      width: x2 - x1,
      height: height,
      strokeTop: top != null,
      strokeLeft: left != null,
      strokeBottom: bottom != null,
      strokeRight: right != null,
      cellBorders: {
        if (top != null) WmlCellEdge.top: ink(top),
        if (left != null) WmlCellEdge.left: ink(left),
        if (bottom != null) WmlCellEdge.bottom: ink(bottom),
        if (right != null) WmlCellEdge.right: ink(right),
      },
    ).tableBorderSegments();
    return (
      x: x1,
      y: y1,
      width: x2 - x1,
      height: y2 - y1,
      fill: box.fillColor,
      lines: [
        ...drawn(
          y1,
          y2 - y1,
          top: before == null ? top : null,
          left: left,
          bottom: joinsNext ? null : bottom,
          right: right,
        ),
        if (before != null && between != null)
          ...drawn(textTop - middle(between), 0, top: between),
      ],
    );
  }

  LaidOutBox? _joinedParagraphBox(int index, int step) {
    final box = this[index];
    final place = box._borderPlace ?? box.paragraphIndex;
    if (place == null) return null;
    for (var at = index + step; at >= 0 && at < length; at += step) {
      final other = this[at];
      if (other.kind != LaidOutBoxKind.paragraphShade) continue;
      return other._paragraphBorders == box._paragraphBorders &&
              (other._borderPlace ?? other.paragraphIndex) == place + step &&
              other.x == box.x &&
              other.width == box.width &&
              (step > 0 ? other.y > box.y : other.y < box.y)
          ? other
          : null;
    }
    return null;
  }
}
