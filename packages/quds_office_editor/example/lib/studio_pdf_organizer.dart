import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data' show BytesBuilder;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quds_office_editor/quds_office_editor.dart' show PdfPageThumb;
import 'package:quds_office_engine/pdf_file.dart';

part 'studio_pdf_organizer_previews.dart';

enum _GroupOrder { first, last, reverse }

enum _ImportIssue { unreadable, tooLarge, pageLimit, unsupported }

class _ImportError implements Exception {
  const _ImportError(this.issue);
  final _ImportIssue issue;
}

/// A source file plus the position and clockwise rotation of a page within it.
/// A negative source index represents an A4 blank page.
typedef PdfPageOrganizerPlacement = ({
  int sourceIndex,
  int pageIndex,
  int rotation,
});

/// Input for the page-copy writer. Contains no widgets or file handles.
class PdfPageOrganizerPlan {
  PdfPageOrganizerPlan({
    required List<Uint8List> sources,
    required List<String> sourcePaths,
    required List<PdfPageOrganizerPlacement> pages,
    required this.extract,
  }) : sources = List.unmodifiable(sources),
       sourcePaths = List.unmodifiable(sourcePaths),
       pages = List.unmodifiable(pages);

  final List<Uint8List> sources;
  final List<String> sourcePaths;
  final List<PdfPageOrganizerPlacement> pages;
  final bool extract;

  /// Runs the PDF copy operation. Call from a worker isolate for large inputs.
  Uint8List buildPdf() {
    final files = <int, PdfFile>{};
    PdfFile source(int index) =>
        files.putIfAbsent(index, () => PdfFile.open(sources[index]));
    return PdfToolbox.organize([
      for (final page in pages)
        if (page.sourceIndex < 0)
          PdfOrganizedPage.blank(rotation: page.rotation)
        else
          PdfOrganizedPage(
            source(page.sourceIndex),
            page.pageIndex,
            rotation: page.rotation,
          ),
    ], propertiesFrom: source(0));
  }
}

class PdfPageOrganizerDialog extends StatefulWidget {
  const PdfPageOrganizerDialog({
    super.key,
    required this.file,
    required this.bytes,
    required this.name,
    required this.locale,
    this.initialPage = 0,
    this.previews,
    this.onSave,
  });

  final PdfFile file;
  final Uint8List bytes;
  final String name;
  final Locale locale;
  final int initialPage;

  /// Reuses already interpreted pages from the editor when available.
  final List<PdfDisplayList>? previews;

  /// Returns true to close after saving. False leaves the plan open for retry.
  /// A [FormatException] message is presented inline.
  final Future<bool> Function(PdfPageOrganizerPlan plan)? onSave;

  @override
  State<PdfPageOrganizerDialog> createState() => _PdfPageOrganizerDialogState();
}

class _Source {
  const _Source(this.bytes, this.name, {this.path, this.labels = const []});

  final Uint8List bytes;
  final String name;
  final String? path;
  final List<String> labels;
}

class _Slot {
  const _Slot(this.id, this.page);

  final int id;
  final PdfPageOrganizerPlacement page;

  _Slot rotate(int delta) => _Slot(id, (
    sourceIndex: page.sourceIndex,
    pageIndex: page.pageIndex,
    rotation: (page.rotation + delta) % 360,
  ));
}

typedef _Arrangement = ({
  List<_Slot> pages,
  Set<int> selection,
  int anchor,
  int lead,
});

final _blankPage = PdfDisplayList(
  page: const PdfPageInfo(
    index: 0,
    mediaBox: PdfBox(llx: 0, lly: 0, urx: 595.28, ury: 841.89),
    cropBox: PdfBox(llx: 0, lly: 0, urx: 595.28, ury: 841.89),
  ),
);

class _PdfPageOrganizerDialogState extends State<PdfPageOrganizerDialog> {
  static const _tileExtent = 164.0;
  static const _spacing = 8.0;
  static const _padding = 8.0;
  static const _historyLimit = 30;

