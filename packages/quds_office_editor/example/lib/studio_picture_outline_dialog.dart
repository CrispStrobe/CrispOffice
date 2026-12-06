import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

import 'studio_strings.dart';

const _extent = PictureWrapOutline.extent;
const _rectangle = <PictureWrapPoint>[
  (x: 0, y: 0),
  (x: _extent, y: 0),
  (x: _extent, y: _extent),
  (x: 0, y: _extent),
];

Future<List<PictureWrapPoint>?> showStudioPictureOutlineDialog(
  BuildContext context,
  OfficeVisual picture,
  StudioLanguage language,
) => showDialog<List<PictureWrapPoint>>(
  context: context,
  builder: (_) => _PictureOutlineDialog(picture: picture, language: language),
);

class _PictureOutlineDialog extends StatefulWidget {
  const _PictureOutlineDialog({required this.picture, required this.language});

  final OfficeVisual picture;
  final StudioLanguage language;

  @override
  State<_PictureOutlineDialog> createState() => _PictureOutlineDialogState();
}

class _PictureOutlineDialogState extends State<_PictureOutlineDialog> {
  final _images = VisualImageCache();
  final _focus = FocusNode();
  late final _original = _initialPoints();
  late List<PictureWrapPoint> _framingPoints = _original;
  late List<PictureWrapPoint> _points = [..._original];
  late PictureWrapOutline? _valid = PictureWrapOutline.manual(_points);
  int _selected = 0;
  bool _dragging = false;

  List<PictureWrapPoint> _initialPoints() {
    final stored = widget.picture.picture.wrapOutline?.points;
    if (stored == null || stored.length < 3) return _rectangle;
    return stored.first == stored.last
        ? stored.sublist(0, stored.length - 1)
        : stored;
  }

  String _text(String en, String de, String ar) => switch (widget.language) {
    StudioLanguage.en => en,
    StudioLanguage.de => de,
    StudioLanguage.ar => ar,
  };

