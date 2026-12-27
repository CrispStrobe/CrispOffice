part of 'office_pdf_export.dart';

/// Two slides stacked on one A4 page. Not a MediaBox swap and not booklet imposition.
Uint8List _twoSlidesPerPage({
  required PmlPresentation deck,
  required PdfDocument pdf,
  required _FontPack pack,
  required _PdfImageBank images,
  required double pageW,
  required double pageH,
  required double slideW,
  required double slideH,
  required int from,
  required int to,
  required List<PdfEmbeddedFace> faces,
  required PdfSaveOptions saveOptions,
}) {
  const double margin = 28;
  const double gap = 22;
  const double caption = 14;
  final double bandH = (pageH - margin * 2 - gap - caption * 2) / 2;
  final double bandW = pageW - margin * 2;
  for (int i = from - 1; i < to; i += 2) {
    final _PageSink sink = _PageSink(pageW, pageH, pack, images);
    sink.canvas.fillRect(0, 0, pageW, pageH, 'FFFFFF');
    final int count = i + 1 < to ? 2 : 1;
    for (int slot = 0; slot < count; slot++) {
      final int index = i + slot;
      final PmlSlide slide = deck.slides[index];
      final double scale = math.min(bandW / slideW, bandH / slideH);
      final double drawnW = slideW * scale;
      final double drawnH = slideH * scale;
      final double ox = margin + (bandW - drawnW) / 2;
      final double oy = margin + slot * (bandH + caption + gap);
      sink.canvas.save();
      sink.canvas.clipRect(ox, oy, drawnW, drawnH);
      sink.canvas.translateScale(ox, oy, scale);
      sink.canvas.fillRect(0, 0, slideW, slideH, _slideBackground(deck, slide));
      for (final PmlShape shape in _slideBackgroundShapes(deck, slide)) {
        _paintShape(sink, deck, slide, shape);
      }
      for (final PmlShape shape in slide.shapes) {
        _paintShape(sink, deck, slide, shape);
      }
      sink.canvas.restore();
      void linkShapes(Iterable<PmlShape> shapes) {
        for (final PmlShape shape in shapes) {
          if (shape.hyperlinkUrl.isEmpty) {
            continue;
          }
          sink.links.add(
            PdfLinkAnnot(
              x: ox + shape.transform.xPoints * scale,
              y: oy + shape.transform.yPoints * scale,
              width: shape.transform.widthPoints * scale,
              height: shape.transform.heightPoints * scale,
              uri: shape.hyperlinkUrl,
            ),
          );
        }
      }

      linkShapes(_slideBackgroundShapes(deck, slide));
      linkShapes(slide.shapes);
      sink.drawText(
        '${index + 1} / ${deck.slides.length}',
        ox,
        oy + drawnH + 3,
        8,
        '595959',
      );
      pdf.addOutline(
        PdfOutlineItem(
          title: _slideOutlineTitle(deck, slide, index),
          pageIndex: pdf.pages.length,
        ),
      );
    }
    if (count == 2) {
      final double ruleY = margin + bandH + caption + gap / 2;
      sink.canvas.strokeRect(margin, ruleY, bandW, 0.6, 'E2E8F0');
    }
    sink.finish(pdf);
  }
  if (pdf.pages.isEmpty) {
    pdf.addPage(
      PdfPage(
        width: pageW,
        height: pageH,
        content: PdfCanvas(pageW, pageH).toStream(),
      ),
    );
  }
  return pdf.save(faces: faces, options: saveOptions);
}

void _paintShape(
  _PageSink sink,
  PmlPresentation deck,
  PmlSlide slide,
  PmlShape shape,
) {
  final double x = shape.transform.xPoints;
  final double y = shape.transform.yPoints;
  final double w = shape.transform.widthPoints;
  final double h = shape.transform.heightPoints;
  sink.canvas.save();
  if (shape.transform.rotationDegrees.abs() > 0.05) {
    sink.canvas.rotateAround(
      x + w / 2,
      y + h / 2,
      shape.transform.rotationDegrees,
    );
  }
  if (shape.table != null) {
    _paintSlideTable(sink, shape.table!, x, y, w, h);
  } else if (shape.visual != null) {
    OfficePdfVisuals.paint(
      sink.canvas,
      x,
      y,
      w,
      h,
      shape.visual!,
      sink.images,
      drawText: sink.drawText,
      nextImageName: sink.nextImageName,
      resolvePicture: sink.resolvePicture,
    );
  } else {
    // A connector is a single stroke. Its legacy fill color is a fallback
    // only when no authored stroke exists, never a second wider underlay.
    if (shape.preset != PmlShapePreset.connector || shape.strokeColor.isEmpty) {
      _fillPreset(
        sink.canvas,
        shape.preset,
        x,
        y,
        w,
        h,
        shape.fillColor,
        shape.path,
        shape.transform.flipH,
        shape.transform.flipV,
        gradient: shape.gradient,
      );
    }
    if (shape.strokeColor.isNotEmpty) {
      _strokePreset(
        sink.canvas,
        shape.preset,
        x,
        y,
        w,
        h,
        shape.strokeColor,
        shape.strokeWidth <= 0 ? 1 : shape.strokeWidth,
        shape.path,
        shape.transform.flipH,
        shape.transform.flipV,
      );
    }
    final String text = deck.resolveText(shape, slide);
    if (text.isNotEmpty && shape.textScale > 0) {
      final List<PmlTextParagraph> paragraphs = shape.resolvedRichText;
      if (paragraphs.isNotEmpty && text == shape.text) {
        _paintRichText(sink, shape, paragraphs, x, y, w, h);
      } else {
        final String ink = shape.textColor.isNotEmpty
            ? shape.textColor
            : (shape.fillColor.isEmpty ? '1A1A1A' : _contrast(shape.fillColor));
        final double rawSize = shape.fontSizePt > 0
            ? shape.fontSizePt.clamp(8, 48)
            : (h * 0.22).clamp(10, 28);
        final double size =
            math.min(rawSize, math.max(8, h * 0.55)) * shape.textScale;
        final bool singleLine = !text.contains('\n');
        final double top = singleLine && h < size * 2.8
            ? y + math.max(2, (h - size) / 2)
            : y + math.max(4, size * 0.1);
        _wrapShapeText(
          sink,
          text,
          x + 10,
          top,
          w - 20,
          size,
          ink,
          lineAdvance: shape.textScale == 1 && shape.lineSpacingReduction == 0
              ? null
              : sink.lineHeight(size) * (1 - shape.lineSpacingReduction),
        );
      }
    }
  }
  sink.canvas.restore();
}

