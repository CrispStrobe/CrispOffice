part of 'word_layout.dart';

/// One available horizontal interval at the requested line's page position.
typedef _WrapBand = ({double left, double width, double y});

bool _wrapsPicture(OfficeVisual? visual) =>
    visual != null &&
    visual.isPicture &&
    switch (visual.picture.wrap) {
      PictureWrap.square || PictureWrap.tight || PictureWrap.through => true,
      _ => false,
    };

bool _excludesWordText(LaidOutBox box) =>
    (box.frame != null && box.frame!.wrap != WmlFrameWrap.none) ||
    _wrapsPicture(box.visual);

/// Exclude already anchored frames and pictures from subsequent body flow.
///
/// Square wrap uses the widest remaining interval (direction breaks ties).
/// Top/bottom wrap excludes the whole intersected column. When no interval can
/// fit, advance to the nearest frame bottom and retry; page/column movement is
/// still handled by the normal paragraph flow and clears old page exclusions.
_WrapBand _frameWrapBand(
  List<LaidOutBox> frames, {
  required double left,
  required double width,
  required double y,
  required double height,
  required bool rightToLeft,
  double minimumWidth = 12,
}) {
  final right = left + width;
  var top = y;
  while (true) {
    var intervals = <({double left, double right})>[(left: left, right: right)];
    var nextBottom = double.infinity;
    for (final box in frames) {
      if (!_excludesWordText(box) || box.width <= 0 || box.height <= 0) {
        continue;
      }
      final picture = box.frame == null ? box.visual?.picture : null;
      final boxLeft = box.x - (picture?.wrapDistL ?? 0);
      final boxRight = box.x + box.width + (picture?.wrapDistR ?? 0);
      final boxTop = box.y - (picture?.wrapDistT ?? 0);
      final boxBottom = box.y + box.height + (picture?.wrapDistB ?? 0);
      if (boxBottom <= top + 0.001 ||
          boxTop >= top + height - 0.001 ||
          boxRight <= left ||
          boxLeft >= right) {
        continue;
      }
      nextBottom = math.min(nextBottom, boxBottom);
      if (box.frame?.wrap == WmlFrameWrap.topBottom) {
        intervals.clear();
        continue;
      }
      final remaining = <({double left, double right})>[];
      for (final interval in intervals) {
        if (boxLeft >= interval.right || boxRight <= interval.left) {
          remaining.add(interval);
          continue;
        }
        if (boxLeft > interval.left) {
          remaining.add((left: interval.left, right: boxLeft));
        }
        if (boxRight < interval.right) {
          remaining.add((left: boxRight, right: interval.right));
        }
      }
      intervals = remaining;
    }
    intervals.sort((a, b) {
      final byWidth = (b.right - b.left).compareTo(a.right - a.left);
      if (byWidth != 0) return byWidth;
      return rightToLeft ? b.left.compareTo(a.left) : a.left.compareTo(b.left);
    });
    if (intervals.isNotEmpty &&
        intervals.first.right - intervals.first.left >= minimumWidth - 0.001) {
      final chosen = intervals.first;
      return (left: chosen.left, width: chosen.right - chosen.left, y: top);
    }
    if (!nextBottom.isFinite) return (left: left, width: width, y: top);
    top = nextBottom;
  }
}
