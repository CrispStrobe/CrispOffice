import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quds_office_editor/quds_office_editor.dart' show PdfPageThumb;
import 'package:quds_office_engine/quds_office_engine.dart';

typedef StudioPdfRedactionExport =
    Future<bool> Function(
      List<PdfRedactRect> marks,
      bool Function() shouldContinue,
      ValueChanged<int> onPage,
    );

/// A localized export failure safe to display in the review dialog.
class StudioPdfRedactionReviewError implements Exception {
  const StudioPdfRedactionReviewError(this.message);

  final String message;
}

typedef _MarkEntry = ({int index, PdfRedactRect mark});
typedef _MarkChange = ({List<_MarkEntry> entries, bool add});

enum _MarkAction { redo, clearPage }

/// Reviews redactions against a fixed PDF snapshot.
///
/// Marks stay local to the dialog. A successful export closes the route with
/// `true`. A canceled or failed export keeps the review available for retry.
class StudioPdfRedactionDialog extends StatefulWidget {
  const StudioPdfRedactionDialog({
    super.key,
    required this.pageCount,
    required this.readPage,
    required this.t,
    required this.onExport,
    this.readPreview,
    this.file,
    this.initialPage = 0,
    this.initialMarks = const [],
    this.existingMarks = const [],
  }) : assert(pageCount > 0);

  final int pageCount;
  final FutureOr<PdfDisplayList> Function(int page) readPage;

  /// Native page pixels from the same PDF snapshot and crop as the export.
  final Future<Uint8List> Function(int page)? readPreview;

  /// Snapshot supplying logical page labels and localized page addresses.
  final PdfFile? file;
  final String Function(String en, String de, String ar) t;
  final StudioPdfRedactionExport onExport;
  final int initialPage;

  /// Editable marks, usually seeded from the current text selection.
  final List<PdfRedactRect> initialMarks;

  /// Marks carried by the source or otherwise enforced by the export host.
  /// They remain visible for review and are excluded from the editing callback.
  final List<PdfRedactRect> existingMarks;

  @override
  State<StudioPdfRedactionDialog> createState() =>
      _StudioPdfRedactionDialogState();
}

class _StudioPdfRedactionDialogState extends State<StudioPdfRedactionDialog> {
  static const _historyLimit = 100;
  late int _page = widget.initialPage.clamp(0, widget.pageCount - 1);
  PdfDisplayList? _preview;
  ui.Image? _raster;
  Future<void>? _previewTask;
  int _previewRequest = 0;
  bool _previewError = false;
  late final _pageField = TextEditingController(text: '${_page + 1}');
  late final _marks = List<PdfRedactRect>.of(widget.initialMarks);
  final _undo = <_MarkChange>[];
  final _redo = <_MarkChange>[];
  PdfRedactRect? _selected;
  bool _invalidPage = false;
  int _exportAttempt = 0;
  bool _confirming = false;
  bool _running = false;
  bool _stopping = false;
  int _completed = 0;
  String? _message;

  bool get _hasMarks => _marks.isNotEmpty || widget.existingMarks.isNotEmpty;

