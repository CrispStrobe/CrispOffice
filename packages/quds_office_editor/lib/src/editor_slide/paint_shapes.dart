part of 'render_slide_stage.dart';

/// Draws text boxes, arrows and other shapes that are not on a slide, with the
/// painter of slides. All sizes are in points.
class OfficeShapePainter with _ShapePainting {
  OfficeShapePainter(this.config, {required this.images, this.onImageReady});

  @override
  OfficeSurfaceConfig config;

  final VisualImageCache images;
  final VoidCallback? onImageReady;

  @override
  Color get _paper => const Color(0xFFFFFFFF);

  /// Draws [shape] into [r]. Lines on sheets that go to the left [reflect]
  /// the others, as they lead from cell to cell.
  void paint(Canvas canvas, PmlShape shape, Rect r, {bool reflect = false}) {
    canvas.save();
    final degrees = shape.transform.rotationDegrees;
    if (degrees.abs() >= 0.01) {
      canvas
        ..translate(r.center.dx, r.center.dy)
        ..rotate(degrees * math.pi / 180)
        ..translate(-r.center.dx, -r.center.dy);
    }
    if (shape.visual case final visual?) {
      PaintOfficeVisual.paint(
        canvas,
        r,
        visual,
        fontFamily: _theme.fontFamily ?? PaintRunText.fontFallbacks.first,
        images: images,
        onImageReady: onImageReady ?? () {},
        shapeRotationDegrees: degrees,
      );
    } else {
      final turned = shape.transform;
      _paintShapeFill(
        canvas,
        shape,
        r,
        shape.fillColor,
        transform: reflect && shape.preset == PmlShapePreset.connector
            ? PmlTransform(
                x: turned.x,
                y: turned.y,
                cx: turned.cx,
                cy: turned.cy,
                rot: turned.rot,
                flipH: !turned.flipH,
                flipV: turned.flipV,
              )
            : null,
      );
      _paintShapeText(canvas, shape, r);
    }
    canvas.restore();
  }
}