void _paintGradient(
  PdfCanvas canvas,
  PmlShapePreset preset,
  double x,
  double y,
  double w,
  double h,
  PmlGradientFill gradient,
  List<PmlPathPoint> path,
) {
  canvas.save();
  switch (preset) {
    case PmlShapePreset.rect:
      canvas.rect(x, y, w, h);
    case PmlShapePreset.roundRect:
      canvas.roundedRect(x, y, w, h, math.min(8, math.min(w, h) / 4));
    case PmlShapePreset.ellipse:
      canvas.ellipse(x, y, w, h);
    case PmlShapePreset.triangle:
      canvas.moveTo(x + w / 2, y);
      canvas.lineTo(x + w, y + h);
      canvas.lineTo(x, y + h);
      canvas.closePath();
    case PmlShapePreset.diamond:
    case PmlShapePreset.hexagon:
    case PmlShapePreset.pentagon:
    case PmlShapePreset.homePlate:
    case PmlShapePreset.chevron:
    case PmlShapePreset.parallelogram:
    case PmlShapePreset.trapezoid:
      _shapePath(canvas, preset, x, y, w, h);
    case PmlShapePreset.downArrow:
      _arrowPath(canvas, x, y, w, h, _ArrowDirection.down);
    case PmlShapePreset.upArrow:
      _arrowPath(canvas, x, y, w, h, _ArrowDirection.up);
    case PmlShapePreset.leftArrow:
      _arrowPath(canvas, x, y, w, h, _ArrowDirection.left);
    case PmlShapePreset.rightArrow:
      _arrowPath(canvas, x, y, w, h, _ArrowDirection.right);
    case PmlShapePreset.connector:
      canvas.rect(x, y, w, h);
    case PmlShapePreset.freeform:
      if (path.length >= 2) {
        canvas.moveTo(x + path.first.x / 12700, y + path.first.y / 12700);
        for (final point in path.skip(1)) {
          canvas.lineTo(x + point.x / 12700, y + point.y / 12700);
        }
        canvas.closePath();
      } else {
        canvas.rect(x, y, w, h);
      }
  }
  canvas.clip();
  final double angle = gradient.angleDegrees;
  final double cx = x + w / 2;
  final double cy = y + h / 2;
  const int steps = 72;
  if (gradient.radial) {
    canvas.fillRect(x, y, w, h, gradient.stops.last.color);
    final double radius = math.sqrt(w * w + h * h) / 2;
    for (var i = steps; i > 0; i--) {
      final double r = radius * i / steps;
      canvas.setFillColor(_gradientColor(gradient, i / steps));
      canvas.ellipse(cx - r, cy - r, r * 2, r * 2);
      canvas.fill();
    }
  } else {
    final double radians = angle * math.pi / 180;
    final double cosine = math.cos(radians).abs();
    final double sine = math.sin(radians).abs();
    // Project the bounds onto the gradient direction, matching the editor.
    // A horizontal gradient spans w, and a vertical one spans h.
    final double span = w * cosine + h * sine;
    final double cross = w * sine + h * cosine;
    canvas.rotateAround(cx, cy, angle);
    for (int i = 0; i < steps; i++) {
      final double t0 = i / steps;
      final double t1 = (i + 1) / steps;
      canvas.setFillColor(_gradientColor(gradient, (t0 + t1) / 2));
      canvas.rect(
        cx - span / 2 + span * t0,
        cy - cross / 2,
        span * (t1 - t0) + 0.35,
        cross,
      );
      canvas.fill();
    }
  }
  canvas.restore();
}

