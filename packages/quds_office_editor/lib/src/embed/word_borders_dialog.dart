import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:quds_office_engine/quds_office_engine.dart';

import 'office_controller.dart';
import 'office_dialog_default_action.dart';

/// Colors for the ground of paragraphs, light enough for dark text.
const wordShadingColors = [
  (rgb: 'FFF2CC', en: 'Light yellow', de: 'Hellgelb', ar: 'أصفر فاتح'),
  (rgb: 'FBE4D5', en: 'Light orange', de: 'Hellorange', ar: 'برتقالي فاتح'),
  (rgb: 'FADBD8', en: 'Light red', de: 'Hellrot', ar: 'أحمر فاتح'),
  (rgb: 'E2EFD9', en: 'Light green', de: 'Hellgrün', ar: 'أخضر فاتح'),
  (rgb: 'DEEAF6', en: 'Light blue', de: 'Hellblau', ar: 'أزرق فاتح'),
  (rgb: 'E4DFEC', en: 'Light purple', de: 'Helllila', ar: 'بنفسجي فاتح'),
  (rgb: 'F2F2F2', en: 'Light gray', de: 'Hellgrau', ar: 'رمادي فاتح'),
  (rgb: 'D9D9D9', en: 'Gray', de: 'Grau', ar: 'رمادي'),
];

/// Colors for lines.
const wordBorderColors = [
  (rgb: '000000', en: 'Black', de: 'Schwarz', ar: 'أسود'),
  (rgb: '7F7F7F', en: 'Gray', de: 'Grau', ar: 'رمادي'),
  (rgb: '2E75B6', en: 'Blue', de: 'Blau', ar: 'أزرق'),
  (rgb: '1F3864', en: 'Dark blue', de: 'Dunkelblau', ar: 'أزرق داكن'),
  (rgb: '538135', en: 'Green', de: 'Grün', ar: 'أخضر'),
  (rgb: 'C00000', en: 'Red', de: 'Rot', ar: 'أحمر'),
  (rgb: 'C55A11', en: 'Orange', de: 'Orange', ar: 'برتقالي'),
  (rgb: '7030A0', en: 'Purple', de: 'Lila', ar: 'بنفسجي'),
];

/// The sides of a paragraph with their names and signs.
const wordBorderSides = [
  (
    side: WmlParagraphSide.top,
    icon: Icons.border_top,
    en: 'Above',
    de: 'Oben',
    ar: 'أعلى',
  ),
  (
    side: WmlParagraphSide.bottom,
    icon: Icons.border_bottom,
    en: 'Below',
    de: 'Unten',
    ar: 'أسفل',
  ),
  (
    side: WmlParagraphSide.left,
    icon: Icons.border_left,
    en: 'Left',
    de: 'Links',
    ar: 'يسار',
  ),
  (
    side: WmlParagraphSide.right,
    icon: Icons.border_right,
    en: 'Right',
    de: 'Rechts',
    ar: 'يمين',
  ),
  (
    side: WmlParagraphSide.between,
    icon: Icons.border_horizontal,
    en: 'Between',
    de: 'Dazwischen',
    ar: 'بينها',
  ),
];

/// Edit the lines and the ground of the selected paragraphs. [translate] gets
/// each label in English, German and Arabic.
Future<void> showWordBordersDialog(
  BuildContext context, {
  required WordEditorController controller,
  String Function(String en, String de, String ar)? translate,
}) async {
  final document = controller.document;
  final revision = controller.contentRevision;
  final range = controller.caret.normalizedRange;
  final current = controller.activeParagraphProperties;
  final result =
      await showDialog<({WmlParagraphBorders? borders, String? shade})>(
        context: context,
        builder: (context) => _BordersDialog(
          borders: current.borders,
          shade: current.shadingFill,
          look: controller.paragraphBorderLook,
          tr: translate ?? (en, _, _) => en,
        ),
      );
  if (!context.mounted ||
      result == null ||
      controller.isDisposed ||
      !identical(document, controller.document) ||
      revision != controller.contentRevision ||
      range != controller.caret.normalizedRange) {
    return;
  }
  final bordersChanged = result.borders != current.borders;
  final shadeChanged = result.shade != current.shadingFill;
  if (!bordersChanged && !shadeChanged) return;
  controller.applyParagraphFormat((properties) {
    if (bordersChanged) properties.borders = result.borders;
    if (shadeChanged) properties.shadingFill = result.shade;
  });
}

class _BordersDialog extends StatefulWidget {
  const _BordersDialog({
    required this.borders,
    required this.shade,
    required this.look,
    required this.tr,
  });

  final WmlParagraphBorders? borders;
  final String? shade;
  final WmlParagraphBorder look;
  final String Function(String en, String de, String ar) tr;

  @override
  State<_BordersDialog> createState() => _BordersDialogState();
}

class _BordersDialogState extends State<_BordersDialog> {
  late WmlParagraphBorders? _borders = widget.borders;
  late String? _shade = widget.shade;
  late WmlParagraphBorder _look = widget.look;

  /// The side that the look belongs to, or null for all that are shown.
  WmlParagraphSide? _edited;