/// How shapes and their text are drawn, on slides and elsewhere.
mixin _ShapePainting {
  OfficeSurfaceConfig get config;

  /// The color under shapes without one.
  Color get _paper;

  // What is edited, which is nothing where shapes are only shown.
  bool get hasFocus => false;
  bool get editing => false;
  bool get presenting => false;
  PmlShape? get selected => null;
  int get editCaret => 0;
  int get editBase => 0;

  OfficeTheme get _theme => config.theme;

  Color _textColor(PmlShape shape, {Color? background}) {
    final int? own = int.tryParse(shape.textColor, radix: 16);
    if (own != null) {
      final Color authored = Color(0xFF000000 | own);
      return background == null
          ? authored
          : _theme.resolveDocumentColor(authored, background: background);
    }
    final int? fill = int.tryParse(shape.fillColor, radix: 16);
    final int rgb = fill ?? ((background ?? _paper).toARGB32() & 0xFFFFFF);
    final int r = (rgb >> 16) & 0xFF;
    final int g = (rgb >> 8) & 0xFF;
    final int b = rgb & 0xFF;
    return (0.299 * r + 0.587 * g + 0.114 * b) < 140
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF1A1A1A);
  }

  /// Fill of a shape, or nothing when [PmlShape.fillColor] is empty (no fill).
  void _paintShapeFill(
    Canvas canvas,
    PmlShape shape,
    Rect r,
    String hex, {
    PmlTransform? transform,
  }) {
    final ended = _paintLineEnds(canvas, shape, r, transform);
    if (ended && shape.preset == PmlShapePreset.connector) return;
    if (shape.preset == PmlShapePreset.connector) {
      final bool hasStroke = shape.strokeColor.isNotEmpty;
      final int? stroke = int.tryParse(
        hasStroke ? shape.strokeColor : hex,
        radix: 16,
      );
      if (stroke != null) {
        final PmlTransform geometry = transform ?? shape.transform;
        final bool flipH = geometry.flipH;
        final bool flipV = geometry.flipV;
        canvas.drawLine(
          Offset(flipH ? r.right : r.left, flipV ? r.bottom : r.top),
          Offset(flipH ? r.left : r.right, flipV ? r.top : r.bottom),
          Paint()
            ..color = Color(0xFF000000 | stroke)
            ..strokeWidth = hasStroke
                ? (shape.strokeWidth <= 0 ? 1 : shape.strokeWidth)
                : 1.6,
        );
      }
      return;
    }
    final int? fill = int.tryParse(hex, radix: 16);
    if (fill != null) {
      final Paint paint = Paint()
        ..color = Color(0xFF000000 | fill).withValues(alpha: shape.fillOpacity);
      final PmlGradientFill? gradient = shape.gradient;
      if (gradient != null && gradient.stops.length >= 2) {
        final List<Color> colors = <Color>[
          for (final stop in gradient.stops)
            Color(0xFF000000 | (int.tryParse(stop.color, radix: 16) ?? 0)),
        ];
        final List<double> stops = <double>[
          for (final stop in gradient.stops) stop.position,
        ];
        if (gradient.radial) {
          paint.shader = ui.Gradient.radial(
            r.center,
            math.sqrt(r.width * r.width + r.height * r.height) / 2,
            colors,
            stops,
          );
        } else {
          final double radians = gradient.angleDegrees * math.pi / 180;
          final Offset direction = Offset(math.cos(radians), math.sin(radians));
          final double radius =
              (r.width * direction.dx.abs() + r.height * direction.dy.abs()) /
              2;
          paint.shader = ui.Gradient.linear(
            r.center - direction * radius,
            r.center + direction * radius,
            colors,
            stops,
          );
        }
      }
      _paintShapeGeometry(canvas, shape, r, paint, transform: transform);
    }
    final int? stroke = int.tryParse(shape.strokeColor, radix: 16);
    if (ended) return;
    if (stroke != null) {
      _paintShapeGeometry(
        canvas,
        shape,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = shape.strokeWidth
          ..color = Color(0xFF000000 | stroke),
        transform: transform,
      );
    } else if (fill == null &&
        shape.placeholder &&
        shape.text.isEmpty &&
        !presenting &&
        config.allowsMutation) {
      canvas.drawRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0x66808080),
      );
    }
  }

  /// Draws the line of a shape that has arrows, or tells that it has none.
  bool _paintLineEnds(
    Canvas canvas,
    PmlShape shape,
    Rect r,
    PmlTransform? transform,
  ) {
    final int? stroke = int.tryParse(shape.strokeColor, radix: 16);
    final ended = stroke == null
        ? null
        : endedLine(
            shape,
            r.left,
            r.top,
            r.width,
            r.height,
            transform: transform,
          );
    if (ended == null) return false;
    Path path(List<(double, double)> points) =>
        Path()..addPolygon([for (final (x, y) in points) Offset(x, y)], false);
    final paint = Paint()..color = Color(0xFF000000 | stroke!);
    canvas.save();
    if (shape.preset != PmlShapePreset.connector) {
      _flip(canvas, r, transform ?? shape.transform);
    }
    for (final end in ended.ends) {
      canvas.drawPath(path(end)..close(), paint);
    }
    canvas.drawPath(
      path(ended.line),
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = shape.strokeWidth <= 0 ? 1 : shape.strokeWidth,
    );
    canvas.restore();
    return true;
  }

  void _flip(Canvas canvas, Rect r, PmlTransform geometry) {
    if (!geometry.flipH && !geometry.flipV) return;
    canvas.translate(r.center.dx, r.center.dy);
    canvas.scale(geometry.flipH ? -1 : 1, geometry.flipV ? -1 : 1);
    canvas.translate(-r.center.dx, -r.center.dy);
  }

  void _paintShapeGeometry(
    Canvas canvas,
    PmlShape shape,
    Rect r,
    Paint paint, {
    PmlTransform? transform,
  }) {
    canvas.save();
    _flip(canvas, r, transform ?? shape.transform);
    _paintOutline(canvas, shape, r, paint);
    canvas.restore();
  }

  void _paintOutline(Canvas canvas, PmlShape shape, Rect r, Paint paint) {
    switch (shape.preset) {
      case PmlShapePreset.rect:
        canvas.drawRect(r, paint);
      case PmlShapePreset.roundRect:
        final callout = shape.roundedCallout;
        if (callout != null) {
          canvas.drawPath(_roundedCalloutPath(r, callout), paint);
          return;
        }
        final double radius = math.min(8, r.shortestSide / 4);
        canvas.drawRRect(
          RRect.fromRectAndRadius(r, Radius.circular(radius)),
          paint,
        );
      case PmlShapePreset.ellipse:
        canvas.drawOval(r, paint);
      case PmlShapePreset.triangle:
        canvas.drawPath(
          Path()
            ..moveTo(r.center.dx, r.top)
            ..lineTo(r.right, r.bottom)
            ..lineTo(r.left, r.bottom)
            ..close(),
          paint,
        );
      case PmlShapePreset.connector:
        break;
      case PmlShapePreset.freeform:
        final Path path = Path();
        if (shape.path.isNotEmpty) {
          final w = shape.pathWidth;
          final h = shape.pathHeight;
          final sx = w != null && w > 0 ? r.width / w : 1 / 12700;
          final sy = h != null && h > 0 ? r.height / h : 1 / 12700;
          for (final (index, point) in shape.path.indexed) {
            if (point.close) {
              path.close();
            } else if (index == 0 || point.move) {
              path.moveTo(r.left + point.x * sx, r.top + point.y * sy);
            } else {
              path.lineTo(r.left + point.x * sx, r.top + point.y * sy);
            }
          }
          if (w == null) path.close();
        } else {
          path.addRect(r);
        }
        canvas.drawPath(path, paint);
      case PmlShapePreset.downArrow:
      case PmlShapePreset.upArrow:
      case PmlShapePreset.leftArrow:
      case PmlShapePreset.rightArrow:
        canvas.drawPath(_arrowPath(r, shape.preset), paint);
      case PmlShapePreset.diamond:
      case PmlShapePreset.hexagon:
      case PmlShapePreset.pentagon:
      case PmlShapePreset.homePlate:
      case PmlShapePreset.chevron:
      case PmlShapePreset.parallelogram:
      case PmlShapePreset.trapezoid:
        canvas.drawPath(_shapePath(r, shape.preset), paint);
    }
  }

  Path _roundedCalloutPath(Rect r, PmlRoundedCallout callout) {
    // DrawingML wedgeRoundRectCallout. The two tail base points sit on the
    // chosen side, on one of two quarter-width / quarter-height segments.
    final dx = callout.tipX.clamp(-2147483647, 2147483647) / 100000;
    final dy = callout.tipY.clamp(-2147483647, 2147483647) / 100000;
    final vertical = dy.abs() > dx.abs();
    final x1 = r.left + r.width * (dx > 0 ? 7 : 2) / 12;
    final x2 = x1 + r.width / 4;
    final y1 = r.top + r.height * (dy > 0 ? 7 : 2) / 12;
    final y2 = y1 + r.height / 4;
    final tip = Offset(r.center.dx + r.width * dx, r.center.dy + r.height * dy);
    final corner = _roundedCalloutRadius(r, callout);
    final path = Path()..moveTo(r.left, r.top + corner);
    void round(Offset center, double angle) {
      if (corner == 0) {
        path.lineTo(center.dx, center.dy);
      } else {
        path.arcTo(
          Rect.fromCircle(center: center, radius: corner),
          angle,
          math.pi / 2,
          false,
        );
      }
    }

    void tail(Offset from, Offset to) {
      path
        ..lineTo(from.dx, from.dy)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(to.dx, to.dy);
    }

    round(Offset(r.left + corner, r.top + corner), math.pi);
    if (vertical && dy <= 0) tail(Offset(x1, r.top), Offset(x2, r.top));
    round(Offset(r.right - corner, r.top + corner), -math.pi / 2);
    if (!vertical && dx > 0) tail(Offset(r.right, y1), Offset(r.right, y2));
    round(Offset(r.right - corner, r.bottom - corner), 0);
    if (vertical && dy > 0) tail(Offset(x2, r.bottom), Offset(x1, r.bottom));
    round(Offset(r.left + corner, r.bottom - corner), math.pi / 2);
    if (!vertical && dx <= 0) tail(Offset(r.left, y2), Offset(r.left, y1));
    return path..close();
  }

  Path _arrowPath(Rect r, PmlShapePreset preset) {
    final bool vertical =
        preset == PmlShapePreset.downArrow || preset == PmlShapePreset.upArrow;
    final double shaft = (vertical ? r.width : r.height) * 0.48;
    final double head = (vertical ? r.height : r.width) * 0.48;
    final Path path = Path();
    switch (preset) {
      case PmlShapePreset.downArrow:
        final double left = r.left + (r.width - shaft) / 2;
        final double bottom = r.bottom - head;
        path
          ..moveTo(left, r.top)
          ..lineTo(left + shaft, r.top)
          ..lineTo(left + shaft, bottom)
          ..lineTo(r.right, bottom)
          ..lineTo(r.center.dx, r.bottom)
          ..lineTo(r.left, bottom)
          ..lineTo(left, bottom)
          ..close();
      case PmlShapePreset.upArrow:
        final double left = r.left + (r.width - shaft) / 2;
        final double top = r.top + head;
        path
          ..moveTo(left, r.bottom)
          ..lineTo(left + shaft, r.bottom)
          ..lineTo(left + shaft, top)
          ..lineTo(r.right, top)
          ..lineTo(r.center.dx, r.top)
          ..lineTo(r.left, top)
          ..lineTo(left, top)
          ..close();
      case PmlShapePreset.leftArrow:
        final double top = r.top + (r.height - shaft) / 2;
        final double right = r.right - head;
        path
          ..moveTo(r.right, top)
          ..lineTo(r.right, top + shaft)
          ..lineTo(right, top + shaft)
          ..lineTo(right, r.bottom)
          ..lineTo(r.left, r.center.dy)
          ..lineTo(right, r.top)
          ..lineTo(right, top)
          ..close();
      case PmlShapePreset.rightArrow:
        final double top = r.top + (r.height - shaft) / 2;
        final double left = r.left + head;
        path
          ..moveTo(r.left, top)
          ..lineTo(r.left, top + shaft)
          ..lineTo(left, top + shaft)
          ..lineTo(left, r.bottom)
          ..lineTo(r.right, r.center.dy)
          ..lineTo(left, r.top)
          ..lineTo(left, top)
          ..close();
      case PmlShapePreset.diamond:
      case PmlShapePreset.hexagon:
      case PmlShapePreset.pentagon:
      case PmlShapePreset.homePlate:
      case PmlShapePreset.chevron:
      case PmlShapePreset.parallelogram:
      case PmlShapePreset.trapezoid:
        return _shapePath(r, preset);
      case PmlShapePreset.rect:
      case PmlShapePreset.roundRect:
      case PmlShapePreset.ellipse:
      case PmlShapePreset.triangle:
      case PmlShapePreset.connector:
      case PmlShapePreset.freeform:
        path.addRect(r);
    }
    return path;
  }

  Path _shapePath(Rect r, PmlShapePreset preset) {
    final Path path = Path();
    switch (preset) {
      case PmlShapePreset.diamond:
        path
          ..moveTo(r.center.dx, r.top)
          ..lineTo(r.right, r.center.dy)
          ..lineTo(r.center.dx, r.bottom)
          ..lineTo(r.left, r.center.dy);
      case PmlShapePreset.hexagon:
        path
          ..moveTo(r.left + r.width * 0.25, r.top)
          ..lineTo(r.left + r.width * 0.75, r.top)
          ..lineTo(r.right, r.center.dy)
          ..lineTo(r.left + r.width * 0.75, r.bottom)
          ..lineTo(r.left + r.width * 0.25, r.bottom)
          ..lineTo(r.left, r.center.dy);
      case PmlShapePreset.pentagon:
        // A regular pentagon normalized to its bounding rectangle.
        final double inset = (3 - math.sqrt(5)) / 4;
        path
          ..moveTo(r.left, r.top + r.height * inset * 2)
          ..lineTo(r.center.dx, r.top)
          ..lineTo(r.right, r.top + r.height * inset * 2)
          ..lineTo(r.right - r.width * inset, r.bottom)
          ..lineTo(r.left + r.width * inset, r.bottom);
      case PmlShapePreset.homePlate:
        final double head = r.shortestSide / 2;
        path
          ..moveTo(r.left, r.top)
          ..lineTo(r.right - head, r.top)
          ..lineTo(r.right, r.center.dy)
          ..lineTo(r.right - head, r.bottom)
          ..lineTo(r.left, r.bottom);
      case PmlShapePreset.chevron:
        path
          ..moveTo(r.left, r.top)
          ..lineTo(r.left + r.width * 0.75, r.top)
          ..lineTo(r.right, r.center.dy)
          ..lineTo(r.left + r.width * 0.75, r.bottom)
          ..lineTo(r.left, r.bottom)
          ..lineTo(r.left + r.width * 0.25, r.center.dy);
      case PmlShapePreset.parallelogram:
        path
          ..moveTo(r.left + r.width * 0.25, r.top)
          ..lineTo(r.right, r.top)
          ..lineTo(r.left + r.width * 0.75, r.bottom)
          ..lineTo(r.left, r.bottom);
      case PmlShapePreset.trapezoid:
        path
          ..moveTo(r.left + r.width * 0.2, r.top)
          ..lineTo(r.left + r.width * 0.8, r.top)
          ..lineTo(r.right, r.bottom)
          ..lineTo(r.left, r.bottom);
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
        path.addRect(r);
    }
    path.close();
    return path;
  }

  TextPainter _shapePainter(PmlShape shape, String text, Rect r, Color color) {
    final double baseSize = shape.fontSizePt > 0 ? shape.fontSizePt : 16;
    final double fontSize = _displayFontSize(shape, baseSize);
    final double lineHeight =
        _normalLineHeight(shape, baseSize) * (1 - shape.lineSpacingReduction);
    final int lines =
        !shape.shouldClipTextVertically ||
            shape.growsToFitText ||
            _growsWithText(r) ||
            lineHeight == 0
        ? 32
        : (r.height / lineHeight).ceil().clamp(1, 32);
    final bool rtl = shape.rightToLeft ?? PaintRunText.looksRtl(text);
    final TextAlign align = switch (shape.textAlign) {
      PmlTextAlign.center => TextAlign.center,
      PmlTextAlign.right => TextAlign.right,
      PmlTextAlign.justify => TextAlign.justify,
      PmlTextAlign.left =>
        shape.rightToLeft == null && rtl ? TextAlign.right : TextAlign.left,
    };
    final width = math.max(8.0, shape.textInsets.contentWidth(r.width));
    return TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          height: _flutterLineHeight(fontSize > 0 ? lineHeight / fontSize : 0),
          color: color,
          fontWeight: FontWeight.normal,
          fontFamily: PaintRunText.familyFor(
            text: text,
            themeFamily: _theme.fontFamily,
          ),
          fontFamilyFallback: PaintRunText.fallbacksFor(text),
        ),
      ),
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      textAlign: align,
      maxLines: lines,
      textHeightBehavior: shape.lineSpacingReduction > 0
          ? const ui.TextHeightBehavior(
              applyHeightToFirstAscent: false,
              applyHeightToLastDescent: false,
            )
          : null,
    )..layout(
      minWidth: shape.wrapsText ? 0 : width,
      maxWidth: shape.wrapsText ? width : double.infinity,
    );
  }

  Offset _plainTextOrigin(PmlShape shape, Rect rect, TextPainter painter) =>
      _shapeTextOrigin(shape, rect, painter.height) +
      Offset(
        shape.wrapsText
            ? 0
            : _overflowAlignment(
                painter,
                math.max(8.0, shape.textInsets.contentWidth(rect.width)),
              ),
        0,
      );

  List<_SlideParagraph> _layoutRichText(
    PmlShape shape,
    List<PmlTextParagraph> paragraphs,
    Rect rect,
    Color color, {
    Color? background,
  }) {
    final layouts = <_SlideParagraph>[];
    final fullWidth = shape.textInsets.contentWidth(rect.width);
    var top = 0.0;
    var start = 0;
    for (final paragraph in paragraphs) {
      final rtl =
          paragraph.definedProperties.contains(PmlParagraphProperty.direction)
          ? paragraph.rightToLeft
          : shape.rightToLeft ??
                PaintRunText.looksRtl(
                  paragraph.runs.map((run) => run.text).join(),
                );
      final direction = rtl ? TextDirection.rtl : TextDirection.ltr;
      final alignment = switch (paragraph.align) {
        PmlTextAlign.center => TextAlign.center,
        PmlTextAlign.right => TextAlign.right,
        PmlTextAlign.justify => TextAlign.justify,
        PmlTextAlign.left => rtl ? TextAlign.right : TextAlign.left,
      };
      var naturalLineHeight = 0.0;
      final usesLineSpacingRatio =
          paragraph.spaceBeforeLineRatio != 0 ||
          paragraph.spaceAfterLineRatio != 0;
      final fixed = paragraph.lineSpacingPt;
      final percentage = math.max(
        0,
        paragraph.lineSpacing - shape.lineSpacingReduction,
      );
      TextSpan span(PmlTextRun run, String text) {
        final base = run.fontSizePt > 0
            ? run.fontSizePt
            : paragraph.defaultFontSizePt > 0
            ? paragraph.defaultFontSizePt
            : shape.fontSizePt > 0
            ? shape.fontSizePt
            : 16.0;
        final size = _displayFontSize(shape, base);
        final lineHeight = _normalLineHeight(shape, base);
        final authoredColor = run.color.isEmpty
            ? color
            : _hexColor(run.color, color);
        final runColor = background == null
            ? authoredColor
            : _theme.resolveDocumentColor(
                authoredColor,
                background: background,
              );
        final family = run.fontFamily.isNotEmpty
            ? run.fontFamily
            : paragraph.defaultFontFamily.isNotEmpty
            ? paragraph.defaultFontFamily
            : _theme.fontFamily;
        final style = TextStyle(
          fontSize: size,
          // PowerPoint applies authored tracking after scaling the font.
          letterSpacing:
              run.letterSpacingPt ?? paragraph.defaultLetterSpacingPt,
          color: runColor,
          fontWeight:
              run.bold &&
                  !run.fontFamily.toLowerCase().contains('microsoft sans serif')
              ? FontWeight.bold
              : FontWeight.normal,
          fontStyle: run.italic ? FontStyle.italic : FontStyle.normal,
          decoration: run.underline || run.strike
              ? TextDecoration.combine([
                  if (run.underline) TextDecoration.underline,
                  if (run.strike) TextDecoration.lineThrough,
                ])
              : null,
          fontFamily: PaintRunText.familyFor(
            text: text,
            runFamily: family,
            themeFamily: _theme.fontFamily,
          ),
          fontFamilyFallback: PaintRunText.fallbacksFor(
            text,
            runFamily: family,
          ),
        );
        if (usesLineSpacingRatio) {
          naturalLineHeight = math.max(naturalLineHeight, lineHeight);
        }
        if (fixed != null && fixed.isFinite) {
          return TextSpan(
            text: text,
            style: style.copyWith(
              height: _flutterLineHeight(
                size > 0 ? math.max(0, fixed) / size : 0,
              ),
            ),
          );
        }
        if (size <= 0) {
          return TextSpan(text: text, style: style);
        }
        return TextSpan(
          text: text,
          style: style.copyWith(
            height: _flutterLineHeight(lineHeight * percentage / size),
          ),
        );
      }

      final runs = paragraph.runs;
      final marker = paragraph.bullet;
      final margin = rtl ? paragraph.marginRightPt : paragraph.marginLeftPt;
      final firstIndent = paragraph.indentPt;
      final inlineBullet =
          marker != null && runs.isNotEmpty && firstIndent == 0;
      final bulletSpan = marker == null || runs.isEmpty
          ? null
          : span(
              PmlTextRun(
                fontSizePt: runs.first.fontSizePt,
                color: paragraph.bulletColor ?? runs.first.color,
                fontFamily: paragraph.bulletFont ?? runs.first.fontFamily,
                letterSpacingPt: 0,
              ),
              _slideBulletText(marker, paragraph.bulletFont),
            );
      final paragraphSpans = <TextSpan>[
        if (inlineBullet) bulletSpan!,
        for (final run in runs) span(run, _slideRunText(run)),
        if (runs.isEmpty)
          span(
            PmlTextRun(
              bold: paragraph.defaultBold,
              italic: paragraph.defaultItalic,
            ),
            '\u200b',
          ),
      ];
      final spans =
          alignment == TextAlign.justify &&
              !rtl &&
              marker == null &&
              shape.wrapsText
          ? paragraphSpans.expand(_quantizedSlideAdvances).toList()
          : paragraphSpans;
      final leadStyle = spans[inlineBullet ? 1 : 0].style!;
      final uniformAdvance =
          fixed == null &&
              percentage > 0 &&
              leadStyle.height != null &&
              spans.every(
                (item) =>
                    item.style!.fontSize == leadStyle.fontSize &&
                    item.style!.height == leadStyle.height,
              )
          ? leadStyle.fontSize! * leadStyle.height!
          : null;
      // A uniform point size defines one line box, even when runs mix font
      // families or weights with different ascent and descent proportions.
      final strut =
          uniformAdvance != null &&
              spans.any((item) {
                final style = item.style!;
                return style.fontFamily != leadStyle.fontFamily ||
                    style.fontWeight != leadStyle.fontWeight ||
                    style.fontStyle != leadStyle.fontStyle;
              })
          ? StrutStyle.fromTextStyle(leadStyle, forceStrutHeight: true)
          : null;
      if (layouts.isNotEmpty) {
        top +=
            paragraph.spaceBeforePt +
            naturalLineHeight * paragraph.spaceBeforeLineRatio;
      }
      final layoutWidth = math.max(
        8.0,
        fullWidth - paragraph.marginLeftPt - paragraph.marginRightPt,
      );
      final left = paragraph.marginLeftPt;
      TextPainter layout(List<TextSpan> content, double width, int maxLines) =>
          TextPainter(
            text: TextSpan(children: content),
            textDirection: direction,
            textAlign: alignment,
            maxLines: maxLines,
            strutStyle: strut,
            textHeightBehavior: fixed != null || percentage == 0
                ? const ui.TextHeightBehavior(
                    applyHeightToFirstAscent: false,
                    applyHeightToLastDescent: false,
                  )
                : null,
          )..layout(
            minWidth: width,
            maxWidth: shape.wrapsText ? width : double.infinity,
          );

      double advance(TextPainter painter) {
        final lines = painter.computeLineMetrics();
        if (lines.length == 1) {
          if (fixed != null) return fixed;
          if (percentage == 0) return 0;
        }
        if (fixed != null) return painter.height;
        if (uniformAdvance != null) return uniformAdvance * lines.length;
        // TextPainter.height is rounded separately for every paragraph.
        return lines.fold(
          0.0,
          (height, line) => height + line.ascent + line.descent,
        );
      }

      var remaining = runs.fold(0, (length, run) => length + run.text.length);
      var lineStart = start;
      var painterLeft = left;
      var painterWidth = layoutWidth;
      var lineCount = 32;
      var bodySpans = spans;
      TextPainter? firstLine;
      if (marker == null &&
          firstIndent != 0 &&
          remaining > 0 &&
          alignment != TextAlign.justify) {
        final firstWidth = math.max(8.0, layoutWidth - firstIndent);
        final firstLeft = rtl ? left : left + firstIndent;
        final probe = layout(spans, firstWidth, 32);
        final split = probe.getLineBoundary(const TextPosition(offset: 0)).end;
        if (split == remaining) {
          firstLine = probe;
          painterLeft = firstLeft;
          painterWidth = firstWidth;
        } else {
          probe.dispose();
          if (split > 0 && split < remaining) {
            final (head, tail) = _splitSlideSpans(spans, split);
            final headPainter = layout(head, firstWidth, 1);
            layouts.add(
              _SlideParagraph(
                painter: headPainter,
                offset: Offset(
                  firstLeft +
                      (shape.wrapsText
                          ? 0
                          : _overflowAlignment(headPainter, firstWidth)),
                  top,
                ),
                start: start,
                length: split,
                prefixLength: 0,
              ),
            );
            top += advance(headPainter);
            bodySpans = tail;
            lineStart += split;
            remaining -= split;
            lineCount--;
            // Flutter's line boundary excludes an explicit line break.
            // Consume it so the continuation begins on the intended line.
            if (bodySpans.first.text!.startsWith('\n')) {
              bodySpans = _splitSlideSpans(bodySpans, 1).$2;
              lineStart++;
              remaining--;
            }
          }
        }
      }
      if (remaining == 0 && lineStart != start) {
        bodySpans = [span(PmlTextRun(), '\u200b')];
      }
      final painter = firstLine ?? layout(bodySpans, layoutWidth, lineCount);
      final alignmentOffset = shape.wrapsText
          ? 0.0
          : _overflowAlignment(painter, painterWidth);
      final offset = Offset(painterLeft + alignmentOffset, top);
      final hangingBullet = bulletSpan != null && !inlineBullet
          ? (TextPainter(text: bulletSpan, textDirection: direction)..layout())
          : null;
      final bulletOffset = hangingBullet == null
          ? null
          : Offset(
              alignmentOffset +
                  (rtl
                      ? fullWidth - margin - firstIndent - hangingBullet.width
                      : left + firstIndent),
              top +
                  painter.computeDistanceToActualBaseline(
                    TextBaseline.alphabetic,
                  ) -
                  hangingBullet.computeDistanceToActualBaseline(
                    TextBaseline.alphabetic,
                  ),
            );
      layouts.add(
        _SlideParagraph(
          painter: painter,
          offset: offset,
          start: lineStart,
          length: remaining,
          prefixLength: inlineBullet ? marker.length : 0,
          bullet: hangingBullet,
          bulletOffset: bulletOffset,
        ),
      );
      start = lineStart + remaining + 1;
      top +=
          advance(painter) +
          paragraph.spaceAfterPt +
          naturalLineHeight * paragraph.spaceAfterLineRatio;
    }
    return layouts;
  }

  // Flutter reserves a zero height multiplier for natural font metrics.
  // Keep a zero authored advance collapsed without changing its stored value.
  double _flutterLineHeight(double value) => value == 0 ? 0.001 : value;

  Color _hexColor(String hex, Color fallback) {
    if (hex.isEmpty) {
      return fallback;
    }
    final int? rgb = int.tryParse(hex, radix: 16);
    if (rgb == null) {
      return fallback;
    }
    return Color(0xFF000000 | rgb);
  }

  void _paintShapeText(
    Canvas canvas,
    PmlShape shape,
    Rect r, {
    String? text,
    Color? background,
  }) {
    final bool isEdit = editing && identical(shape, selected);
    final String body = text ?? shape.text;
    if (body.isEmpty && !isEdit) {
      return;
    }
    canvas.save();
    if (shape.shouldClipTextVertically &&
        !shape.growsToFitText &&
        !_growsWithText(r)) {
      final bounds = shape.wrapsText ? r : canvas.getLocalClipBounds();
      canvas.clipRect(
        Rect.fromLTRB(bounds.left, r.top, bounds.right, r.bottom),
      );
    }
    final Color color = _textColor(shape, background: background);
    final textRect = _shapeTextRect(shape, r);
    final paragraphs = body == shape.text
        ? shape.resolvedRichText
        : const <PmlTextParagraph>[];
    if (paragraphs.isNotEmpty) {
      final layout = _layoutRichText(
        shape,
        paragraphs,
        textRect,
        color,
        background: background,
      );
      try {
        final origin = _shapeTextOrigin(
          shape,
          textRect,
          _richTextHeight(layout),
        );
        final caretParagraph = isEdit && config.showsCaret && hasFocus
            ? layout.lastWhere(
                (paragraph) => paragraph.start <= editCaret,
                orElse: () => layout.first,
              )
            : null;
        for (final paragraph in layout) {
          if (paragraph.bullet case final bullet?) {
            bullet.paint(canvas, origin + paragraph.bulletOffset!);
          }
          _paintTextPainter(
            canvas,
            paragraph.painter,
            origin + paragraph.offset,
            color,
            shape.rightToLeft ?? PaintRunText.looksRtl(body),
            selectionStart: isEdit
                ? math.min(editBase, editCaret) - paragraph.start
                : null,
            selectionEnd: isEdit
                ? math.max(editBase, editCaret) - paragraph.start
                : null,
            caret: identical(caretParagraph, paragraph)
                ? editCaret - paragraph.start
                : null,
            length: paragraph.length,
            prefix: paragraph.prefixLength,
          );
        }
      } finally {
        for (final paragraph in layout) {
          paragraph.dispose();
        }
      }
    } else {
      final painter = _shapePainter(shape, body, textRect, color);
      try {
        _paintTextPainter(
          canvas,
          painter,
          _plainTextOrigin(shape, textRect, painter),
          color,
          shape.rightToLeft ??
              (PaintRunText.looksRtl(body) ||
                  config.textDirection == TextDirection.rtl),
          selectionStart: isEdit ? math.min(editBase, editCaret) : null,
          selectionEnd: isEdit ? math.max(editBase, editCaret) : null,
          caret: isEdit && config.showsCaret && hasFocus ? editCaret : null,
          length: body.length,
        );
      } finally {
        painter.dispose();
      }
    }
    canvas.restore();
  }

  void _paintTextPainter(
    Canvas canvas,
    TextPainter painter,
    Offset origin,
    Color color,
    bool rtl, {
    required int length,
    int? selectionStart,
    int? selectionEnd,
    int? caret,
    int prefix = 0,
  }) {
    if (selectionStart != null && selectionEnd != null) {
      final begin = selectionStart.clamp(0, length);
      final end = selectionEnd.clamp(0, length);
      if (end > begin) {
        for (final box in painter.getBoxesForSelection(
          TextSelection(baseOffset: begin + prefix, extentOffset: end + prefix),
        )) {
          canvas.drawRect(
            Rect.fromLTRB(
              box.left,
              box.top,
              box.right,
              box.bottom,
            ).shift(origin),
            Paint()..color = _theme.selectionFill,
          );
        }
      }
    }
    painter.paint(canvas, origin);
    if (caret != null) {
      final offset = painter.getOffsetForCaret(
        TextPosition(offset: caret.clamp(0, length) + prefix),
        const Rect.fromLTWH(0, 0, 0, 16),
      );
      CaretEngine.paintFlagged(
        canvas,
        stem: Rect.fromLTWH(
          origin.dx + offset.dx,
          origin.dy + offset.dy,
          1,
          18,
        ),
        color: color,
        rtl: rtl,
      );
    }
  }

  Offset _shapeTextOrigin(PmlShape shape, Rect r, double textHeight) => Offset(
    r.left + shape.textInsets.left,
    r.top +
        shape.textInsets.textTop(r.height, textHeight, shape.displayTextAnchor),
  );
}

