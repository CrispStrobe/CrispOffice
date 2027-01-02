import '../../visual/office_visual.dart' show PictureWrap;
import '../model/wml_document.dart';
import '../model/wml_shape.dart';
import '../model/word_tree.dart';
import '../properties/wml_properties.dart';
import 'word_layout.dart';

/// The filled text boxes of a page that stand in front of its text.
///
/// All boxes are painted before the lines, so a line has to leave out the
/// boxes that hide it.
final class WordCoveredText {
  /// Finds the boxes of [page].
  WordCoveredText(LaidOutPage page) {
    for (final box in page.frames) {
      final frame = box.frame;
      if (frame == null || box.kind != LaidOutBoxKind.frame) continue;
      final order = _order++;
      if (frame.wrap == WmlFrameWrap.none &&
          !frame.isBehindText &&
          box.fillColor?.isNotEmpty == true &&
          (frame.drawn?.fillOpacity ?? 1) == 1) {
        _boxes.add((order: order, box: box));
      }
      _frames.add((order: order, frame: frame));
    }
    // Most pages have no such box and need no owners.
    if (_boxes.isEmpty) return;
    for (final (:order, :frame) in _frames) {
      for (final paragraph in WordTree.paragraphs(frame.blocks)) {
        _owners[paragraph] = order;
      }
    }
  }

  final _boxes = <({int order, LaidOutBox box})>[];
  final _frames = <({int order, WmlFrame frame})>[];
  final _owners = Map<WmlParagraph, int>.identity();
  int _order = 0;

  /// The outline of what [box] hides, as polygons.
  static List<List<(double, double)>> outlineOf(LaidOutBox box) =>
      switch (box.frame?.drawn) {
        null => [
          [
            (box.x, box.y),
            (box.x + box.width, box.y),
            (box.x + box.width, box.y + box.height),
            (box.x, box.y + box.height),
          ],
        ],
        final shape => WmlShape.outline(
          shape,
          box.x,
          box.y,
          box.width,
          box.height,
        ),
      };

  /// Whether no text of the page can be hidden.
  bool get isEmpty => _boxes.isEmpty;

  /// The boxes that hide a part of [line].
  Iterable<LaidOutBox> of(LaidOutLine line) {
    if (_boxes.isEmpty) return const [];
    final owner = _owners[line.sourceParagraph] ?? -1;
    // Marks and long letters reach out of their line.
    final reach = line.height / 2;
    return [
      for (final (:order, :box) in _boxes)
        if (order > owner &&
            box.y < line.y + line.height + reach &&
            box.y + box.height > line.y - reach)
          box,
    ];
  }
}

/// Where a text box stands among the text.
extension WmlFrameLayer on WmlFrame {
  /// Whether the text goes over this box.
  bool get isBehindText => switch (place) {
    null => blocks.every(
      (block) => block is WmlParagraph && block.text.trim().isEmpty,
    ),
    final place =>
      wrap == WmlFrameWrap.none && place.wrap == PictureWrap.behind,
  };
}