String _gradientColor(PmlGradientFill gradient, double t) {
  final List<PmlGradientStop> stops = gradient.stops;
  if (t <= stops.first.position) return stops.first.color;
  if (t >= stops.last.position) return stops.last.color;
  for (int i = 1; i < stops.length; i++) {
    if (t <= stops[i].position) {
      final PmlGradientStop a = stops[i - 1];
      final PmlGradientStop b = stops[i];
      final double span = (b.position - a.position).abs();
      final double f = span < 0.0001 ? 0 : (t - a.position) / span;
      final int ca = int.tryParse(a.color, radix: 16) ?? 0;
      final int cb = int.tryParse(b.color, radix: 16) ?? ca;
      int mix(int shift) {
        final int va = (ca >> shift) & 0xFF;
        final int vb = (cb >> shift) & 0xFF;
        return (va + (vb - va) * f).round().clamp(0, 255);
      }

      return ((mix(16) << 16) | (mix(8) << 8) | mix(0))
          .toRadixString(16)
          .padLeft(6, '0')
          .toUpperCase();
    }
  }
  return stops.last.color;
}

void _shapePath(
  PdfCanvas canvas,
  PmlShapePreset preset,
  double x,
  double y,
  double w,
  double h,
) {
  switch (preset) {
    case PmlShapePreset.diamond:
      canvas.moveTo(x + w / 2, y);
      canvas.lineTo(x + w, y + h / 2);
      canvas.lineTo(x + w / 2, y + h);
      canvas.lineTo(x, y + h / 2);
    case PmlShapePreset.hexagon:
      canvas.moveTo(x + w * 0.25, y);
      canvas.lineTo(x + w * 0.75, y);
      canvas.lineTo(x + w, y + h / 2);
      canvas.lineTo(x + w * 0.75, y + h);
      canvas.lineTo(x + w * 0.25, y + h);
      canvas.lineTo(x, y + h / 2);
    case PmlShapePreset.pentagon:
      // A regular pentagon normalized to its bounding rectangle.
      final double inset = (3 - math.sqrt(5)) / 4;
      canvas.moveTo(x, y + h * inset * 2);
      canvas.lineTo(x + w / 2, y);
      canvas.lineTo(x + w, y + h * inset * 2);
      canvas.lineTo(x + w * (1 - inset), y + h);
      canvas.lineTo(x + w * inset, y + h);
    case PmlShapePreset.homePlate:
      final double head = math.min(w, h) / 2;
      canvas.moveTo(x, y);
      canvas.lineTo(x + w - head, y);
      canvas.lineTo(x + w, y + h / 2);
      canvas.lineTo(x + w - head, y + h);
      canvas.lineTo(x, y + h);
    case PmlShapePreset.chevron:
      canvas.moveTo(x, y);
      canvas.lineTo(x + w * 0.75, y);
      canvas.lineTo(x + w, y + h / 2);
      canvas.lineTo(x + w * 0.75, y + h);
      canvas.lineTo(x, y + h);
      canvas.lineTo(x + w * 0.25, y + h / 2);
    case PmlShapePreset.parallelogram:
      canvas.moveTo(x + w * 0.25, y);
      canvas.lineTo(x + w, y);
      canvas.lineTo(x + w * 0.75, y + h);
      canvas.lineTo(x, y + h);
    case PmlShapePreset.trapezoid:
      canvas.moveTo(x + w * 0.2, y);
      canvas.lineTo(x + w * 0.8, y);
      canvas.lineTo(x + w, y + h);
      canvas.lineTo(x, y + h);
    case PmlShapePreset.rect:
    case PmlShapePreset.roundRect:
    case PmlShapePreset.ellipse:
    case PmlShapePreset.triangle:
    case PmlShapePreset.connector:
    case PmlShapePreset.freeform:
    case PmlShapePreset.downArrow:
    case PmlShapePreset.upArrow:
    case PmlShapePreset.leftArrow:
    case PmlShapePreset.rightArrow:
      canvas.rect(x, y, w, h);
  }
  canvas.closePath();
}

void _arrowPath(
  PdfCanvas canvas,
  double x,
  double y,
  double w,
  double h,
  _ArrowDirection direction,
) {
  final bool vertical =
      direction == _ArrowDirection.down || direction == _ArrowDirection.up;
  final double shaft = (vertical ? w : h) * 0.48;
  final double head = (vertical ? h : w) * 0.48;
  void point(double px, double py) => canvas.lineTo(px, py);
  void move(double px, double py) => canvas.moveTo(px, py);
  switch (direction) {
    case _ArrowDirection.down:
      final double left = x + (w - shaft) / 2;
      final double bottom = y + h - head;
      move(left, y);
      point(left + shaft, y);
      point(left + shaft, bottom);
      point(x + w, bottom);
      point(x + w / 2, y + h);
      point(x, bottom);
      point(left, bottom);
    case _ArrowDirection.up:
      final double left = x + (w - shaft) / 2;
      final double top = y + head;
      move(left, y + h);
      point(left + shaft, y + h);
      point(left + shaft, top);
      point(x + w, top);
      point(x + w / 2, y);
      point(x, top);
      point(left, top);
    case _ArrowDirection.left:
      final double top = y + (h - shaft) / 2;
      final double right = x + w - head;
      move(x + w, top);
      point(x + w, top + shaft);
      point(right, top + shaft);
      point(right, y + h);
      point(x, y + h / 2);
      point(right, y);
      point(right, top);
    case _ArrowDirection.right:
      final double top = y + (h - shaft) / 2;
      final double left = x + head;
      move(x, top);
      point(x, top + shaft);
      point(left, top + shaft);
      point(left, y + h);
      point(x + w, y + h / 2);
      point(left, y);
      point(left, top);
  }
  canvas.closePath();
}