/// Boxes too short for a line (e.g. `cy="0"` text boxes) grow with their
/// text, as PowerPoint does, instead of clipping it away.
bool _growsWithText(Rect r) => r.height < 24;

double _displayFontSize(PmlShape shape, double authoredSize) {
  final fitted = authoredSize * shape.textScale;
  // PowerPoint paints imported normal autofit at whole point sizes.
  if (shape.textSource != null && shape.textScale < 1 && fitted >= 1) {
    return fitted.roundToDouble();
  }
  return fitted;
}

double _overflowAlignment(TextPainter painter, double width) {
  final offset = math.min(0.0, width - painter.width);
  final rtl = painter.textDirection == TextDirection.rtl;
  return switch (painter.textAlign) {
    TextAlign.center => offset / 2,
    TextAlign.right => offset,
    TextAlign.end => rtl ? 0 : offset,
    TextAlign.start || TextAlign.justify => rtl ? offset : 0,
    TextAlign.left => 0,
  };
}

(List<TextSpan>, List<TextSpan>) _splitSlideSpans(
  List<TextSpan> spans,
  int length,
) {
  final head = <TextSpan>[];
  final tail = <TextSpan>[];
  for (final span in spans) {
    final text = span.text!;
    if (length <= 0) {
      tail.add(span);
    } else if (length >= text.length) {
      head.add(span);
    } else {
      head.add(TextSpan(text: text.substring(0, length), style: span.style));
      tail.add(TextSpan(text: text.substring(length), style: span.style));
    }
    length -= text.length;
  }
  return (head, tail);
}