  final _gridFocus = FocusNode(debugLabel: 'PDF organizer pages');
  final _scroll = ScrollController();
  final _primaryPreviews = <int, PdfDisplayList>{};
  _OrganizerPreviews? _imports;
  final _undo = <_Arrangement>[];
  final _redo = <_Arrangement>[];
  late final _sources = [_Source(widget.bytes, widget.name)];
  late List<_Slot> _pages = _sourcePages(0, widget.file.pageCount);
  late Map<int, int> _positions = _indexPages();
  PdfPageOrganizerPlan? _lastPlan;
  late int _nextId = widget.file.pageCount;
  late int _anchor = widget.initialPage.clamp(
    0,
    math.max(0, _pages.length - 1),
  );
  late int _lead = _anchor;
  late Set<int> _selected = {if (_pages.isNotEmpty) _anchor};
  bool _busy = false;
  bool _initialScroll = true;
  int _columns = 1;
  int _rowsPerViewport = 1;
  String? _error;
  String? _errorDetails;

  String _t(String en, String de, String ar) =>
      switch (widget.locale.languageCode) {
        'de' => de,
        'ar' => ar,
        _ => en,
      };

  List<_Slot> _sourcePages(int source, int count) => [
    for (int page = 0; page < count; page++)
      _Slot(source == 0 ? page : _nextId++, (
        sourceIndex: source,
        pageIndex: page,
        rotation: 0,
      )),
  ];

  @override
  void dispose() {
    _imports?.close();
    _gridFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  _Arrangement get _arrangement =>
      (pages: _pages, selection: _selected, anchor: _anchor, lead: _lead);

  void _edit(List<_Slot> pages, {Set<int>? selection, int? lead}) {
    _lastPlan = null;
    setState(() {
      if (_undo.length == _historyLimit) _undo.removeAt(0);
      _undo.add(_arrangement);
      _redo.clear();
      _pages = pages;
      _positions = _indexPages();
      _selected = selection ?? _selected;
      _lead = lead ?? _lead;
      _anchor = lead ?? _anchor;
      _error = null;
      _errorDetails = null;
    });
  }

  void _restore(List<_Arrangement> from, List<_Arrangement> to) {
    if (from.isEmpty) return;
    _lastPlan = null;
    setState(() {
      to.add(_arrangement);
      final entry = from.removeLast();
      _pages = entry.pages;
      _positions = _indexPages();
      _selected = entry.selection;
      _anchor = entry.anchor;
      _lead = entry.lead;
      _error = null;
      _errorDetails = null;
    });
    _reveal(_indexOf(_lead));
  }

  Map<int, int> _indexPages() => {
    for (final (index, slot) in _pages.indexed) slot.id: index,
  };

  int _indexOf(int id) => _positions[id] ?? -1;

  int? _childIndex(Key key) {
    if (key is! ValueKey<int>) return null;
    return _positions[key.value];
  }

  void _select(int index, {bool toggle = false, bool range = false}) {
    if (index < 0 || index >= _pages.length) return;
    final id = _pages[index].id;
    setState(() {
      final anchorIndex = range ? _indexOf(_anchor) : -1;
      if (anchorIndex >= 0) {
        final first = math.min(index, anchorIndex);
        final last = math.max(index, anchorIndex);
        _selected = {
          if (toggle) ..._selected,
          for (int i = first; i <= last; i++) _pages[i].id,
        };
      } else {
        _selected = {
          if (toggle) ..._selected.where((selected) => selected != id),
          if (!toggle || !_selected.contains(id)) id,
        };
        _anchor = id;
      }
      _lead = id;
    });
  }

  void _toggleAll() {
    setState(() {
      _selected = {
        if (_selected.length != _pages.length)
          for (final page in _pages) page.id,
      };
    });
  }

  void _reveal(int index) {
    if (index < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      final top = _padding + (index ~/ _columns) * (_tileExtent + _spacing);
      final bottom = top + _tileExtent;
      final offset = position.pixels;
      final viewportEnd = offset + position.viewportDimension;
      final target = top < offset
          ? top
          : bottom > viewportEnd
          ? bottom - position.viewportDimension
          : offset;
      if (target != offset) {
        position.jumpTo(target.clamp(0.0, position.maxScrollExtent));
      }
    });
  }

  Future<void> _selectRange() async {
    final indices = await showDialog<List<int>>(
      context: context,
      builder: (context) => Directionality(
        textDirection: widget.locale.languageCode == 'ar'
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: _OrganizerRangeDialog(count: _pages.length, t: _t),
      ),
    );
    if (!mounted || indices == null || indices.isEmpty) return;
    final first = indices.first;
    setState(() {
      _selected = {for (final index in indices) _pages[index].id};
      _lead = _anchor = _pages[first].id;
    });
    _gridFocus.requestFocus();
    _reveal(first);
  }

