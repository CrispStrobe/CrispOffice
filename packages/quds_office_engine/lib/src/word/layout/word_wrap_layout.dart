part of 'word_layout.dart';

/// One available horizontal interval at the requested line's page position.
typedef _WrapBand = ({double left, double width, double y});
typedef _WrapInterval = ({double left, double right});

/// Project a simple polygon onto the line's horizontal axis. Between
/// consecutive vertex heights its crossings stay ordered, so the two ends of
/// each intersected slab bound the space used anywhere in the line.
List<_WrapInterval> _pictureOutlineBands(
  List<PictureWrapPoint> points,
  double top,
  double bottom,
) {
  final levels = {
    top,
    bottom,
    for (final point in points)
      if (point.y > top && point.y < bottom) point.y.toDouble(),
  }.toList()..sort();
  final bands = <_WrapInterval>[];
  for (var level = 1; level < levels.length; level++) {
    final upper = levels[level - 1];
    final lower = levels[level];
    final middle = (upper + lower) / 2;
    final crossings = <({double upper, double lower})>[];
    var start = points.last;
    for (final end in points) {
      if ((start.y > middle) != (end.y > middle)) {
        final slope = (end.x - start.x) / (end.y - start.y);
        crossings.add((
          upper: start.x + (upper - start.y) * slope,
          lower: start.x + (lower - start.y) * slope,
        ));
      }
      start = end;
    }
    crossings.sort((a, b) => (a.upper + a.lower).compareTo(b.upper + b.lower));
    for (var i = 1; i < crossings.length; i += 2) {
      final a = crossings[i - 1];
      final b = crossings[i];
      bands.add((
        left: math.min(a.upper, a.lower),
        right: math.max(b.upper, b.lower),
      ));
    }
  }
  return bands;
}

List<_WrapInterval> _excludeWrapInterval(
  List<_WrapInterval> intervals,
  _WrapInterval excluded,
) {
  final remaining = <_WrapInterval>[];
  for (final interval in intervals) {
    if (excluded.left >= interval.right || excluded.right <= interval.left) {
      remaining.add(interval);
      continue;
    }
    if (excluded.left > interval.left) {
      remaining.add((left: interval.left, right: excluded.left));
    }
    if (excluded.right < interval.right) {
      remaining.add((left: excluded.right, right: interval.right));
    }
  }
  return remaining;
}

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
    var intervals = <_WrapInterval>[(left: left, right: right)];
    var nextBottom = double.infinity;
    for (final box in frames) {
      if (!_excludesWordText(box) || box.width <= 0 || box.height <= 0) {
        continue;
      }
      final picture = box.frame == null ? box.visual?.picture : null;
      final distanceLeft = picture?.wrapDistL ?? 0;
      final distanceRight = picture?.wrapDistR ?? 0;
      final distanceTop = picture?.wrapDistT ?? 0;
      final distanceBottom = picture?.wrapDistB ?? 0;
      final outline = switch (picture?.wrap) {
        PictureWrap.tight ||
        PictureWrap.through => picture?.wrapOutline?.points,
        _ => null,
      };
      // Keep complex source outlines intact on save. Bound per-line layout
      // work for imported contours and use the square bounds for those cases.
      final contour =
          outline != null && outline.length >= 3 && outline.length <= 256
          ? outline
          : null;
      final scaleX = box.width / PictureWrapOutline.extent;
      final scaleY = box.height / PictureWrapOutline.extent;
      var boxTop = box.y;
      var boxBottom = box.y + box.height;
      if (contour != null) {
        boxTop =
            box.y + contour.map((point) => point.y).reduce(math.min) * scaleY;
        boxBottom =
            box.y + contour.map((point) => point.y).reduce(math.max) * scaleY;
      }
      boxTop -= distanceTop;
      boxBottom += distanceBottom;
      if (boxBottom <= top + 0.001 || boxTop >= top + height - 0.001) {
        continue;
      }

      if (box.frame?.wrap == WmlFrameWrap.topBottom) {
        if (box.x + box.width > left && box.x < right) {
          intervals.clear();
          nextBottom = math.min(nextBottom, boxBottom);
        }
        continue;
      }
      var contourLeft = box.x - distanceLeft;
      var contourRight = box.x + box.width + distanceRight;
      List<_WrapInterval>? occupied;
      if (contour != null) {
        final projected = _pictureOutlineBands(
          contour,
          (top - box.y - distanceBottom) / scaleY,
          (top + height - box.y + distanceTop) / scaleY,
        );
        if (projected.isEmpty) continue;
        occupied = [
          for (final band in projected)
            (
              left: box.x + band.left * scaleX - distanceLeft,
              right: box.x + band.right * scaleX + distanceRight,
            ),
        ];
        contourLeft = occupied.map((band) => band.left).reduce(math.min);
        contourRight = occupied.map((band) => band.right).reduce(math.max);
      }
      if (contourRight <= left || contourLeft >= right) continue;
      nextBottom = math.min(nextBottom, boxBottom);
      final side = picture?.wrapSide ?? PictureWrapSide.bothSides;
      final useLeft =
          side == PictureWrapSide.left ||
          side == PictureWrapSide.largest &&
              contourLeft - left >= right - contourRight;
      final useRight =
          side == PictureWrapSide.right ||
          side == PictureWrapSide.largest && !useLeft;
      if (occupied != null &&
          picture?.wrap == PictureWrap.through &&
          !useLeft &&
          !useRight) {
        for (final band in occupied) {
          intervals = _excludeWrapInterval(intervals, band);
        }
      } else {
        intervals = _excludeWrapInterval(intervals, (
          left: useRight ? left : contourLeft,
          right: useLeft ? right : contourRight,
        ));
      }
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
