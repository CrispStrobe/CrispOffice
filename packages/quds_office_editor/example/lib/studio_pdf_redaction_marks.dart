import 'dart:ui' show Rect;

import 'package:quds_office_engine/pdf_file.dart';

/// Candidate rectangles are in unrotated crop-top-left coordinates.
typedef StudioPdfRedactionBox = ({int page, Rect rect});

/// Clips suggested marks to the same crop space used by the review and
/// export. Repeated matches in a single run contribute one mark.
List<PdfRedactRect> studioPdfRedactionMarks(
  List<PdfPageInfo> pages,
  Iterable<StudioPdfRedactionBox> boxes, {
  double padding = 0,
}) {
  final seen = <StudioPdfRedactionBox>{};
  for (final box in boxes) {
    final (page: index, :rect) = box;
    if (index < 0 || index >= pages.length || !rect.isFinite || rect.isEmpty) {
      continue;
    }
    final crop = pages[index].cropBox;
    final clipped = rect
        .inflate(padding)
        .intersect(Rect.fromLTWH(0, 0, crop.width, crop.height));
    if (!clipped.isEmpty) seen.add((page: index, rect: clipped));
  }
  return [
    for (final box in seen)
      PdfRedactRect(
        pageIndex: box.page,
        rect: PdfRect(
          x: box.rect.left,
          y: box.rect.top,
          width: box.rect.width,
          height: box.rect.height,
        ),
      ),
  ];
}