  void _orderGroup(_GroupOrder order) {
    final picked = [
      for (final page in _pages)
        if (_selected.contains(page.id)) page,
    ];
    if (picked.isEmpty) return;
    final rest = [
      for (final page in _pages)
        if (!_selected.contains(page.id)) page,
    ];
    var reverseIndex = picked.length - 1;
    final reordered = switch (order) {
      _GroupOrder.first => [...picked, ...rest],
      _GroupOrder.last => [...rest, ...picked],
      _GroupOrder.reverse => [
        for (final page in _pages)
          if (_selected.contains(page.id)) picked[reverseIndex--] else page,
      ],
    };
    if (listEquals(_pages, reordered)) return;
    _edit(reordered);
    _reveal(_indexOf(_lead));
  }

  void _rotate(int delta) => _edit([
    for (final page in _pages)
      _selected.contains(page.id) ? page.rotate(delta) : page,
  ]);

  void _duplicate() {
    if (_selected.isEmpty || !_canAdd(_selected.length)) return;
    final copies = <int>{};
    final pages = <_Slot>[];
    for (final page in _pages) {
      pages.add(page);
      if (_selected.contains(page.id)) {
        final copy = _Slot(_nextId++, page.page);
        pages.add(copy);
        copies.add(copy.id);
      }
    }
    _edit(pages, selection: copies, lead: copies.first);
    _reveal(_indexOf(_lead));
  }

  bool get _canDelete =>
      _selected.isNotEmpty && _selected.length < _pages.length;

  void _delete() {
    if (!_canDelete) return;
    final oldIndex = _pages.indexWhere((page) => _selected.contains(page.id));
    final pages = _pages
        .where((page) => !_selected.contains(page.id))
        .toList(growable: false);
    final index = math.min(oldIndex, pages.length - 1);
    _edit(pages, selection: {pages[index].id}, lead: pages[index].id);
    _reveal(index);
  }

  void _insertBlank() {
    if (!_canAdd(1)) return;
    final blank = _Slot(_nextId++, (
      sourceIndex: -1,
      pageIndex: 0,
      rotation: 0,
    ));
    final index = _pages.lastIndexWhere((page) => _selected.contains(page.id));
    final target = index == -1 ? _pages.length : index + 1;
    final pages = [..._pages]..insert(target, blank);
    _edit(pages, selection: {blank.id}, lead: blank.id);
    _reveal(target);
  }

  bool _canAdd(int count) =>
      _pages.length + count <= PdfToolbox.maxOrganizedPages;

  bool _canStep(int direction) {
    for (int index = 0; index < _pages.length; index++) {
      final partner = index + direction;
      if (_selected.contains(_pages[index].id) &&
          partner >= 0 &&
          partner < _pages.length &&
          !_selected.contains(_pages[partner].id)) {
        return true;
      }
    }
    return false;
  }

  void _step(int direction) {
    if (!_canStep(direction)) return;
    final pages = [..._pages];
    final first = direction < 0 ? 1 : pages.length - 2;
    final last = direction < 0 ? pages.length : -1;
    for (int index = first; index != last; index -= direction) {
      final partner = index + direction;
      if (!_selected.contains(pages[index].id) ||
          _selected.contains(pages[partner].id)) {
        continue;
      }
      final active = pages[index];
      pages[index] = pages[partner];
      pages[partner] = active;
    }
    _edit(pages);
    _reveal(_indexOf(_lead));
  }

  void _drop(int moved, int target) {
    final selection = _selected.contains(moved) ? _selected : {moved};
    if (selection.contains(target)) return;
    final old = _indexOf(moved);
    final destination = _indexOf(target);
    if (old < 0 || destination < 0) return;
    final group = <_Slot>[];
    final remainder = <_Slot>[];
    for (final page in _pages) {
      (selection.contains(page.id) ? group : remainder).add(page);
    }
    final index =
        remainder.indexWhere((page) => page.id == target) +
        (destination > old ? 1 : 0);
    remainder.insertAll(index, group);
    _edit(remainder, selection: selection, lead: moved);
    _reveal(_indexOf(moved));
  }