  static const _widths = [.25, .5, .75, 1.0, 1.5, 2.25, 3.0, 4.5, 6.0];

  String _tr(String en, String de, String ar) => widget.tr(en, de, ar);

  String _points(double width) {
    final number = width == width.roundToDouble()
        ? '${width.round()}'
        : '$width';
    return _tr(
      '$number pt',
      '${number.replaceAll('.', ',')} pt',
      '$number نقطة',
    );
  }

  void _toggle(WmlParagraphSide side) => setState(() {
    final shown = WordParagraphBorders.lineOf(_borders, side) != null;
    _borders = WordParagraphBorders.withSides(_borders, [
      side,
    ], shown ? null : _look);
    if (shown && _edited == side) _edited = null;
  });

  void _change({String? style, double? width, String? color}) => setState(() {
    WmlParagraphBorder changed(WmlParagraphBorder line) => (
      style: style ?? line.style,
      width: width ?? line.width,
      color: color ?? line.color,
      space: line.space,
    );
    _look = changed(_look);
    for (final side in WmlParagraphSide.values) {
      if (_edited != null && side != _edited) continue;
      final line = WordParagraphBorders.lineOf(_borders, side);
      if (line == null) continue;
      _borders = WordParagraphBorders.withSides(_borders, [
        side,
      ], changed(line));
    }
  });

  void _edit(WmlParagraphSide? side) => setState(() {
    _edited = side;
    if (side != null) {
      _look = WordParagraphBorders.lineOf(_borders, side) ?? _look;
    }
  });

  @override
  Widget build(BuildContext context) {
    final styles = {
      'single': _tr('Line', 'Linie', 'خط'),
      'dashed': _tr('Dashed', 'Gestrichelt', 'متقطع'),
      'dotted': _tr('Dotted', 'Gepunktet', 'منقط'),
      'double': _tr('Double', 'Doppelt', 'مزدوج'),
      'triple': _tr('Triple', 'Dreifach', 'ثلاثي'),
    };
    final shown = [
      for (final side in wordBorderSides)
        if (WordParagraphBorders.lineOf(_borders, side.side) != null) side,
    ];
    void apply() => Navigator.pop(context, (borders: _borders, shade: _shade));
    return OfficeDialogDefaultAction(
      onApply: apply,
      child: AlertDialog(
        title: Text(
          _tr('Borders and shading', 'Rahmen und Schattierung', 'حدود وتظليل'),
        ),
        content: SizedBox(
          width: 440,
          height: math.min(460, MediaQuery.sizeOf(context).height * .66),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Container(
                  key: const ValueKey('word-borders-preview'),
                  height: 120,
                  color: Colors.white,
                  child: CustomPaint(
                    painter: _BordersPreview(borders: _borders, shade: _shade),
                  ),
                ),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final side in wordBorderSides)
                      IconButton(
                        key: ValueKey('word-borders-${side.side.name}'),
                        tooltip: _tr(side.en, side.de, side.ar),
                        isSelected: shown.contains(side),
                        style: IconButton.styleFrom(
                          backgroundColor: shown.contains(side)
                              ? Theme.of(context).colorScheme.secondaryContainer
                              : null,
                        ),
                        onPressed: () => _toggle(side.side),
                        icon: Icon(side.icon),
                      ),
                    IconButton(
                      key: const ValueKey('word-borders-box'),
                      tooltip: _tr('Box', 'Kasten', 'إطار'),
                      onPressed: () => setState(
                        () => _borders = WordParagraphBorders.withSides(
                          _borders,
                          WordParagraphBorders.around,
                          _look,
                        ),
                      ),
                      icon: const Icon(Icons.border_outer),
                    ),
                    IconButton(
                      key: const ValueKey('word-borders-none'),
                      tooltip: _tr('No border', 'Kein Rahmen', 'بلا حدود'),
                      onPressed: _borders == null
                          ? null
                          : () => setState(() {
                              _borders = null;
                              _edited = null;
                            }),
                      icon: const Icon(Icons.border_clear),
                    ),
                  ],
                ),
                if (shown.length > 1)
                  DropdownButtonFormField<WmlParagraphSide?>(
                    key: const ValueKey('word-borders-edited'),
                    initialValue: _edited,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: _tr('Change', 'Ändern', 'تغيير'),
                    ),
                    items: [
                      DropdownMenuItem(
                        child: Text(
                          _tr('All lines', 'Alle Linien', 'كل الخطوط'),
                        ),
                      ),
                      for (final side in shown)
                        DropdownMenuItem(
                          value: side.side,
                          child: Text(_tr(side.en, side.de, side.ar)),
                        ),
                    ],
                    onChanged: _edit,
                  ),
                Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(('word-borders-style', _look.style)),
                        initialValue: _look.style,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: _tr('Style', 'Art', 'النمط'),
                        ),
                        items: [
                          for (final MapEntry(:key, :value) in {
                            ...styles,
                            // One that only the file has.
                            if (!styles.containsKey(_look.style))
                              _look.style: _look.style,
                          }.entries)
                            DropdownMenuItem(value: key, child: Text(value)),
                        ],
                        onChanged: (style) => _change(style: style),
                      ),
                    ),
                    Expanded(
                      child: DropdownButtonFormField<double>(
                        key: ValueKey(('word-borders-width', _look.width)),
                        initialValue: _look.width,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: _tr('Width', 'Breite', 'العرض'),
                        ),
                        items: [
                          for (final width in {
                            ..._widths,
                            _look.width,
                          }.toList()..sort())
                            DropdownMenuItem(
                              value: width,
                              child: Text(_points(width)),
                            ),
                        ],
                        onChanged: (width) => _change(width: width),
                      ),
                    ),
                  ],
                ),
                _Swatches(
                  name: 'color',
                  title: _tr('Line color', 'Linienfarbe', 'لون الخط'),
                  colors: [
                    for (final color in wordBorderColors)
                      (color.rgb, _tr(color.en, color.de, color.ar)),
                  ],
                  selected: _look.color,
                  onSelected: (color) => _change(color: color),
                ),
                _Swatches(
                  name: 'shade',
                  title: _tr('Shading', 'Schattierung', 'تظليل'),
                  colors: [
                    (null, _tr('None', 'Keine', 'بلا')),
                    for (final color in wordShadingColors)
                      (color.rgb, _tr(color.en, color.de, color.ar)),
                  ],
                  selected: _shade,
                  onSelected: (color) => setState(() => _shade = color),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_tr('Cancel', 'Abbrechen', 'إلغاء')),
          ),
          FilledButton(
            key: const ValueKey('word-borders-apply'),
            autofocus: true,
            onPressed: apply,
            child: Text(_tr('Apply', 'Anwenden', 'تطبيق')),
          ),
        ],
      ),
    );
  }
}