void _strokePreset(
  PdfCanvas canvas,
  PmlShapePreset preset,
  double x,
  double y,
  double w,
  double h,
  String stroke,
  double width,
  List<PmlPathPoint> path,
  bool flipH,
  bool flipV,
) {
  canvas.setStrokeColor(stroke);
  canvas.setLineWidth(width.clamp(0.25, 8.0));
  switch (preset) {
    case PmlShapePreset.roundRect:
      canvas.roundedRect(x, y, w, h, 8);
      canvas.stroke();
    case PmlShapePreset.ellipse:
      canvas.ellipse(x, y, w, h);
      canvas.stroke();
    case PmlShapePreset.triangle:
      canvas.moveTo(x + w / 2, y);
      canvas.lineTo(x + w, y + h);
      canvas.lineTo(x, y + h);
      canvas.closePath();
      canvas.stroke();
    case PmlShapePreset.connector:
      canvas.moveTo(flipH ? x + w : x, flipV ? y + h : y);
      canvas.lineTo(flipH ? x : x + w, flipV ? y : y + h);
      canvas.stroke();
    case PmlShapePreset.downArrow:
      _arrowPath(canvas, x, y, w, h, _ArrowDirection.down);
      canvas.stroke();
    case PmlShapePreset.upArrow:
      _arrowPath(canvas, x, y, w, h, _ArrowDirection.up);
      canvas.stroke();
    case PmlShapePreset.leftArrow:
      _arrowPath(canvas, x, y, w, h, _ArrowDirection.left);
      canvas.stroke();
    case PmlShapePreset.rightArrow:
      _arrowPath(canvas, x, y, w, h, _ArrowDirection.right);
      canvas.stroke();
    case PmlShapePreset.diamond:
    case PmlShapePreset.hexagon:
    case PmlShapePreset.pentagon:
    case PmlShapePreset.homePlate:
    case PmlShapePreset.chevron:
    case PmlShapePreset.parallelogram:
    case PmlShapePreset.trapezoid:
      _shapePath(canvas, preset, x, y, w, h);
      canvas.stroke();
    case PmlShapePreset.freeform:
      if (path.length >= 2) {
        canvas.moveTo(x + path.first.x / 12700, y + path.first.y / 12700);
        for (int i = 1; i < path.length; i++) {
          canvas.lineTo(x + path[i].x / 12700, y + path[i].y / 12700);
        }
        canvas.closePath();
        canvas.stroke();
      } else {
        canvas.rect(x, y, w, h);
        canvas.stroke();
      }
    case PmlShapePreset.rect:
      canvas.rect(x, y, w, h);
      canvas.stroke();
  }
}

void _paintSlideTable(
  _PageSink sink,
  PmlTable table,
  double x,
  double y,
  double w,
  double h,
) {
  sink.canvas.setStrokeColor('1F1F1F');
  sink.canvas.setLineWidth(0.8);
  sink.canvas.rect(x, y, w, h);
  sink.canvas.stroke();
  for (int row = 0; row < table.rowCount; row++) {
    for (int col = 0; col < table.colCount; col++) {
      final PmlTableCell cell = table.cellAt(row, col);
      final ({double x, double y, double width, double height}) box = table
          .cellBounds(x: x, y: y, width: w, height: h, row: row, col: col);
      if (cell.fillColor.isNotEmpty) {
        sink.canvas.setFillColor(cell.fillColor);
        sink.canvas.rect(box.x, box.y, box.width, box.height);
        sink.canvas.fill();
      }
      sink.canvas.setStrokeColor('6B6B6B');
      sink.canvas.setLineWidth(0.5);
      sink.canvas.rect(box.x, box.y, box.width, box.height);
      sink.canvas.stroke();
      if (cell.text.isNotEmpty) {
        final String ink = cell.textColor.isNotEmpty
            ? cell.textColor
            : '1A1A1A';
        final double size = (box.height * 0.28).clamp(8, 14);
        _wrapShapeText(
          sink,
          cell.text,
          box.x + 4,
          box.y + 3,
          box.width - 8,
          size,
          ink,
        );
      }
    }
  }
}

