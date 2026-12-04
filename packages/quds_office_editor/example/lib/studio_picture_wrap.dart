import 'package:flutter/material.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

import 'studio_strings.dart';

class StudioPictureWrap extends StatelessWidget {
  const StudioPictureWrap({
    super.key,
    required this.value,
    required this.language,
    required this.onChanged,
    this.side,
    this.onSideChanged,
    this.onTraceOutline,
    this.onEditOutline,
  });

  final PictureWrap value;
  final StudioLanguage language;
  final ValueChanged<PictureWrap>? onChanged;
  final PictureWrapSide? side;
  final ValueChanged<PictureWrapSide>? onSideChanged;
  final VoidCallback? onTraceOutline;
  final VoidCallback? onEditOutline;

  static const _floating = [
    PictureWrap.square,
    PictureWrap.tight,
    PictureWrap.through,
    PictureWrap.topAndBottom,
    PictureWrap.behind,
    PictureWrap.inFront,
  ];

  String _text(String en, String de, String ar) => switch (language) {
    StudioLanguage.en => en,
    StudioLanguage.de => de,
    StudioLanguage.ar => ar,
  };

  String _label(PictureWrap wrap) => switch (wrap) {
    PictureWrap.inline => _text('In line', 'Mit Text in Zeile', 'ضمن السطر'),
    PictureWrap.square => _text('Square', 'Quadrat', 'مربع'),
    PictureWrap.tight => _text('Tight', 'Eng', 'ضيق'),
    PictureWrap.through => _text('Through', 'Durchgehend', 'خلال'),
    PictureWrap.topAndBottom => _text(
      'Top and bottom',
      'Oben und unten',
      'أعلى وأسفل',
    ),
    PictureWrap.behind => _text('Behind text', 'Hinter den Text', 'خلف النص'),
    PictureWrap.inFront => _text(
      'In front of text',
      'Vor den Text',
      'أمام النص',
    ),
  };

  String get _title => _text('Text wrap', 'Textumbruch', 'التفاف النص');

  String _sideLabel(PictureWrapSide side) => switch (side) {
    PictureWrapSide.bothSides => _text(
      'Both sides',
      'Beide Seiten',
      'الجانبان',
    ),
    PictureWrapSide.left => _text('Left only', 'Nur links', 'اليسار فقط'),
    PictureWrapSide.right => _text('Right only', 'Nur rechts', 'اليمين فقط'),
    PictureWrapSide.largest => _text(
      'Largest side',
      'Größere Seite',
      'الجانب الأوسع',
    ),
  };