  Future<Uint8List> _readImport(PlatformFile picked, String? path) async {
    if (picked.size > PdfFile.maxSourceBytes) {
      throw const _ImportError(_ImportIssue.tooLarge);
    }
    if (picked.bytes case final bytes? when bytes.isNotEmpty) {
      if (bytes.length > PdfFile.maxSourceBytes) {
        throw const _ImportError(_ImportIssue.tooLarge);
      }
      return bytes;
    }
    final stream =
        picked.readStream ?? (path == null ? null : File(path).openRead());
    if (stream == null) throw const _ImportError(_ImportIssue.unreadable);
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      if (!mounted) throw const _ImportError(_ImportIssue.unreadable);
      if (buffer.length + chunk.length > PdfFile.maxSourceBytes) {
        throw const _ImportError(_ImportIssue.tooLarge);
      }
      buffer.add(chunk);
    }
    if (buffer.isEmpty) throw const _ImportError(_ImportIssue.unreadable);
    return buffer.takeBytes();
  }

  String _importIssue(_ImportIssue issue) => switch (issue) {
    _ImportIssue.unreadable => _t(
      'Unreadable PDF',
      'PDF nicht lesbar',
      'ملف PDF غير قابل للقراءة',
    ),
    _ImportIssue.tooLarge => _t(
      'File exceeds 256 MiB',
      'Datei überschreitet 256 MiB',
      'حجم الملف يتجاوز 256 ميبي بايت',
    ),
    _ImportIssue.pageLimit => _t(
      'Page limit exceeded',
      'Seitengrenze überschritten',
      'تم تجاوز الحد الأقصى للصفحات',
    ),
    _ImportIssue.unsupported => _t(
      'Protected or unsupported PDF',
      'Geschütztes oder nicht unterstütztes PDF',
      'ملف PDF محمي أو غير مدعوم',
    ),
  };

  Future<void> _addFiles() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _errorDetails = null;
    });
    final invalid = <String>[];
    final issues = <String>[];
    final selectedEnd = _pages.lastIndexWhere(
      (page) => _selected.contains(page.id),
    );
    final insertion = selectedEnd < 0 ? _pages.length : selectedEnd + 1;
    final added = <_Slot>[];
    try {
      final files = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
        allowMultiple: true,
        withData: false,
        withReadStream: true,
      );
      if (!mounted || files == null) return;
      for (final picked in files.files) {
        try {
          final path = kIsWeb ? null : picked.path;
          if (!_canAdd(added.length + 1)) {
            throw const _ImportError(_ImportIssue.pageLimit);
          }
          final bytes = await _readImport(picked, path);
          if (!mounted) return;
          final source = _sources.length;
          final previews = _imports ??= _OrganizerPreviews();
          final labels = await previews.add(
            source,
            bytes,
            maxPages:
                PdfToolbox.maxOrganizedPages - _pages.length - added.length,
          );
          if (!mounted) return;
          _sources.add(_Source(bytes, picked.name, path: path, labels: labels));
          added.addAll(_sourcePages(source, labels.length));
        } on Object catch (error) {
          invalid.add(picked.name);
          final issue = error is _ImportError
              ? error.issue
              : _ImportIssue.unreadable;
          issues.add('${picked.name} · ${_importIssue(issue)}');
        }
      }
      if (!mounted) return;
      if (added.isNotEmpty) {
        _edit(
          [..._pages]..insertAll(insertion, added),
          selection: {for (final page in added) page.id},
          lead: added.first.id,
        );
        _reveal(insertion);
      }
      if (invalid.isNotEmpty) {
        _error = _t(
          'Could not add these PDFs: ${invalid.join(', ')}',
          'Diese PDFs konnten nicht hinzugefügt werden: ${invalid.join(', ')}',
          'تعذرت إضافة ملفات PDF هذه: ${invalid.join('، ')}',
        );
        _errorDetails = issues.join('\n');
      }
    } on Object {
      _error = _t(
        'Could not open the file picker.',
        'Die Dateiauswahl konnte nicht geöffnet werden.',
        'تعذر فتح منتقي الملفات.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save({required bool extract}) async {
    if (_busy || _pages.isEmpty || (extract && _selected.isEmpty)) return;
    final sources = [widget.bytes];
    final indices = {0: 0};
    final pages = <PdfPageOrganizerPlacement>[];
    for (final slot in _pages) {
      if (extract && !_selected.contains(slot.id)) continue;
      final page = slot.page;
      if (page.sourceIndex < 0) {
        pages.add(page);
        continue;
      }
      final index = indices.putIfAbsent(page.sourceIndex, () {
        sources.add(_sources[page.sourceIndex].bytes);
        return sources.length - 1;
      });
      pages.add((
        sourceIndex: index,
        pageIndex: page.pageIndex,
        rotation: page.rotation,
      ));
    }
    final next = PdfPageOrganizerPlan(
      sources: sources,
      sourcePaths: [
        for (final source in _sources)
          if (source.path case final String path) path,
      ],
      pages: pages,
      extract: extract,
    );
    final previous = _lastPlan;
    final plan =
        previous != null &&
            previous.extract == next.extract &&
            listEquals(previous.pages, next.pages) &&
            listEquals(previous.sources, next.sources) &&
            listEquals(previous.sourcePaths, next.sourcePaths)
        ? previous
        : next;
    _lastPlan = plan;
    final onSave = widget.onSave;
    if (onSave == null) {
      Navigator.pop(context, plan);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _errorDetails = null;
    });
    try {
      final saved = await onSave(plan);
      if (mounted && saved) Navigator.pop(context, plan);
    } on FormatException catch (error) {
      if (mounted) _error = error.message;
    } on Object {
      if (mounted) {
        _error = _t(
          'Could not create the PDF copy.',
          'Die PDF-Kopie konnte nicht erstellt werden.',
          'تعذر إنشاء نسخة PDF.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (_busy || event is KeyUpEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    final modified = keyboard.isMetaPressed || keyboard.isControlPressed;
    final shift = keyboard.isShiftPressed;
    final key = event.logicalKey;
    if (modified && key == LogicalKeyboardKey.keyS ||
        !modified &&
            (key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.numpadEnter)) {
      if (event is KeyDownEvent) unawaited(_save(extract: false));
    } else if (modified && key == LogicalKeyboardKey.keyA) {
      setState(() => _selected = {for (final page in _pages) page.id});
    } else if (modified && key == LogicalKeyboardKey.keyZ) {
      if (shift) {
        _restore(_redo, _undo);
      } else {
        _restore(_undo, _redo);
      }
    } else if (modified && key == LogicalKeyboardKey.keyY) {
      _restore(_redo, _undo);
    } else if (key == LogicalKeyboardKey.home ||
        key == LogicalKeyboardKey.end) {
      final first = key == LogicalKeyboardKey.home;
      if (modified) {
        _orderGroup(first ? _GroupOrder.first : _GroupOrder.last);
      } else {
        final index = first ? 0 : _pages.length - 1;
        _select(index, range: shift);
        _reveal(index);
      }
    } else if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      _delete();
    } else {
      final rtl = widget.locale.languageCode == 'ar';
      final delta = switch (key) {
        LogicalKeyboardKey.arrowLeft => rtl ? 1 : -1,
        LogicalKeyboardKey.arrowRight => rtl ? -1 : 1,
        LogicalKeyboardKey.arrowUp => -_columns,
        LogicalKeyboardKey.arrowDown => _columns,
        LogicalKeyboardKey.pageUp => -_columns * _rowsPerViewport,
        LogicalKeyboardKey.pageDown => _columns * _rowsPerViewport,
        _ => null,
      };
      if (delta == null || _pages.isEmpty) return KeyEventResult.ignored;
      if (modified) {
        _step(delta.sign);
      } else {
        final index = (math.max(0, _indexOf(_lead)) + delta).clamp(
          0,
          _pages.length - 1,
        );
        _select(index, range: shift);
        _reveal(index);
      }
    }
    return KeyEventResult.handled;
  }

  PdfDisplayList _primaryPreview(int index) {
    final current = widget.previews;
    if (current != null && index < current.length) {
      return current[index];
    }
    final cached = _primaryPreviews.remove(index);
    final list = cached ?? widget.file.displayList(index);
    _primaryPreviews[index] = list;
    if (_primaryPreviews.length > _organizerPreviewLimit) {
      _primaryPreviews.remove(_primaryPreviews.keys.first);
    }
    return list;
  }

  Widget _command(IconData icon, String label, VoidCallback? action) =>
      IconButton(
        tooltip: label,
        icon: Icon(icon),
        onPressed: _busy ? null : action,
      );

  Widget _toolbar() => Wrap(
    spacing: 2,
    runSpacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      _command(
        Icons.select_all,
        _selected.length == _pages.length
            ? _t('Clear selection', 'Auswahl aufheben', 'إلغاء التحديد')
            : _t(
                'Select all pages',
                'Alle Seiten auswählen',
                'تحديد كل الصفحات',
              ),
        _toggleAll,
      ),
      _command(
        Icons.filter_list,
        _t(
          'Select page ranges…',
          'Seitenbereiche auswählen…',
          'تحديد نطاقات الصفحات…',
        ),
        _selectRange,
      ),
      _command(
        Icons.note_add_outlined,
        _t('Insert blank page', 'Leere Seite einfügen', 'إدراج صفحة فارغة'),
        _canAdd(1) ? _insertBlank : null,
      ),
      _command(
        Icons.add_to_photos_outlined,
        _t('Add PDF files', 'PDF-Dateien hinzufügen', 'إضافة ملفات PDF'),
        _canAdd(1) ? _addFiles : null,
      ),
      _command(
        Icons.arrow_back,
        _t('Move earlier', 'Nach vorne verschieben', 'نقل إلى موضع أسبق'),
        _canStep(-1) ? () => _step(-1) : null,
      ),
      _command(
        Icons.arrow_forward,
        _t('Move later', 'Nach hinten verschieben', 'نقل إلى موضع لاحق'),
        _canStep(1) ? () => _step(1) : null,
      ),
      PopupMenuButton<_GroupOrder>(
        enabled: !_busy && _selected.isNotEmpty,
        icon: const Icon(Icons.swap_vert),
        tooltip: _t(
          'More page ordering options',
          'Weitere Optionen zur Seitenreihenfolge',
          'خيارات إضافية لترتيب الصفحات',
        ),
        onSelected: (order) {
          _orderGroup(order);
          _gridFocus.requestFocus();
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: _GroupOrder.first,
            enabled: _canStep(-1),
            child: Text(
              _t(
                'Move to start',
                'An den Anfang verschieben',
                'نقل إلى البداية',
              ),
            ),
          ),
          PopupMenuItem(
            value: _GroupOrder.last,
            enabled: _canStep(1),
            child: Text(
              _t('Move to end', 'Ans Ende verschieben', 'نقل إلى النهاية'),
            ),
          ),
          PopupMenuItem(
            value: _GroupOrder.reverse,
            enabled: _selected.length > 1,
            child: Text(
              _t(
                'Reverse selected pages',
                'Ausgewählte Seiten umkehren',
                'عكس ترتيب الصفحات المحددة',
              ),
            ),
          ),
        ],
      ),
      _command(
        Icons.rotate_left,
        _t('Rotate left', 'Nach links drehen', 'تدوير لليسار'),
        _selected.isEmpty ? null : () => _rotate(-90),
      ),
      _command(
        Icons.rotate_right,
        _t('Rotate right', 'Nach rechts drehen', 'تدوير لليمين'),
        _selected.isEmpty ? null : () => _rotate(90),
      ),
      _command(
        Icons.copy_all_outlined,
        _t('Duplicate pages', 'Seiten duplizieren', 'تكرار الصفحات'),
        _selected.isEmpty || !_canAdd(_selected.length) ? null : _duplicate,
      ),
      _command(
        Icons.delete_outline,
        _t('Remove pages', 'Seiten entfernen', 'إزالة الصفحات'),
        _canDelete ? _delete : null,
      ),
      _command(
        Icons.undo,
        _t('Undo', 'Rückgängig', 'تراجع'),
        _undo.isEmpty ? null : () => _restore(_undo, _redo),
      ),
      _command(
        Icons.redo,
        _t('Redo', 'Wiederholen', 'إعادة'),
        _redo.isEmpty ? null : () => _restore(_redo, _undo),
      ),
    ],
  );

  Widget _preview(_Slot slot, PdfDisplayList list, List<PdfAnnot> annots) {
    final oddQuarter = slot.page.rotation % 180 != 0;
    final page = list.page;
    final width = page.width.isFinite && page.width > 0 ? page.width : 595.0;
    final height = page.height.isFinite && page.height > 0
        ? page.height
        : 842.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = math.min(
          constraints.maxWidth / (oddQuarter ? height : width),
          constraints.maxHeight / (oddQuarter ? width : height),
        );
        return Center(
          child: RotatedBox(
            quarterTurns: slot.page.rotation ~/ 90,
            child: SizedBox(
              width: width * scale,
              height: height * scale,
              child: PdfPageThumb(list: list, annots: annots),
            ),
          ),
        );
      },
    );
  }

  Widget _pagePreview(_Slot slot) {
    final page = slot.page;
    if (page.sourceIndex < 0) return _preview(slot, _blankPage, const []);
    if (page.sourceIndex == 0) {
      return _preview(
        slot,
        _primaryPreview(page.pageIndex),
        widget.file.annotsOn(page.pageIndex),
      );
    }
    return FutureBuilder<_PagePreview?>(
      future: _imports!.preview(page.sourceIndex, page.pageIndex),
      builder: (context, snapshot) {
        final preview = snapshot.data;
        if (preview != null) {
          return _preview(slot, preview.list, preview.annots);
        }
        return Center(
          child: Icon(
            Icons.description_outlined,
            color: Theme.of(context).colorScheme.outline,
          ),
        );
      },
    );
  }

  Widget _tile(BuildContext context, int index) {
    final slot = _pages[index];
    final page = slot.page;
    final selected = _selected.contains(slot.id);
    final scheme = Theme.of(context).colorScheme;
    final blank = page.sourceIndex < 0;
    final source = blank ? null : _sources[page.sourceIndex];
    final sourceLabel = switch (page.sourceIndex) {
      < 0 => '',
      0 => widget.file.pageAt(page.pageIndex).label,
      _ => source!.labels[page.pageIndex],
    };
    final number = index + 1;
    final label = blank
        ? _t('Blank page', 'Leere Seite', 'صفحة فارغة')
        : sourceLabel.isEmpty
        ? '${page.pageIndex + 1}'
        : sourceLabel;
    final description = _t('Page $number', 'Seite $number', 'الصفحة $number');
    final title = '$description · $label';
    final tooltip = source == null ? title : '$title · ${source.name}';
    final preview = _pagePreview(slot);

    void activate({bool toggle = false}) {
      final keyboard = HardwareKeyboard.instance;
      _select(
        index,
        toggle: toggle || keyboard.isControlPressed || keyboard.isMetaPressed,
        range: keyboard.isShiftPressed,
      );
      _gridFocus.requestFocus();
    }

    return DragTarget<int>(
      key: ValueKey(slot.id),
      onWillAcceptWithDetails: (details) =>
          !_busy &&
          details.data != slot.id &&
          !(_selected.contains(details.data) && selected),
      onAcceptWithDetails: (details) => _drop(details.data, slot.id),
      builder: (context, candidates, _) => Semantics(
        label: title,
        selected: selected,
        child: Card(
          color: selected ? scheme.secondaryContainer : null,
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            side: BorderSide(
              color: candidates.isNotEmpty || selected
                  ? scheme.primary
                  : scheme.outlineVariant,
              width: candidates.isNotEmpty ? 3 : 1,
            ),
            borderRadius: BorderRadius.circular(10),
          ),
          child: InkWell(
            onTap: _busy ? null : () => activate(),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(5, 2, 5, 6),
              child: Column(
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 40,
                        height: 34,
                        child: Checkbox(
                          value: selected,
                          onChanged: _busy
                              ? null
                              : (_) => activate(toggle: true),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          '$number',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      Tooltip(
                        message: _t(
                          'Drag to move',
                          'Zum Verschieben ziehen',
                          'اسحب للنقل',
                        ),
                        child: Draggable<int>(
                          data: slot.id,
                          maxSimultaneousDrags: _busy ? 0 : 1,
                          feedback: Material(
                            elevation: 4,
                            color: scheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Text(description),
                            ),
                          ),
                          child: const MouseRegion(
                            cursor: SystemMouseCursors.grab,
                            child: SizedBox(
                              width: 36,
                              height: 34,
                              child: Icon(Icons.drag_indicator, size: 19),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Expanded(
                    child: Tooltip(
                      message: tooltip,
                      excludeFromSemantics: true,
                      child: preview,
                    ),
                  ),
                  if (source != null && _sources.length > 1)
                    Text(
                      source.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _t('Organize Pages', 'Seiten organisieren', 'تنظيم الصفحات');
    final count = _pages.length;
    final selected = _selected.length;
    return Directionality(
      textDirection: widget.locale.languageCode == 'ar'
          ? TextDirection.rtl
          : TextDirection.ltr,
      child: PopScope(
        canPop: !_busy,
        child: AlertDialog(
          title: Text(title),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 18,
          ),
          contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          content: SizedBox(
            width: 760,
            height: 530,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _toolbar(),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Text(
                    _t(
                      '$selected selected · $count pages',
                      '$selected ausgewählt · $count Seiten',
                      '$selected محددة · $count صفحة',
                    ),
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
                Expanded(
                  child: Focus(
                    focusNode: _gridFocus,
                    autofocus: true,
                    onKeyEvent: _onKey,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        _columns = math.max(
                          1,
                          ((constraints.maxWidth - _padding * 2 + _spacing) /
                                  132)
                              .floor(),
                        );
                        _rowsPerViewport = math.max(
                          1,
                          (constraints.maxHeight / (_tileExtent + _spacing))
                              .floor(),
                        );
                        if (_initialScroll) {
                          _initialScroll = false;
                          _reveal(_indexOf(_lead));
                        }
                        return Scrollbar(
                          controller: _scroll,
                          child: GridView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.all(_padding),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: _columns,
                                  crossAxisSpacing: _spacing,
                                  mainAxisSpacing: _spacing,
                                  mainAxisExtent: _tileExtent,
                                ),
                            itemCount: count,
                            findChildIndexCallback: _childIndex,
                            itemBuilder: _tile,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_error case final String error)
                  Semantics(
                    liveRegion: true,
                    child: Tooltip(
                      message: _errorDetails ?? error,
                      child: Text(
                        error,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: Text(_t('Cancel', 'Abbrechen', 'إلغاء')),
            ),
            OutlinedButton(
              key: const ValueKey('pdf-organizer-extract'),
              onPressed: _busy || selected == 0
                  ? null
                  : () => _save(extract: true),
              child: Text(
                _t(
                  'Extract selected pages',
                  'Ausgewählte Seiten extrahieren',
                  'استخراج الصفحات المحددة',
                ),
              ),
            ),
            FilledButton(
              key: const ValueKey('pdf-organizer-save'),
              onPressed: _busy || count == 0
                  ? null
                  : () => _save(extract: false),
              child: Text(
                _t('Create PDF copy', 'PDF-Kopie erstellen', 'إنشاء نسخة PDF'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrganizerRangeDialog extends StatefulWidget {
  const _OrganizerRangeDialog({required this.count, required this.t});

  final int count;
  final String Function(String, String, String) t;

  @override
  State<_OrganizerRangeDialog> createState() => _OrganizerRangeDialogState();
}

class _OrganizerRangeDialogState extends State<_OrganizerRangeDialog> {
  var _typed = '';
  var _invalid = false;

  void _apply() {
    try {
      final input = _typed.trim();
      if (input.isEmpty || input.length > 4096) throw const FormatException();
      final pages = PdfToolbox.resolveRange(input, widget.count);
      if (pages.isEmpty) throw const FormatException();
      Navigator.pop(context, pages);
    } on ArgumentError {
      setState(() => _invalid = true);
    } on FormatException {
      setState(() => _invalid = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    return AlertDialog(
      title: Text(t('Select pages', 'Seiten auswählen', 'تحديد الصفحات')),
      content: TextField(
        autofocus: true,
        onChanged: (value) => setState(() {
          _typed = value;
          _invalid = false;
        }),
        onSubmitted: (_) => _apply(),
        decoration: InputDecoration(
          labelText: t(
            'Page numbers or ranges',
            'Seitenzahlen oder Bereiche',
            'أرقام الصفحات أو نطاقاتها',
          ),
          hintText: '1–3, 5',
          errorText: _invalid
              ? t(
                  'Enter pages from 1 to ${widget.count}.',
                  'Seiten von 1 bis ${widget.count} eingeben.',
                  'أدخل صفحات من 1 إلى ${widget.count}.',
                )
              : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('Cancel', 'Abbrechen', 'إلغاء')),
        ),
        FilledButton(
          onPressed: _apply,
          child: Text(t('Select', 'Auswählen', 'تحديد')),
        ),
      ],
    );
  }
}