void _fillPreset(
  PdfCanvas canvas,
  PmlShapePreset preset,
  double x,
  double y,
  double w,
  double h,
  String fill,
  List<PmlPathPoint> path,
  bool flipH,
  bool flipV, {
  PmlGradientFill? gradient,
}) {
  if (gradient != null &&
      gradient.stops.length >= 2 &&
      preset != PmlShapePreset.connector) {
    _paintGradient(canvas, preset, x, y, w, h, gradient, path);
    return;
  }
  if (fill.isEmpty) {
    return;
  }
  canvas.setFillColor(fill);
  switch (preset) {
    case PmlShapePreset.roundRect:
      canvas.roundedRect(x, y, w, h, 8);
      canvas.fill();
    case PmlShapePreset.ellipse:
      canvas.ellipse(x, y, w, h);
      canvas.fill();
    case PmlShapePreset.triangle:
      canvas.moveTo(x + w / 2, y);
      canvas.lineTo(x + w, y + h);
      canvas.lineTo(x, y + h);
      canvas.closePath();
      canvas.fill();
    case PmlShapePreset.connector:
      canvas.setStrokeColor(fill);
      canvas.setLineWidth(1.6);
      canvas.moveTo(flipH ? x + w : x, flipV ? y + h : y);
      canvas.lineTo(flipH ? x : x + w, flipV ? y : y + h);
      canvas.stroke();
    case PmlShapePreset.downArrow:
      _arrowPath(canvas, x, y, w, h, _ArrowDirection.down);
      canvas.fill();
    case PmlShapePreset.upArrow:
      _arrowPath(canvas, x, y, w, h, _ArrowDirection.up);
      canvas.fill();
    case PmlShapePreset.leftArrow:
      _arrowPath(canvas, x, y, w, h, _ArrowDirection.left);
      canvas.fill();
    case PmlShapePreset.rightArrow:
      _arrowPath(canvas, x, y, w, h, _ArrowDirection.right);
      canvas.fill();
    case PmlShapePreset.diamond:
    case PmlShapePreset.hexagon:
    case PmlShapePreset.pentagon:
    case PmlShapePreset.homePlate:
    case PmlShapePreset.chevron:
    case PmlShapePreset.parallelogram:
    case PmlShapePreset.trapezoid:
      _shapePath(canvas, preset, x, y, w, h);
      canvas.fill();
    case PmlShapePreset.freeform:
      if (path.length >= 2) {
        canvas.moveTo(x + path.first.x / 12700, y + path.first.y / 12700);
        for (int i = 1; i < path.length; i++) {
          canvas.lineTo(x + path[i].x / 12700, y + path[i].y / 12700);
        }
        canvas.closePath();
        canvas.fill();
      } else {
        canvas.rect(x, y, w, h);
        canvas.fill();
      }
    case PmlShapePreset.rect:
      canvas.rect(x, y, w, h);
      canvas.fill();
  }
}

List<PmlShape> _slideBackgroundShapes(PmlPresentation deck, PmlSlide slide) {
  // Resolved decorations already exclude hidden master shapes. Layout
  // decorations remain visible even when the slide hides its master.
  if (slide.backgroundShapesResolved || slide.backgroundShapes.isNotEmpty) {
    if (slide.inheritsMasterBackground && deck.master.hasAuthoredBackground) {
      // Direct master edits take effect before a native save, without
      // deleting imported snapshots or overriding local slide/layout fills.
      return [
        for (final shape in slide.backgroundShapes)
          if (!shape.isBackgroundFill) shape,
      ];
    }
    return slide.backgroundShapes;
  }
  return slide.showMasterShapes ? deck.master.shapes : const <PmlShape>[];
}

String _slideBackground(PmlPresentation deck, PmlSlide slide) {
  return slide.resolveBackground(deck.master.background);
}

double _slideLineAdvance(
  _PageSink sink,
  PmlTextParagraph paragraph,
  PmlShape shape,
  double size, {
  bool bold = false,
  bool italic = false,
  String? family,
}) {
  final double? fixed = paragraph.lineSpacingPt;
  if (fixed != null && fixed.isFinite) return math.max(0, fixed);
  final double base = shape.textScale == 1 && shape.lineSpacingReduction == 0
      ? size * 1.25
      : sink.lineHeight(size, bold: bold, italic: italic, family: family);
  return base * math.max(0, paragraph.lineSpacing - shape.lineSpacingReduction);
}