  Widget _icon(BuildContext context, PictureWrap wrap) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: CustomPaint(
        size: const Size(32, 24),
        painter: _WrapDiagram(
          wrap,
          ink: colors.onSurfaceVariant,
          picture: colors.primary,
          fill: colors.primaryContainer,
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, PictureWrap wrap, {bool inline = false}) {
    final selected = value == wrap;
    final colors = Theme.of(context).colorScheme;
    final label = _label(wrap);
    return Semantics(
      selected: selected,
      child: Tooltip(
        message: label,
        child: OutlinedButton(
          key: ValueKey(('studio-picture-wrap', wrap)),
          style: OutlinedButton.styleFrom(
            backgroundColor: selected ? colors.secondaryContainer : null,
            side: BorderSide(
              color: selected ? colors.primary : colors.outlineVariant,
            ),
            minimumSize: Size(0, inline ? 40 : 66),
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: onChanged == null ? null : () => onChanged!(wrap),
          child: inline
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _icon(context, wrap),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    _icon(context, wrap),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gallery = _buildGallery();
    final contour = value == PictureWrap.tight || value == PictureWrap.through;
    if (side == null || (!contour && value != PictureWrap.square)) {
      return gallery;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        gallery,
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _sidePicker()),
            if (contour && onEditOutline != null)
              IconButton(
                key: const ValueKey('studio-picture-edit-outline'),
                tooltip: _text(
                  'Edit wrap outline',
                  'Umbruchkontur bearbeiten',
                  'تحرير حدود الالتفاف',
                ),
                onPressed: onEditOutline,
                icon: const Icon(Icons.polyline_outlined),
                visualDensity: VisualDensity.compact,
              ),
            if (contour && onTraceOutline != null)
              IconButton(
                key: const ValueKey('studio-picture-trace-outline'),
                tooltip: _text(
                  'Trace image outline',
                  'Bildkontur erkennen',
                  'تتبّع حدود الصورة',
                ),
                onPressed: onTraceOutline,
                icon: const Icon(Icons.gesture),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
      ],
    );
  }

  Widget _sidePicker() => InputDecorator(
    decoration: InputDecoration(
      labelText: _text('Wrap side', 'Umbruchseite', 'جانب الالتفاف'),
      isDense: true,
      contentPadding: const EdgeInsets.all(8),
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<PictureWrapSide>(
        key: const ValueKey('studio-picture-wrap-side'),
        value: side,
        isDense: true,
        isExpanded: true,
        onChanged: onSideChanged == null
            ? null
            : (choice) {
                if (choice != null) onSideChanged!(choice);
              },
        items: [
          for (final choice in PictureWrapSide.values)
            DropdownMenuItem(
              value: choice,
              child: Text(_sideLabel(choice), overflow: TextOverflow.ellipsis),
            ),
        ],
      ),
    ),
  );

  Widget _buildGallery() => LayoutBuilder(
    builder: (context, constraints) {
      final labelStyle = Theme.of(context).textTheme.labelMedium;
      if (constraints.maxWidth < 220 ||
          MediaQuery.textScalerOf(context).scale(10) > 13) {
        return InputDecorator(
          decoration: InputDecoration(
            labelText: _title,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 8,
            ),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<PictureWrap>(
              key: const ValueKey('studio-picture-wrap-dropdown'),
              isExpanded: true,
              isDense: true,
              value: value,
              selectedItemBuilder: (context) => [
                for (final wrap in [PictureWrap.inline, ..._floating])
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(_label(wrap), overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: onChanged == null
                  ? null
                  : (wrap) {
                      if (wrap != null) onChanged!(wrap);
                    },
              items: [
                for (final wrap in [PictureWrap.inline, ..._floating])
                  DropdownMenuItem(
                    value: wrap,
                    child: Row(
                      children: [
                        _icon(context, wrap),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _label(wrap),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _title,
                  style: labelStyle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 2,
                child: _tile(context, PictureWrap.inline, inline: true),
              ),
            ],
          ),
          for (var row = 0; row < 2; row++)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Row(
                children: [
                  for (var column = 0; column < 3; column++) ...[
                    if (column != 0) const SizedBox(width: 5),
                    Expanded(
                      child: SizedBox(
                        height: 66,
                        child: _tile(context, _floating[row * 3 + column]),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _WrapDiagram extends CustomPainter {
  const _WrapDiagram(
    this.wrap, {
    required this.ink,
    required this.picture,
    required this.fill,
  });

  final PictureWrap wrap;
  final Color ink;
  final Color picture;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final textPaint = Paint()
      ..color = ink
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    void line(double y, [double left = 2, double right = 30]) =>
        canvas.drawLine(Offset(left, y), Offset(right, y), textPaint);

    final inline = wrap == PictureWrap.inline;
    final contour = wrap == PictureWrap.tight || wrap == PictureWrap.through;
    final rect = inline
        ? const Rect.fromLTRB(13, 9, 21, 17)
        : const Rect.fromLTRB(10, 5, 23, 19);
    final shape = Path();
    if (contour) {
      shape
        ..moveTo(16.5, 5)
        ..lineTo(23, 12)
        ..lineTo(16.5, 19)
        ..lineTo(10, 12)
        ..close();
      if (wrap == PictureWrap.through) {
        shape
          ..fillType = PathFillType.evenOdd
          ..addOval(const Rect.fromLTRB(14, 9.5, 19, 14.5));
      }
    } else {
      shape.addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(1.5)));
    }
    void drawPicture() {
      canvas.drawPath(shape, Paint()..color = fill);
      canvas.drawPath(
        shape,
        Paint()
          ..color = picture
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }

    if (wrap == PictureWrap.behind) drawPicture();
    for (final y in [2.5, 7.5, 12.5, 17.5, 22.0]) {
      final overlaps = y >= rect.top && y <= rect.bottom;
      if (!overlaps ||
          wrap == PictureWrap.behind ||
          wrap == PictureWrap.inFront) {
        line(y);
      } else if (wrap != PictureWrap.topAndBottom) {
        final indent = contour ? (y - 12).abs() * 0.8 : 0.0;
        line(y, 2, rect.left + indent - 2);
        line(y, rect.right - indent + 2, 30);
        if (wrap == PictureWrap.through && y == 12.5) line(y, 15, 18);
      }
    }
    if (wrap != PictureWrap.behind) drawPicture();
  }

  @override
  bool shouldRepaint(_WrapDiagram oldDelegate) =>
      oldDelegate.wrap != wrap ||
      oldDelegate.ink != ink ||
      oldDelegate.picture != picture ||
      oldDelegate.fill != fill;
}