  @override
  void dispose() {
    _images.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _edit(void Function() change) {
    setState(() {
      change();
      _valid = PictureWrapOutline.manual(_points);
    });
  }

  bool get _changed => !listEquals(_original, _points);

  void _apply() {
    if (_changed && _valid != null) {
      Navigator.pop(context, _valid!.points);
    }
  }

  void _select(int delta) {
    setState(() => _selected = (_selected + delta) % _points.length);
    _focus.requestFocus();
  }

  void _insert(int after, PictureWrapPoint point) {
    if (_points.length >= PictureWrapOutline.maxEditableVertices ||
        _points.contains(point)) {
      return;
    }
    _edit(() {
      _selected = after + 1;
      _points.insert(_selected, point);
    });
    _focus.requestFocus();
  }

  void _insertOnEdge(int after, double ratio) {
    final a = _points[after];
    final b = _points[(after + 1) % _points.length];
    final subdivisions = (b.x - a.x).abs().gcd((b.y - a.y).abs());
    if (subdivisions > 1) {
      final step = (ratio * subdivisions).round().clamp(1, subdivisions - 1);
      _insert(after, (
        x: a.x + (b.x - a.x) ~/ subdivisions * step,
        y: a.y + (b.y - a.y) ~/ subdivisions * step,
      ));
    } else {
      _insert(after, (
        x: (a.x + (b.x - a.x) * ratio).round(),
        y: (a.y + (b.y - a.y) * ratio).round(),
      ));
    }
  }

  void _removePoint() {
    if (_points.length <= 3) return;
    _edit(() {
      _points.removeAt(_selected);
      _selected = math.min(_selected, _points.length - 1);
    });
    _focus.requestFocus();
  }

  void _reset() {
    _edit(() {
      _points = [..._rectangle];
      _framingPoints = _rectangle;
      _selected = 0;
    });
    _focus.requestFocus();
  }

  void _move(Offset delta, _OutlineViewport view) {
    final point = view.fromScreen(view.toScreen(_points[_selected]) + delta);
    if (point == _points[_selected]) return;
    _edit(() => _points[_selected] = point);
  }

  int? _pickPoint(Offset position, _OutlineViewport view) {
    int? nearest;
    var limit = 14.0 * 14;
    for (final (index, point) in _points.indexed) {
      final distance = (view.toScreen(point) - position).distanceSquared;
      if (distance < limit) {
        nearest = index;
        limit = distance;
      }
    }
    return nearest;
  }

  void _tap(Offset position, _OutlineViewport view) {
    _focus.requestFocus();
    final picked = _pickPoint(position, view);
    if (picked != null) {
      setState(() => _selected = picked);
      return;
    }
    var edge = -1;
    var ratio = 0.0;
    var best = 12.0 * 12;
    for (var index = 0; index < _points.length; index++) {
      final start = view.toScreen(_points[index]);
      final end = view.toScreen(_points[(index + 1) % _points.length]);
      final line = end - start;
      if (line.distanceSquared == 0) continue;
      final delta = position - start;
      final t =
          ((delta.dx * line.dx + delta.dy * line.dy) / line.distanceSquared)
              .clamp(0.0, 1.0);
      final distance = (delta - line * t).distanceSquared;
      if (distance < best) {
        best = distance;
        edge = index;
        ratio = t;
      }
    }
    if (edge >= 0) _insertOnEdge(edge, ratio);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final current = _selected + 1;
    final count = _points.length;
    return OfficeDialogDefaultAction(
      onApply: _changed && _valid != null ? _apply : null,
      child: AlertDialog(
        title: Text(
          _text(
            'Edit wrap outline',
            'Umbruchkontur bearbeiten',
            'تحرير حدود الالتفاف',
          ),
        ),
        content: SizedBox(
          width: 440,
          height: math.min(310, MediaQuery.sizeOf(context).height * .5),
          child: Column(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final view = _OutlineViewport(
                      constraints.biggest,
                      widget.picture,
                      _framingPoints,
                    );
                    return CallbackShortcuts(
                      bindings: {
                        for (final (key, delta) in [
                          (LogicalKeyboardKey.arrowLeft, const Offset(-1, 0)),
                          (LogicalKeyboardKey.arrowRight, const Offset(1, 0)),
                          (LogicalKeyboardKey.arrowUp, const Offset(0, -1)),
                          (LogicalKeyboardKey.arrowDown, const Offset(0, 1)),
                        ]) ...{
                          SingleActivator(key): () => _move(delta, view),
                          SingleActivator(key, shift: true): () =>
                              _move(delta * 8, view),
                        },
                        const SingleActivator(LogicalKeyboardKey.delete):
                            _removePoint,
                        const SingleActivator(LogicalKeyboardKey.backspace):
                            _removePoint,
                      },
                      child: Focus(
                        autofocus: true,
                        focusNode: _focus,
                        child: Semantics(
                          label: _text(
                            'Wrap outline',
                            'Umbruchkontur',
                            'حدود الالتفاف',
                          ),
                          value: '$current / $count',
                          child: GestureDetector(
                            key: const ValueKey('studio-wrap-outline-canvas'),
                            behavior: HitTestBehavior.opaque,
                            onTapUp: (details) =>
                                _tap(details.localPosition, view),
                            onPanDown: (details) {
                              final index = _pickPoint(
                                details.localPosition,
                                view,
                              );
                              _dragging = index != null;
                              if (index != null) {
                                _focus.requestFocus();
                                setState(() => _selected = index);
                              }
                            },
                            onPanUpdate: (details) {
                              if (_dragging) _move(details.delta, view);
                            },
                            onPanEnd: (_) => _dragging = false,
                            onPanCancel: () => _dragging = false,
                            child: CustomPaint(
                              painter: _OutlinePainter(
                                view: view,
                                points: List.of(_points),
                                selected: _selected,
                                picture: widget.picture,
                                images: _images,
                                onReady: () {
                                  if (mounted) setState(() {});
                                },
                                accent: _valid == null
                                    ? colors.error
                                    : colors.primary,
                                background: colors.surfaceContainerHigh,
                                handle: colors.surface,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  IconButton(
                    tooltip: _text(
                      'Previous point',
                      'Vorheriger Punkt',
                      'النقطة السابقة',
                    ),
                    onPressed: () => _select(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text('$current / $count'),
                  IconButton(
                    tooltip: _text(
                      'Next point',
                      'Nächster Punkt',
                      'النقطة التالية',
                    ),
                    onPressed: () => _select(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                  IconButton(
                    tooltip: _text(
                      'Add point',
                      'Punkt hinzufügen',
                      'إضافة نقطة',
                    ),
                    onPressed: count < PictureWrapOutline.maxEditableVertices
                        ? () => _insertOnEdge(_selected, .5)
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                  IconButton(
                    tooltip: _text(
                      'Remove point',
                      'Punkt entfernen',
                      'حذف نقطة',
                    ),
                    onPressed: count > 3 ? _removePoint : null,
                    icon: const Icon(Icons.remove),
                  ),
                  IconButton(
                    tooltip: _text(
                      'Reset to rectangle',
                      'Auf Rechteck zurücksetzen',
                      'إعادة إلى مستطيل',
                    ),
                    onPressed: _reset,
                    icon: const Icon(Icons.restart_alt),
                  ),
                ],
              ),
              Text(
                _valid == null
                    ? _text(
                        'Use one outline with no crossing edges.',
                        'Eine Kontur ohne kreuzende Kanten verwenden.',
                        'استخدم حدودًا واحدة دون تقاطع الأضلاع.',
                      )
                    : _text(
                        'Drag a point or click an edge to add one.',
                        'Punkt ziehen oder per Klick auf eine Kante hinzufügen.',
                        'اسحب نقطة أو انقر فوق ضلع لإضافة نقطة.',
                      ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: _valid == null
                      ? colors.error
                      : colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_text('Cancel', 'Abbrechen', 'إلغاء')),
          ),
          FilledButton(
            onPressed: _changed && _valid != null ? _apply : null,
            child: Text(_text('Apply', 'Übernehmen', 'تطبيق')),
          ),
        ],
      ),
    );
  }
}

class _OutlineViewport {
  _OutlineViewport(
    Size size,
    OfficeVisual picture,
    List<PictureWrapPoint> original,
  ) : _aspect = (picture.width / picture.height).clamp(.05, 20.0),
      _radians = picture.picture.rotationDeg.abs() > .05
          ? picture.picture.rotationDeg * math.pi / 180
          : 0,
      _flipX = picture.picture.flipH ? -1 : 1,
      _flipY = picture.picture.flipV ? -1 : 1 {
    final corners = [..._rectangle, ...original].map(_project).toList();
    var bounds = Rect.fromPoints(corners.first, corners.first);
    for (final corner in corners.skip(1)) {
      bounds = bounds.expandToInclude(Rect.fromPoints(corner, corner));
    }
    final inset = math.min(24.0, size.shortestSide * .1);
    _scale = math.min(
      (size.width - 2 * inset) / bounds.width,
      (size.height - 2 * inset) / bounds.height,
    );
    _origin = size.center(Offset.zero) - bounds.center * _scale;
    pictureRect = Rect.fromCenter(
      center: _origin,
      width: _aspect * _scale,
      height: _scale,
    );
  }

  final double _aspect;
  final double _radians;
  final int _flipX;
  final int _flipY;
  late final _cos = math.cos(_radians);
  late final _sin = math.sin(_radians);
  late final double _scale;
  late final Offset _origin;
  late final Rect pictureRect;

  Offset _project(PictureWrapPoint point) {
    final x = (point.x / _extent - .5) * _aspect * _flipX;
    final y = (point.y / _extent - .5) * _flipY;
    return Offset(x * _cos - y * _sin, x * _sin + y * _cos);
  }

  Offset toScreen(PictureWrapPoint point) => _origin + _project(point) * _scale;

  PictureWrapPoint fromScreen(Offset position) {
    final p = (position - _origin) / _scale;
    final x = (p.dx * _cos + p.dy * _sin) * _flipX / _aspect;
    final y = (-p.dx * _sin + p.dy * _cos) * _flipY;
    const limit = PictureWrapOutline.maxEditableCoordinate;
    return (
      x: ((x + .5) * _extent).clamp(-limit, limit).round(),
      y: ((y + .5) * _extent).clamp(-limit, limit).round(),
    );
  }
}

class _OutlinePainter extends CustomPainter {
  const _OutlinePainter({
    required this.view,
    required this.points,
    required this.selected,
    required this.picture,
    required this.images,
    required this.onReady,
    required this.accent,
    required this.background,
    required this.handle,
  });

  final _OutlineViewport view;
  final List<PictureWrapPoint> points;
  final int selected;
  final OfficeVisual picture;
  final VisualImageCache images;
  final VoidCallback onReady;
  final Color accent;
  final Color background;
  final Color handle;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(bounds, Paint()..color = background);
    canvas.save();
    canvas.clipRect(bounds);
    PaintOfficeVisual.paint(
      canvas,
      view.pictureRect,
      picture,
      fontFamily: 'sans-serif',
      images: images,
      onImageReady: onReady,
    );
    final vertices = points.map(view.toScreen).toList();
    final first = vertices.first;
    final contour = Path()..moveTo(first.dx, first.dy);
    for (final point in vertices.skip(1)) {
      contour.lineTo(point.dx, point.dy);
    }
    contour.close();
    canvas.drawPath(
      contour,
      Paint()
        ..color = handle
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
    final stroke = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawPath(contour, stroke);
    for (final (index, point) in vertices.indexed) {
      final radius = index == selected ? 6.0 : 4.0;
      canvas.drawCircle(
        point,
        radius,
        Paint()..color = index == selected ? accent : handle,
      );
      canvas.drawCircle(point, radius, stroke);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OutlinePainter oldDelegate) => true;
}