void _paintRichText(
  _PageSink sink,
  PmlShape shape,
  List<PmlTextParagraph> paragraphs,
  double x,
  double y,
  double w,
  double h,
) {
  final insets = shape.textInsets;
  // Retain native overflow for zero-height/autofit boxes and a bounded
  // minimum wrapping width when the margins consume the shape rectangle.
  final double width = math.max(8, insets.contentWidth(w));
  final String fallbackColor = shape.textColor.isEmpty
      ? '000000'
      : shape.textColor;
  final double fallbackSize = shape.fontSizePt > 0 ? shape.fontSizePt : 12;
  double fitScale = 1;
  final List<PmlTextParagraph> visible = <PmlTextParagraph>[
    for (final PmlTextParagraph paragraph in paragraphs)
      if (_paragraphText(paragraph).trim().isNotEmpty) paragraph,
  ];
  if (visible.length == 1 && h < fallbackSize * shape.textScale * 3) {
    final PmlTextParagraph paragraph = visible.single;
    final PmlTextRun? run = _firstRichRun(paragraph);
    final double size =
        ((run?.fontSizePt ?? 0) > 0
            ? run!.fontSizePt
            : (paragraph.defaultFontSizePt > 0
                  ? paragraph.defaultFontSizePt
                  : fallbackSize)) *
        shape.textScale;
    final String text = _paragraphText(paragraph);
    if (!text.contains('\t') && !text.contains('\n')) {
      final double natural = sink.measureStyled(
        text,
        size,
        bold:
            (run?.bold ?? false) &&
            !(run?.fontFamily.toLowerCase().contains('microsoft sans serif') ??
                false),
        italic: run?.italic ?? false,
        family: (run?.fontFamily ?? '').isEmpty ? null : run!.fontFamily,
        baseLevel: paragraph.rightToLeft ? 1 : 0,
      );
      final double available = math.max(8, width - paragraph.marginLeftPt);
      if (natural > available) {
        fitScale = (available / natural).clamp(0.75, 1.0);
      }
    }
  }
  final double sizeScale = fitScale * shape.textScale;
  double paragraphHeight(
    PmlTextParagraph paragraph,
    double top, {
    bool paint = false,
  }) => _paintRichParagraph(
    sink,
    shape,
    paragraph,
    x + insets.left,
    top,
    width,
    fallbackSize,
    fallbackColor,
    sizeScale,
    paint: paint,
  );
  final double total = paragraphs.fold<double>(
    0,
    (height, paragraph) => height + paragraphHeight(paragraph, 0),
  );
  double cy = y + insets.textTop(h, total, shape.textAnchor);
  for (final PmlTextParagraph paragraph in paragraphs) {
    cy += paragraphHeight(paragraph, cy, paint: true);
  }
}

// The dry run and painting share this layout path so anchoring uses exactly
// the advances that are emitted, including blank, mixed and numeric lines.
double _paintRichParagraph(
  _PageSink sink,
  PmlShape shape,
  PmlTextParagraph paragraph,
  double x,
  double y,
  double width,
  double fallbackSize,
  String fallbackColor,
  double sizeScale, {
  required bool paint,
}) {
  final PmlTextRun? run = _firstRichRun(paragraph);
  final String text = _paragraphText(paragraph);
  final double unscaledSize = (run?.fontSizePt ?? 0) > 0
      ? run!.fontSizePt
      : (paragraph.defaultFontSizePt > 0
            ? paragraph.defaultFontSizePt
            : fallbackSize);
  final double size = unscaledSize * sizeScale;
  final bool bold =
      (run?.bold ?? false) &&
      !(run?.fontFamily.toLowerCase().contains('microsoft sans serif') ??
          false);
  final bool italic = run?.italic ?? false;
  final String? family = (run?.fontFamily ?? '').isEmpty
      ? null
      : run!.fontFamily;
  final String color = (run?.color ?? '').isNotEmpty
      ? run!.color
      : fallbackColor;
  final double lineAdvance = _slideLineAdvance(
    sink,
    paragraph,
    shape,
    size,
    bold: bold,
    italic: italic,
    family: family,
  );
  final double cy = y + paragraph.spaceBeforePt;
  final double px = x + paragraph.marginLeftPt;
  final double maxWidth = math.max(8, width - paragraph.marginLeftPt);
  final _TextAlign align = switch (paragraph.align) {
    PmlTextAlign.center => _TextAlign.center,
    PmlTextAlign.right => _TextAlign.right,
    PmlTextAlign.left || PmlTextAlign.justify => _TextAlign.left,
  };
  double height;
  if (text.trim().isEmpty) {
    height = lineAdvance;
  } else if (text.contains('\t')) {
    final List<String> parts = text.split('\t');
    var cx = px;
    var lines = 1;
    final double tab = paragraph.defaultTabPt <= 0
        ? 72
        : paragraph.defaultTabPt;
    for (final String part in parts) {
      if (part.isNotEmpty) {
        final double remaining = math.max(8, px + maxWidth - cx);
        lines = math.max(
          lines,
          sink.lineCount(
            part,
            size,
            maxWidth: remaining,
            bold: bold,
            italic: italic,
            family: family,
            baseLevel: paragraph.rightToLeft ? 1 : 0,
            forceLayout: true,
          ),
        );
        if (paint) {
          sink.drawText(
            part,
            cx,
            cy + size,
            size,
            color,
            maxWidth: remaining,
            align: _TextAlign.left,
            bold: bold,
            italic: italic,
            family: family,
            baseLevel: paragraph.rightToLeft ? 1 : 0,
            lineAdvance: lineAdvance,
          );
        }
        cx += sink.measureStyled(
          part,
          size,
          bold: bold,
          italic: italic,
          family: family,
          baseLevel: paragraph.rightToLeft ? 1 : 0,
        );
      }
      final double offset = math.max(0, cx - px);
      cx = math.min(px + maxWidth, px + ((offset / tab).floor() + 1) * tab);
    }
    height = lines * lineAdvance;
  } else if (_hasMixedRichStyles(paragraph)) {
    height = _paintStyledParagraph(
      sink,
      paragraph,
      px,
      cy,
      maxWidth,
      align,
      size,
      fallbackColor,
      sizeScale,
      shape,
      paint: paint,
    );
  } else {
    final int lines = sink.lineCount(
      text,
      size,
      maxWidth: maxWidth,
      bold: bold,
      italic: italic,
      family: family,
      baseLevel: paragraph.rightToLeft ? 1 : 0,
      forceLayout: true,
    );
    if (paint) {
      sink.drawText(
        text,
        px,
        cy + size,
        size,
        color,
        maxWidth: maxWidth,
        align: align,
        bold: bold,
        italic: italic,
        family: family,
        baseLevel: paragraph.rightToLeft ? 1 : 0,
        lineAdvance: lineAdvance,
      );
    }
    height = lines * lineAdvance;
  }
  return paragraph.spaceBeforePt + height + paragraph.spaceAfterPt;
}

