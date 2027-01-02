/// A line beside a paragraph: a border style of Word, RRGGBB, the width of a
/// line and the distance from the text in points.
typedef WmlParagraphBorder = ({
  String style,
  String color,
  double width,
  double space,
});

/// The lines around a paragraph. Neighbours with the same lines have them
/// together, with [between] between them.
typedef WmlParagraphBorders = ({
  WmlParagraphBorder? top,
  WmlParagraphBorder? left,
  WmlParagraphBorder? bottom,
  WmlParagraphBorder? right,
  WmlParagraphBorder? between,
});

/// The places of the lines of [WmlParagraphBorders].
enum WmlParagraphSide { top, left, bottom, right, between }

/// The ways to make [WmlParagraphBorders].
abstract final class WordParagraphBorders {
  /// A box of thin lines in [color], as Word draws it.
  static WmlParagraphBorders box(String color) {
    WmlParagraphBorder line(double space) =>
        (style: 'single', color: color, width: .5, space: space);
    return (
      top: line(1),
      left: line(4),
      bottom: line(1),
      right: line(4),
      between: null,
    );
  }

  /// The sides of a box.
  static const around = [
    WmlParagraphSide.top,
    WmlParagraphSide.left,
    WmlParagraphSide.bottom,
    WmlParagraphSide.right,
  ];

  static WmlParagraphBorder? lineOf(
    WmlParagraphBorders? borders,
    WmlParagraphSide side,
  ) => switch (side) {
    WmlParagraphSide.top => borders?.top,
    WmlParagraphSide.left => borders?.left,
    WmlParagraphSide.bottom => borders?.bottom,
    WmlParagraphSide.right => borders?.right,
    WmlParagraphSide.between => borders?.between,
  };

  /// [borders] with lines that look as [look] on [sides], or with none there.
  /// The lines have the distance that the old ones had, or that of Word.
  static WmlParagraphBorders? withSides(
    WmlParagraphBorders? borders,
    Iterable<WmlParagraphSide> sides,
    WmlParagraphBorder? look,
  ) {
    WmlParagraphBorder? line(WmlParagraphSide side) {
      final old = lineOf(borders, side);
      if (!sides.contains(side) || look == null) {
        return sides.contains(side) ? null : old;
      }
      final beside =
          side == WmlParagraphSide.left || side == WmlParagraphSide.right;
      return (
        style: look.style,
        color: look.color,
        width: look.width,
        space: old?.space ?? (beside ? 4 : 1),
      );
    }

    final result = (
      top: line(WmlParagraphSide.top),
      left: line(WmlParagraphSide.left),
      bottom: line(WmlParagraphSide.bottom),
      right: line(WmlParagraphSide.right),
      between: line(WmlParagraphSide.between),
    );
    return named(result).isEmpty ? null : result;
  }

  /// How thick [line] is with all of its strokes.
  static double thicknessOf(WmlParagraphBorder line) =>
      line.width *
      switch (line.style) {
        'double' => 3,
        'triple' => 5,
        _ => 1,
      };

  /// The lines of [borders] with their names in Word, in its order.
  static List<(String, WmlParagraphBorder)> named(
    WmlParagraphBorders borders,
  ) => [
    if (borders.top case final line?) ('top', line),
    if (borders.left case final line?) ('left', line),
    if (borders.bottom case final line?) ('bottom', line),
    if (borders.right case final line?) ('right', line),
    if (borders.between case final line?) ('between', line),
  ];

  /// The room that [borders] take at the left and at the right of the text.
  static ({double left, double right}) roomBeside(
    WmlParagraphBorders? borders,
  ) {
    double room(WmlParagraphBorder? line) =>
        line == null ? 0 : line.space + thicknessOf(line);
    return (left: room(borders?.left), right: room(borders?.right));
  }

  /// The color that stands for all of [borders].
  static String? colorOf(WmlParagraphBorders borders) {
    final colors = [for (final (_, line) in named(borders)) line.color];
    return colors.where((color) => color != '000000').lastOrNull ??
        colors.lastOrNull;
  }
}