  Map<int, int> get _markedPages {
    final counts = <int, int>{};
    for (final mark in widget.existingMarks.followedBy(_marks)) {
      counts.update(mark.pageIndex, (count) => count + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  @override
  void initState() {
    super.initState();
    _loadPage(_page);
  }

  void _loadPage(int index) {
    _preview = null;
    _raster?.dispose();
    _raster = null;
    _previewError = false;
    final request = ++_previewRequest;
    _previewTask = _finishPreview(index, request, _previewTask);
  }

  Future<void> _finishPreview(
    int index,
    int request,
    Future<void>? previous,
  ) async {
    await previous;
    bool current() => mounted && request == _previewRequest;
    if (!current()) return;
    ui.Image? raster;
    try {
      final list = await widget.readPage(index);
      if (!current()) return;
      final readPreview = widget.readPreview;
      if (!_validPreview(
        list,
        index,
        requiresDisplayList: readPreview == null,
      )) {
        throw const FormatException('Invalid redaction preview geometry');
      }
      if (readPreview != null) {
        final bytes = await readPreview(index);
        if (!current()) return;
        final codec = await ui.instantiateImageCodec(bytes);
        try {
          if (!current()) return;
          raster = (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      }
      if (current()) {
        setState(() {
          _preview = list;
          _raster = raster;
        });
        raster = null;
      }
    } on Object {
      if (current()) setState(() => _previewError = true);
    } finally {
      raster?.dispose();
    }
  }

  @override
  void dispose() {
    _pageField.dispose();
    _raster?.dispose();
    super.dispose();
  }

  void _switchPage(int index) {
    if (index != _page) {
      _selected = null;
      _page = index;
      _loadPage(index);
    }
    _invalidPage = false;
    _pageField.text = '${index + 1}';
  }

  void _goTo(int index) {
    if (_running || index < 0 || index >= widget.pageCount) return;
    setState(() => _switchPage(index));
  }

  void _submitPage(String value) {
    final file = widget.file;
    final int? index;
    if (file == null) {
      final number = int.tryParse(value.trim());
      index = number == null ? null : number - 1;
    } else {
      final direct =
          file.resolvePageLabel(value, physical: true) ??
          file.resolveRelativePage(value, from: _page);
      final labels = direct == null
          ? file.matchingPageLabels(value).take(2).toList()
          : const <int>[];
      index = direct ?? labels.singleOrNull;
    }
    if (index == null || index < 0 || index >= widget.pageCount) {
      setState(() => _invalidPage = true);
      return;
    }
    _goTo(index);
  }

  void _stepMarked(int direction) {
    final pages = _markedPages.keys.toList()..sort();
    final index = direction > 0
        ? pages.where((page) => page > _page).firstOrNull
        : pages.reversed.where((page) => page < _page).firstOrNull;
    if (index != null) _goTo(index);
  }

  void _applyChange(_MarkChange change, {required bool forward}) {
    final add = change.add == forward;
    if (add) {
      for (final entry in change.entries) {
        _marks.insert(entry.index, entry.mark);
      }
    } else {
      for (final entry in change.entries.reversed) {
        _marks.removeAt(entry.index);
      }
    }
    final mark = change.entries.first.mark;
    _switchPage(mark.pageIndex);
    _selected = add && change.entries.length == 1 ? mark : null;
    _message = null;
  }

  void _edit(_MarkChange change) {
    if (_running) return;
    setState(() {
      _applyChange(change, forward: true);
      _undo.add(change);
      if (_undo.length > _historyLimit) _undo.removeAt(0);
      _redo.clear();
    });
  }

  void _add(PdfRect rect) {
    final mark = PdfRedactRect(pageIndex: _page, rect: rect);
    _edit((entries: [(index: _marks.length, mark: mark)], add: true));
  }

  void _remove(int index) =>
      _edit((entries: [(index: index, mark: _marks[index])], add: false));

  void _clearPage() {
    final entries = [
      for (final (index, mark) in _marks.indexed)
        if (mark.pageIndex == _page) (index: index, mark: mark),
    ];
    if (entries.isNotEmpty) _edit((entries: entries, add: false));
  }

  void _undoLast() {
    if (_running || _undo.isEmpty) return;
    setState(() {
      final change = _undo.removeLast();
      _applyChange(change, forward: false);
      _redo.add(change);
    });
  }

  void _redoLast() {
    if (_running || _redo.isEmpty) return;
    setState(() {
      final change = _redo.removeLast();
      _applyChange(change, forward: true);
      _undo.add(change);
    });
  }

  Future<void> _export() async {
    if (_confirming || _running || !_hasMarks || _preview == null) return;
    final t = widget.t;
    _confirming = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(
          t(
            'Export redacted copy?',
            'Geschwärzte Kopie exportieren?',
            'تصدير نسخة محجوبة؟',
          ),
        ),
        content: Text(
          t(
            'The copy contains page images with the marked regions blacked out. Searchable text, links, forms, and document metadata are omitted.',
            'Die Kopie enthält Seitenbilder mit geschwärzten Bereichen. Durchsuchbarer Text, Links, Formulare und Dokumentmetadaten entfallen.',
            'تحتوي النسخة على صور للصفحات بعد حجب المواضع المحددة بالأسود. يُستبعد النص القابل للبحث والروابط والنماذج والبيانات الوصفية للمستند.',
          ),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: Text(t('Back', 'Zurück', 'رجوع')),
          ),
          FilledButton(
            key: const ValueKey('pdf-redaction-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('Export copy', 'Kopie exportieren', 'تصدير النسخة')),
          ),
        ],
      ),
    );
    _confirming = false;
    if (!mounted || confirmed != true) return;

    final attempt = ++_exportAttempt;
    bool active() => mounted && _running && attempt == _exportAttempt;

    setState(() {
      _running = true;
      _stopping = false;
      _completed = 0;
      _message = null;
    });
    try {
      final saved = await widget.onExport(
        List<PdfRedactRect>.unmodifiable(_marks),
        () => active() && !_stopping,
        (completed) {
          final bounded = completed.clamp(0, widget.pageCount);
          if (active() && !_stopping && bounded > _completed) {
            setState(() => _completed = bounded);
          }
        },
      );
      if (!mounted) return;
      if (saved && !_stopping) {
        Navigator.of(context).pop(true);
        return;
      }
      if (_stopping) {
        _message = t('Export stopped.', 'Export gestoppt.', 'توقف التصدير.');
      }
    } on StudioPdfRedactionReviewError catch (error) {
      if (!mounted) return;
      _message = _stopping
          ? t('Export stopped.', 'Export gestoppt.', 'توقف التصدير.')
          : error.message;
    } on Object {
      if (!mounted) return;
      _message = _stopping
          ? t('Export stopped.', 'Export gestoppt.', 'توقف التصدير.')
          : t(
              'Could not export the redacted copy.',
              'Die geschwärzte Kopie konnte nicht exportiert werden.',
              'تعذّر تصدير النسخة المحجوبة.',
            );
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Widget _navigation(BuildContext context) {
    final t = widget.t;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final counts = _markedPages;
    final markedPages = counts.keys.toList()..sort();
    return Row(
      children: [
        IconButton(
          key: const ValueKey('pdf-redaction-previous-page'),
          tooltip: t('Previous page', 'Vorherige Seite', 'الصفحة السابقة'),
          onPressed: _running || _page == 0 ? null : () => _goTo(_page - 1),
          icon: Icon(rtl ? Icons.chevron_right : Icons.chevron_left),
        ),
        SizedBox(
          width: 82,
          child: TextField(
            key: const ValueKey('pdf-redaction-page-field'),
            controller: _pageField,
            enabled: !_running,
            decoration: InputDecoration(
              labelText: t('Page', 'Seite', 'صفحة'),
              suffixIcon: _invalidPage
                  ? Tooltip(
                      message: t(
                        'Page not found',
                        'Seite nicht gefunden',
                        'لم يُعثر على الصفحة',
                      ),
                      child: const Icon(Icons.error_outline, size: 16),
                    )
                  : null,
              suffixIconConstraints: const BoxConstraints(minWidth: 22),
              isDense: true,
            ),
            keyboardType: widget.file == null
                ? TextInputType.number
                : TextInputType.text,
            onChanged: (_) {
              if (_invalidPage) setState(() => _invalidPage = false);
            },
            textInputAction: TextInputAction.go,
            onSubmitted: _submitPage,
          ),
        ),
        Flexible(child: Text(' / ${widget.pageCount}', maxLines: 1)),
        IconButton(
          key: const ValueKey('pdf-redaction-next-page'),
          tooltip: t('Next page', 'Nächste Seite', 'الصفحة التالية'),
          onPressed: _running || _page + 1 == widget.pageCount
              ? null
              : () => _goTo(_page + 1),
          icon: Icon(rtl ? Icons.chevron_left : Icons.chevron_right),
        ),
        const Spacer(),
        PopupMenuButton<int>(
          tooltip: t('Marked pages', 'Markierte Seiten', 'الصفحات المحددة'),
          enabled: !_running && markedPages.isNotEmpty,
          icon: const Icon(Icons.bookmarks_outlined),
          onSelected: _goTo,
          itemBuilder: (context) => [
            for (final page in markedPages)
              PopupMenuItem(
                value: page,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _markedPageLabel(page),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('${counts[page]}'),
                  ],
                ),
              ),
          ],
        ),
        IconButton(
          key: const ValueKey('pdf-redaction-undo'),
          tooltip: t(
            'Undo last mark change',
            'Letzte Markierungsänderung rückgängig machen',
            'تراجع عن آخر تغيير في التحديد',
          ),
          onPressed: _running || _undo.isEmpty ? null : _undoLast,
          icon: const Icon(Icons.undo),
        ),
      ],
    );
  }

  String _markedPageLabel(int page) {
    final number = '${page + 1}';
    final label = widget.file?.pageAt(page).label;
    final location = label == null || label.isEmpty || label == number
        ? number
        : '$label ($number)';
    return widget.t('Page $location', 'Seite $location', 'صفحة $location');
  }

  Widget _marksPanel(BuildContext context) {
    final t = widget.t;
    final existing = widget.existingMarks
        .where((mark) => mark.pageIndex == _page)
        .length;
    final indices = [
      for (final (index, mark) in _marks.indexed)
        if (mark.pageIndex == _page) index,
    ];
    final count = _marks.length + widget.existingMarks.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  t(
                    'Marks in document ($count)',
                    'Markierungen im Dokument ($count)',
                    'التحديدات في المستند ($count)',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              if (_redo.isNotEmpty || indices.isNotEmpty)
                PopupMenuButton<_MarkAction>(
                  tooltip: t(
                    'Mark actions',
                    'Markierungsaktionen',
                    'إجراءات التحديد',
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 190),
                  iconSize: 18,
                  enabled: !_running,
                  onSelected: (action) => switch (action) {
                    _MarkAction.redo => _redoLast(),
                    _MarkAction.clearPage => _clearPage(),
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: _MarkAction.redo,
                      enabled: _redo.isNotEmpty,
                      child: Text(t('Redo', 'Wiederholen', 'إعادة')),
                    ),
                    PopupMenuItem(
                      value: _MarkAction.clearPage,
                      enabled: indices.isNotEmpty,
                      child: Text(
                        t(
                          'Clear editable marks on page',
                          'Bearbeitbare Markierungen auf der Seite löschen',
                          'مسح التحديدات القابلة للتعديل على الصفحة',
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            key: PageStorageKey('pdf-redaction-list-$_page'),
            itemCount: indices.length + (existing > 0 ? 1 : 0),
            itemBuilder: (context, row) {
              if (existing > 0 && row == 0) {
                return ListTile(
                  dense: true,
                  leading: const Icon(Icons.lock_outline),
                  title: Text(
                    t(
                      'Source marks ($existing)',
                      'Markierungen der Quelle ($existing)',
                      'تحديدات المصدر ($existing)',
                    ),
                  ),
                );
              }
              final index = indices[row - (existing > 0 ? 1 : 0)];
              return ListTile(
                key: ValueKey('pdf-redaction-mark-$index'),
                dense: true,
                selected: identical(_marks[index], _selected),
                onTap: _running
                    ? null
                    : () => setState(() => _selected = _marks[index]),
                leading: const Icon(Icons.rectangle_outlined),
                title: Text(
                  t(
                    'Mark ${index + 1}',
                    'Markierung ${index + 1}',
                    'تحديد ${index + 1}',
                  ),
                ),
                trailing: IconButton(
                  key: ValueKey('pdf-redaction-remove-$index'),
                  tooltip: t(
                    'Remove mark ${index + 1}',
                    'Markierung ${index + 1} entfernen',
                    'إزالة التحديد ${index + 1}',
                  ),
                  onPressed: _running ? null : () => _remove(index),
                  icon: const Icon(Icons.close),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _pagePreview(BuildContext context) {
    final t = widget.t;
    final list = _preview;
    if (_previewError) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              t(
                'Preview unavailable.',
                'Vorschau nicht verfügbar.',
                'المعاينة غير متاحة.',
              ),
            ),
            TextButton(
              onPressed: _running
                  ? null
                  : () => setState(() => _loadPage(_page)),
              child: Text(t('Retry', 'Erneut versuchen', 'حاول مجددًا')),
            ),
          ],
        ),
      );
    }
    if (list == null) return const Center(child: CircularProgressIndicator());
    return _MarkablePage(
      key: ValueKey(_page),
      list: list,
      raster: _raster,
      marks: [
        for (final mark in _marks)
          if (mark.pageIndex == _page) mark.rect,
      ],
      existingMarks: [
        for (final mark in widget.existingMarks)
          if (mark.pageIndex == _page) mark.rect,
      ],
      selected: _selected?.rect,
      onMark: _running ? null : _add,
    );
  }

  bool _validPreview(
    PdfDisplayList list,
    int index, {
    required bool requiresDisplayList,
  }) {
    final page = list.page;
    return (!requiresDisplayList || !list.failed) &&
        page.index == index &&
        page.width.isFinite &&
        page.height.isFinite &&
        page.width > 0 &&
        page.height > 0 &&
        const {0, 90, 180, 270}.contains(page.rotate);
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.pageUp, alt: true): () =>
          _stepMarked(-1),
      const SingleActivator(LogicalKeyboardKey.pageDown, alt: true): () =>
          _stepMarked(1),
    },
    child: Focus(autofocus: true, child: _buildDialog(context)),
  );

  Widget _buildDialog(BuildContext context) {
    final t = widget.t;
    return PopScope(
      canPop: !_running,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: SizedBox(
          width: 900,
          height: 680,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  t('Redact PDF', 'PDF schwärzen', 'حجب محتوى PDF'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(
                  t(
                    'Drag to mark an area.',
                    'Ziehen Sie, um einen Bereich zu markieren.',
                    'اسحب لتحديد منطقة.',
                  ),
                ),
                if (widget.readPreview != null)
                  Text(
                    t(
                      'Page previews omit comments and form appearances.',
                      'Die Vorschau lässt Kommentare und sichtbare Formularinhalte aus.',
                      'تستبعد معاينة الصفحات التعليقات ومظاهر النماذج.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                _navigation(context),
                const SizedBox(height: 8),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final preview = ColoredBox(
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        child: _pagePreview(context),
                      );
                      final marks = _marksPanel(context);
                      if (constraints.maxWidth >= 600) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: preview),
                            const SizedBox(width: 8),
                            SizedBox(width: 220, child: marks),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: preview),
                          SizedBox(
                            height: math.min(120, constraints.maxHeight * .42),
                            child: marks,
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (_running) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: _completed / widget.pageCount),
                  Text(
                    _stopping
                        ? t('Stopping…', 'Wird gestoppt…', 'جارٍ الإيقاف…')
                        : t(
                            'Pages processed $_completed / ${widget.pageCount}',
                            'Verarbeitete Seiten $_completed / ${widget.pageCount}',
                            'الصفحات المعالجة $_completed / ${widget.pageCount}',
                          ),
                  ),
                ],
                if (_message case final message?)
                  Semantics(liveRegion: true, child: Text(message)),
                const SizedBox(height: 8),
                OverflowBar(
                  alignment: MainAxisAlignment.end,
                  spacing: 8,
                  children: [
                    if (_running)
                      TextButton(
                        key: const ValueKey('pdf-redaction-stop'),
                        onPressed: _stopping
                            ? null
                            : () => setState(() => _stopping = true),
                        child: Text(t('Stop', 'Stoppen', 'إيقاف')),
                      )
                    else
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: Text(t('Cancel', 'Abbrechen', 'إلغاء')),
                      ),
                    FilledButton(
                      key: const ValueKey('pdf-redaction-export'),
                      onPressed: _running || !_hasMarks || _preview == null
                          ? null
                          : _export,
                      child: Text(
                        t(
                          'Export redacted copy…',
                          'Geschwärzte Kopie exportieren…',
                          'تصدير نسخة محجوبة…',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MarkablePage extends StatefulWidget {
  const _MarkablePage({
    super.key,
    required this.list,
    this.raster,
    required this.marks,
    required this.existingMarks,
    required this.selected,
    required this.onMark,
  });

  final PdfDisplayList list;
  final ui.Image? raster;
  final List<PdfRect> marks;
  final List<PdfRect> existingMarks;
  final PdfRect? selected;
  final ValueChanged<PdfRect>? onMark;

  @override
  State<_MarkablePage> createState() => _MarkablePageState();
}

class _MarkablePageState extends State<_MarkablePage> {
  Offset? _start;
  Offset? _end;
  double? _dragScale;

  Offset _bound(Offset position, Size size) => Offset(
    position.dx.clamp(0, size.width),
    position.dy.clamp(0, size.height),
  );

  Rect? _project(PdfRect rect, double scale, Size size) {
    final page = widget.list.page;
    final first = PdfPageView.toView(page, rect.x, rect.y);
    final last = PdfPageView.toView(
      page,
      rect.x + rect.width,
      rect.y + rect.height,
    );
    final result = Rect.fromPoints(
      Offset(first.x, first.y) * scale,
      Offset(last.x, last.y) * scale,
    ).intersect(Offset.zero & size);
    return result.isFinite && !result.isEmpty ? result : null;
  }

  void _finish(double scale) {
    final start = _start;
    final end = _end;
    final dragScale = _dragScale;
    _clear();
    if (start == null || end == null || dragScale != scale) return;
    final page = widget.list.page;
    final first = PdfPageView.fromView(
      page,
      start.dx / scale,
      start.dy / scale,
    );
    final last = PdfPageView.fromView(page, end.dx / scale, end.dy / scale);
    // Clamp after scaling as well to eliminate floating-point drift at CropBox edges.
    Offset inCrop(({double x, double y}) point) => Offset(
      point.x.clamp(0, page.cropBox.width),
      point.y.clamp(0, page.cropBox.height),
    );
    final rect = Rect.fromPoints(inCrop(first), inCrop(last));
    if (rect.width < 1 || rect.height < 1) return;
    widget.onMark?.call(
      PdfRect(
        x: rect.left,
        y: rect.top,
        width: rect.width,
        height: rect.height,
      ),
    );
  }

  void _clear() => setState(() {
    _start = null;
    _end = null;
    _dragScale = null;
  });

  @override
  Widget build(BuildContext context) {
    final page = widget.list.page;
    final raster = widget.raster;
    final theme = Theme.of(context);
    final enabled = widget.onMark != null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = math.min(
          constraints.maxWidth / page.width,
          constraints.maxHeight / page.height,
        );
        if (!scale.isFinite || scale <= 0) return const SizedBox.shrink();
        final size = Size(page.width * scale, page.height * scale);
        final start = _start;
        final end = _end;
        return Center(
          child: SizedBox.fromSize(
            size: size,
            child: MouseRegion(
              cursor: enabled ? SystemMouseCursors.precise : MouseCursor.defer,
              child: GestureDetector(
                key: const ValueKey('pdf-redaction-preview'),
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                onPanStart: enabled
                    ? (details) => setState(() {
                        _start = _bound(details.localPosition, size);
                        _end = _start;
                        _dragScale = scale;
                      })
                    : null,
                onPanUpdate: enabled
                    ? (details) => setState(
                        () => _end = _bound(details.localPosition, size),
                      )
                    : null,
                onPanEnd: enabled ? (_) => _finish(scale) : null,
                onPanCancel: enabled ? _clear : null,
                child: Stack(
                  fit: StackFit.expand,
                  clipBehavior: Clip.hardEdge,
                  children: [
                    RepaintBoundary(
                      child: raster != null
                          ? RawImage(image: raster, fit: BoxFit.fill)
                          : PdfPageThumb(list: widget.list),
                    ),
                    // The native preview already burns imported regions.
                    // An annotation's Rect can surround several smaller quads.
                    if (raster == null)
                      for (final rect in widget.existingMarks)
                        if (_project(rect, scale, size) case final projected?)
                          _overlay(
                            projected,
                            Colors.black,
                            const Color(0xFF888888),
                          ),
                    for (final rect in widget.marks)
                      if (_project(rect, scale, size) case final projected?)
                        _overlay(
                          projected,
                          Colors.black,
                          theme.colorScheme.primary,
                        ),
                    if (widget.selected case final selected?)
                      if (_project(selected, scale, size) case final projected?)
                        _overlay(
                          projected,
                          Colors.transparent,
                          theme.colorScheme.primary,
                          stroke: 3,
                        ),
                    if (start != null && end != null)
                      _overlay(
                        Rect.fromPoints(start, end),
                        Colors.black54,
                        theme.colorScheme.primary,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _overlay(Rect rect, Color fill, Color border, {double stroke = 1}) =>
      Positioned.fromRect(
        rect: rect,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              border: Border.all(color: border, width: stroke),
            ),
          ),
        ),
      );
}