bool _hasMixedRichStyles(PmlTextParagraph paragraph) {
  String? first;
  for (final PmlTextRun run in paragraph.runs) {
    if (run.text.trim().isEmpty) continue;
    final String key =
        '${run.fontSizePt}|${run.bold}|${run.italic}|${run.color}|${run.fontFamily}';
    if (first == null) {
      first = key;
    } else if (first != key) {
      return true;
    }
  }
  return false;
}

double _paintStyledParagraph(
  _PageSink sink,
  PmlTextParagraph paragraph,
  double x,
  double y,
  double maxWidth,
  _TextAlign align,
  double fallbackSize,
  String fallbackColor,
  double sizeScale,
  PmlShape shape, {
  bool paint = true,
}) {
  final List<_RichWord> words = <_RichWord>[];
  var segments = <_RichSegment>[];
  var spaceBefore = false;
  var pendingSpace = false;
  var pendingBreak = false;
  for (final PmlTextRun run in paragraph.runs) {
    // The paragraph fallback is already scaled by the caller.
    final double size = run.fontSizePt > 0
        ? run.fontSizePt * sizeScale
        : fallbackSize;
    final String color = run.color.isEmpty ? fallbackColor : run.color;
    final bool bold =
        run.bold &&
        !run.fontFamily.toLowerCase().contains('microsoft sans serif');
    for (final int cp in run.text.runes) {
      final String ch = String.fromCharCode(cp);
      if (ch == '\n') {
        if (segments.isNotEmpty) {
          words.add(_RichWord(segments, spaceBefore, pendingBreak));
          segments = <_RichSegment>[];
        }
        pendingBreak = true;
        pendingSpace = false;
        continue;
      }
      if (ch.trim().isEmpty) {
        if (segments.isNotEmpty) {
          words.add(_RichWord(segments, spaceBefore, pendingBreak));
          segments = <_RichSegment>[];
          pendingBreak = false;
        }
        pendingSpace = true;
        continue;
      }
      if (segments.isEmpty) {
        spaceBefore = pendingSpace;
        pendingSpace = false;
      }
      if (segments.isNotEmpty &&
          segments.last.matches(
            size,
            color,
            bold,
            run.italic,
            run.fontFamily,
          )) {
        segments.last.text += ch;
      } else {
        segments.add(
          _RichSegment(
            text: ch,
            size: size,
            color: color,
            bold: bold,
            italic: run.italic,
            family: run.fontFamily,
          ),
        );
      }
      if (ch == '-') {
        words.add(_RichWord(segments, spaceBefore, pendingBreak));
        segments = <_RichSegment>[];
        pendingBreak = false;
        spaceBefore = false;
      }
    }
  }
  if (segments.isNotEmpty) {
    words.add(_RichWord(segments, spaceBefore, pendingBreak));
  }
  if (words.isEmpty) return 0;

  final List<List<_RichWord>> lines = <List<_RichWord>>[];
  var line = <_RichWord>[];
  var lineWidth = 0.0;
  for (final _RichWord word in words) {
    if (word.breakBefore && line.isNotEmpty) {
      lines.add(line);
      line = <_RichWord>[];
      lineWidth = 0;
    }
    final _RichSegment? first = word.segments.isEmpty
        ? null
        : word.segments.first;
    final double gap = word.spaceBefore && first != null
        ? sink.spaceWidth(
            first.size,
            bold: first.bold,
            italic: first.italic,
            family: first.family,
          )
        : 0;
    final double wordWidth = gap + word.width(sink);
    if (line.isNotEmpty && lineWidth + wordWidth > maxWidth) {
      lines.add(line);
      line = <_RichWord>[];
      lineWidth = 0;
    }
    line.add(word);
    lineWidth += wordWidth;
  }
  if (line.isNotEmpty) lines.add(line);

  var cy = y;
  for (final List<_RichWord> current in lines) {
    var width = 0.0;
    var height = 0.0;
    for (final _RichWord word in current) {
      final _RichSegment? first = word.segments.isEmpty
          ? null
          : word.segments.first;
      if (word.spaceBefore && first != null) {
        width += sink.spaceWidth(
          first.size,
          bold: first.bold,
          italic: first.italic,
          family: first.family,
        );
      }
      width += word.width(sink);
      for (final _RichSegment segment in word.segments) {
        height = math.max(
          height,
          _slideLineAdvance(
            sink,
            paragraph,
            shape,
            segment.size,
            bold: segment.bold,
            italic: segment.italic,
            family: segment.family.isEmpty ? null : segment.family,
          ),
        );
      }
    }
    var cx = x;
    if (align == _TextAlign.center) {
      cx += (maxWidth - width) / 2;
    } else if (align == _TextAlign.right) {
      cx += maxWidth - width;
    }
    for (final _RichWord word in current) {
      final _RichSegment? first = word.segments.isEmpty
          ? null
          : word.segments.first;
      if (word.spaceBefore && first != null) {
        cx += sink.spaceWidth(
          first.size,
          bold: first.bold,
          italic: first.italic,
          family: first.family,
        );
      }
      for (final _RichSegment segment in word.segments) {
        if (paint) {
          sink.drawText(
            segment.text,
            cx,
            cy + segment.size,
            segment.size,
            segment.color,
            bold: segment.bold,
            italic: segment.italic,
            family: segment.family.isEmpty ? null : segment.family,
            baseLevel: paragraph.rightToLeft ? 1 : 0,
          );
        }
        cx += sink.measureStyled(
          segment.text,
          segment.size,
          bold: segment.bold,
          italic: segment.italic,
          family: segment.family,
          baseLevel: paragraph.rightToLeft ? 1 : 0,
        );
      }
    }
    cy += height;
  }
  return cy - y;
}