class _Swatches extends StatelessWidget {
  const _Swatches({
    required this.name,
    required this.title,
    required this.colors,
    required this.selected,
    required this.onSelected,
  });

  final String name;
  final String title;
  final List<(String?, String)> colors;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.labelMedium),
        Wrap(
          children: [
            for (final (rgb, label) in [
              ...colors,
              // One that only the file has.
              if (!colors.any((color) => color.$1 == selected))
                (selected, '#$selected'),
            ])
              IconButton(
                key: ValueKey('word-borders-$name-${rgb ?? 'none'}'),
                tooltip: label,
                isSelected: rgb == selected,
                onPressed: () => onSelected(rgb),
                icon: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: rgb == null
                        ? Colors.white
                        : Color(
                            0xFF000000 | (int.tryParse(rgb, radix: 16) ?? 0),
                          ),
                    border: Border.all(
                      color: rgb == selected ? scheme.primary : scheme.outline,
                      width: rgb == selected ? 3 : 1,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: rgb == null
                      ? const Icon(Icons.close, size: 14, color: Colors.black54)
                      : null,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Two paragraphs, laid out as on a page, with bars for their text.
class _BordersPreview extends CustomPainter {
  _BordersPreview({required this.borders, required this.shade});

  final WmlParagraphBorders? borders;
  final String? shade;

  @override
  void paint(Canvas canvas, Size size) {
    Color color(String rgb) =>
        Color(0xFF000000 | (int.tryParse(rgb, radix: 16) ?? 0));
    final page = WordLayoutEngine(font: null)
        .layout(
          WmlDocument(
            sections: [
              WmlSection(
                pageSize: WmlPageSize(width: size.width, height: 400),
                margins: const WmlPageMargins(
                  top: 26,
                  bottom: 20,
                  left: 50,
                  right: 50,
                  header: 0,
                  footer: 0,
                ),
                blocks: [
                  for (var i = 0; i < 2; i++)
                    WmlParagraph(
                      properties: WmlParagraphProps(shadingFill: shade)
                        ..spacingAfter = 0
                        ..borders = borders,
                      inlines: [WmlRun(text: 'Text\nText')],
                    ),
                ],
              ),
            ],
          ),
        )
        .pages
        .first;
    final bounds = [
      for (final line in page.lines) ...[line.y, line.y + line.height],
    ];
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(
        0,
        (size.height - bounds.reduce(math.min) - bounds.reduce(math.max)) / 2,
      );
    for (final (index, frame) in page.frames.indexed) {
      if (frame.kind != LaidOutBoxKind.paragraphShade) continue;
      final box = page.frames.paragraphBoxAt(index);
      if (box.fill case final fill?) {
        canvas.drawRect(
          Rect.fromLTWH(box.x, box.y, box.width, box.height),
          Paint()..color = color(fill),
        );
      }
      for (final line in box.lines) {
        canvas.drawLine(
          Offset(line.x1, line.y1),
          Offset(line.x2, line.y2),
          Paint()
            ..color = color(line.color)
            ..strokeWidth = line.weight,
        );
      }
    }
    final ink = Paint()..color = const Color(0xFFBDBDBD);
    for (final (index, line) in page.lines.indexed) {
      canvas.drawRect(
        Rect.fromLTWH(
          50,
          line.y + line.height * .35,
          (size.width - 100) * (index.isEven ? 1 : .6),
          line.height * .35,
        ),
        ink,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BordersPreview old) =>
      old.borders != borders || old.shade != shade;
}