final _simpleLatin = RegExp(r'^[\u0020-\u007e\u00a0-\u00ff\u2010-\u201f]+$');

final _wordSpacingRuns = RegExp(r'[^ ]+| +');

Iterable<TextSpan> _quantizedSlideAdvances(TextSpan span) {
  final text = span.text!;
  final style = span.style!;
  final family = style.fontFamily;
  final size = style.fontSize!;
  if (family == null ||
      !size.isFinite ||
      size <= 0 ||
      (style.letterSpacing ?? 0) != 0 ||
      !_simpleLatin.hasMatch(text)) {
    return [span];
  }
  final metrics = OfficeHostFonts.paintMetrics(
    family,
    size,
    codePoint: 0x20,
    weight: style.fontWeight == FontWeight.bold ? 700 : 400,
    italic: style.fontStyle == FontStyle.italic,
  );
  if (metrics == null) return [span];

  // PowerPoint quantizes glyph advances to eighths of a point. Apply the
  // resulting width per word while retaining Flutter's glyph shaping.
  return _wordSpacingRuns.allMatches(text).map((match) {
    final word = match[0]!;
    var adjustment = 0.0;
    for (final codePoint in word.codeUnits) {
      if (metrics.font.glyphIdFor(codePoint) == 0) {
        return TextSpan(text: word, style: style);
      }
      final advance = metrics.characterWidth(codePoint);
      adjustment += (advance * 8).round() / 8 - advance;
    }
    return TextSpan(
      text: word,
      style: style.copyWith(letterSpacing: adjustment / word.length),
    );
  });
}