PmlTextRun? _firstRichRun(PmlTextParagraph paragraph) {
  for (final PmlTextRun run in paragraph.runs) {
    if (run.text.isNotEmpty) return run;
  }
  return paragraph.runs.isEmpty ? null : paragraph.runs.first;
}

String _paragraphText(PmlTextParagraph paragraph) =>
    paragraph.runs.map((PmlTextRun run) => run.text).join();

void _wrapShapeText(
  _PageSink sink,
  String text,
  double x,
  double y,
  double maxWidth,
  double size,
  String color, {
  double? lineAdvance,
}) {
  final SfntFont? layoutFont = sink.pack.layoutFont;
  if (layoutFont != null) {
    var cy = y;
    for (final String para in text.split('\n')) {
      if (para.isEmpty) {
        cy += lineAdvance ?? size * 1.25;
        continue;
      }
      final List<BrokenLine> lines = LineBreaker.breakLines(
        text: para,
        maxWidth: maxWidth,
        widthOf: (int cp) => sink.pack.widthOf(cp, size),
        glyphIdOf: sink.pack.glyphIdOf,
        markAttachOf: GposMarkToBase.fnFor(
          layoutFont,
          size,
          faceFor: sink.pack.fontFor,
        ),
        glyphFormOf: GsubForms.fnFor(
          faceOf: (glyph) => sink.pack.fontFor(glyph.codePoint),
          sizeOf: (_) => size,
        ),
      );
      for (var lineIndex = 0; lineIndex < lines.length; lineIndex++) {
        final line = lines[lineIndex];
        if (line.glyphs.isEmpty) {
          cy += lineAdvance ?? size * 1.25;
          continue;
        }
        final bool rtl = line.glyphs.any((ShapedGlyph g) => g.level.isOdd);
        var cx = rtl ? x + maxWidth - line.width : x;
        // Tm d=-1 grows glyphs up the flipped page; y is the baseline.
        final double baseline = cy + size;
        final logicalText = _brokenLineActualText(
          para,
          line,
          first: lineIndex == 0,
        );
        if (logicalText != null) sink.canvas.beginActualText(logicalText);
        for (final ShapedGlyph g in line.glyphs) {
          if (g.codePoint < 32) {
            continue;
          }
          sink.drawGlyph(
            LaidOutGlyph(
              glyph: g,
              x: cx + g.paintDx,
              y: baseline - g.paintDy,
              color: color,
              fontSize: size,
              bold: false,
              underline: WmlUnderline.none,
            ),
          );
          cx += g.advance;
        }
        if (logicalText != null) sink.canvas.endActualText();
        cy += lineAdvance ?? size * 1.35;
      }
    }
    return;
  }
  var cy = y;
  for (final String paragraph in text.split('\n')) {
    if (paragraph.isEmpty) {
      cy += lineAdvance ?? size * 1.25;
      continue;
    }
    final List<String> words = paragraph
        .split(RegExp(r'\s+'))
        .where((String word) => word.isNotEmpty)
        .toList(growable: false);
    var line = '';
    for (final String word in words) {
      final String next = line.isEmpty ? word : '$line $word';
      if (sink.measure(next, size) > maxWidth && line.isNotEmpty) {
        sink.drawText(line, x, cy + size, size, color);
        line = word;
        cy += lineAdvance ?? size * 1.25;
      } else {
        line = next;
      }
    }
    if (line.isNotEmpty) {
      sink.drawText(line, x, cy + size, size, color);
    }
    cy += lineAdvance ?? size * 1.35;
  }
}