String _slideBulletText(String text, String? family) {
  final lower = family?.toLowerCase() ?? '';
  if (!(lower.startsWith('wingdings') || lower == 'webdings') ||
      text.length != 1 ||
      text.codeUnitAt(0) > 0xff) {
    return text;
  }
  return _slideSymbolText(
    String.fromCharCode(text.codeUnitAt(0) + 0xf000),
    family!,
  );
}

String _slideRunText(PmlTextRun run) =>
    _slideSymbolText(run.text.replaceAll('\t', '\u2003'), run.fontFamily);

String _slideSymbolText(String text, String family) {
  if (family.toLowerCase() != 'wingdings' ||
      OfficeHostFonts.registeredFamily(family) != null) {
    return text;
  }
  return text.replaceAll('\uF0E8', '\u2794').replaceAll('\uF0F3', '\u21D4');
}

double _richTextHeight(List<_SlideParagraph> layouts) =>
    layouts.last.offset.dy + layouts.last.painter.height;

// Native normal autofit rounds the fitted em before calculating leading.
double _normalLineHeight(PmlShape shape, double points) =>
    _displayFontSize(shape, points) * 1.2;

double _roundedCalloutRadius(Rect rect, PmlRoundedCallout callout) =>
    rect.shortestSide * callout.corner.clamp(0, 50000) / 100000;

Rect _shapeTextRect(PmlShape shape, Rect rect) {
  final callout = shape.roundedCallout;
  // DrawingML's wedgeRoundRectCallout text rectangle is inset at the
  // 45-degree point of each rounded corner, before the text body margins.
  return callout == null
      ? rect
      : rect.deflate(_roundedCalloutRadius(rect, callout) * 0.29289);
}
