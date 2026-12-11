import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show Bidi;
import 'package:quds_office_editor/quds_office_editor.dart';

enum _ReadingScope { document, page, headings }

enum _RowAction { navigate, copy }

typedef _ReadingRow = ({PdfReadingBlock block, String text, int? page});

final _whitespace = RegExp(r'\s+');
final _scriptSubtag = RegExp(r'^[a-z]{4}$');

/// A text view of the PDF's tag order. The canvas keeps its original layout.
class StudioPdfReadingPane extends StatefulWidget {
  const StudioPdfReadingPane({
    super.key,
    required this.controller,
    required this.t,
    required this.onOpenStandards,
  });

  final PdfViewerController controller;
  final String Function(String, String, String) t;
  final VoidCallback onOpenStandards;

  @override
  State<StudioPdfReadingPane> createState() => _StudioPdfReadingPaneState();
}

class _StudioPdfReadingPaneState extends State<StudioPdfReadingPane> {
  var _scope = _ReadingScope.document;
  var _query = '';
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _copyTimer;
  var _copyRequest = 0;
  bool? _copySucceeded;
  int? _current;
  var _canCopy = false;
  List<PdfReadingBlock>? _lastBlocks;
  (int, _ReadingScope, String, String)? _lastFilter;
  List<_ReadingRow> _rows = const [];
  late Future<List<PdfReadingBlock>> _blocks;
  late int _page;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(covariant StudioPdfReadingPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.controller, oldWidget.controller)) {
      oldWidget.controller.removeListener(_changed);
      _resetResult();
      _listen();
    }
  }

  void _listen() {
    final controller = widget.controller;
    _blocks = controller.readingBlocksAsync();
    _page = controller.pageIndex;
    _canCopy = controller.canCopyText;
    controller.addListener(_changed);
  }

  void _changed() {
    final controller = widget.controller;
    final blocks = controller.readingBlocksAsync();
    final page = controller.pageIndex;
    final canCopy = controller.canCopyText;
    if (canCopy == _canCopy &&
        identical(_blocks, blocks) &&
        (_scope != _ReadingScope.page || _page == page)) {
      _page = page;
      return;
    }
    setState(() {
      _resetResult();
      _canCopy = canCopy;
      _blocks = blocks;
      _page = page;
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _copyTimer?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _resetResult() {
    _current = null;
    _lastBlocks = null;
    _rows = const [];
    _copyRequest++;
    _copyTimer?.cancel();
    _copySucceeded = null;
  }

  String _normalize(String value) =>
      value.trim().toLowerCase().replaceAll(_whitespace, ' ');

  String? _pageLabel(int? page) {
    final file = widget.controller.file;
    if (page == null || page < 0 || file == null || page >= file.pageCount) {
      return null;
    }
    final label = file.pageAt(page).label;
    return label.isEmpty ? '${page + 1}' : label;
  }

  List<_ReadingRow> _visible(List<PdfReadingBlock> blocks, int page) {
    final filter = (
      _scope == _ReadingScope.page ? page : -1,
      _scope,
      _query,
      widget.t('en', 'de', 'ar'),
    );
    if (identical(_lastBlocks, blocks) && filter == _lastFilter) return _rows;
    _lastBlocks = blocks;
    _lastFilter = filter;
    final rows = <_ReadingRow>[];
    final pageLabels = <int, String?>{};
    final file = widget.controller.file;
    final physicalPage = _query.isEmpty
        ? null
        : file?.resolvePageLabel(_query, physical: true);
    for (final block in blocks) {
      if (_scope == _ReadingScope.headings && !_isHeading(block.role)) continue;
      final pageScope = _scope == _ReadingScope.page;
      final text = pageScope ? block.textOnPage(page) : block.text;
      if (text.isEmpty) continue;
      var target = pageScope
          ? page
          : block.spans.firstOrNull?.pageIndex ?? block.pageIndex;
      if (_query.isNotEmpty &&
          !_normalize(text).contains(_query) &&
          !_normalize(block.role).contains(_query) &&
          !_normalize(_roleLabel(block)).contains(_query)) {
        final pages = pageScope || block.spans.isEmpty
            ? [?target]
            : block.spans.map((span) => span.pageIndex);
        target = pages.where((candidate) {
          if (candidate == physicalPage) return true;
          final label = pageLabels.putIfAbsent(
            candidate,
            () => _pageLabel(candidate),
          );
          return label != null && _normalize(label) == _query;
        }).firstOrNull;
        if (target == null) continue;
      }
      rows.add((block: block, text: text, page: target));
    }
    return _rows = rows;
  }

  void _updateQuery(String value) {
    setState(() {
      _query = _normalize(value);
      _resetResult();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _clearQuery() {
    _search.clear();
    _updateQuery('');
  }

  void _activate(List<_ReadingRow> rows, int index) {
    if (!identical(rows, _rows)) return;
    final row = rows[index];
    if (_pageLabel(row.page) == null) return;
    setState(() => _current = index);
    widget.controller.goToReadingBlock(row.block, onPage: row.page);
  }

  void _next(List<_ReadingRow> rows, {int step = 1}) {
    if (_query.isEmpty || rows.isEmpty) return;
    for (var offset = 1; offset <= rows.length; offset++) {
      final index =
          ((_current ?? (step > 0 ? -1 : 0)) + offset * step) % rows.length;
      if (_pageLabel(rows[index].page) != null) {
        _activate(rows, index);
        return;
      }
    }
  }

  String _scopeText(_ReadingScope scope) {
    final t = widget.t;
    return switch (scope) {
      _ReadingScope.document => t(
        'Whole document',
        'Gesamtes Dokument',
        'المستند بالكامل',
      ),
      _ReadingScope.page => t(
        'Current page',
        'Aktuelle Seite',
        'الصفحة الحالية',
      ),
      _ReadingScope.headings => t('Headings', 'Überschriften', 'العناوين'),
    };
  }

  bool _isHeading(String role) => switch (role) {
    'H' || 'H1' || 'H2' || 'H3' || 'H4' || 'H5' || 'H6' => true,
    _ => false,
  };

  String _roleLabel(PdfReadingBlock block) {
    final t = widget.t;
    final role = block.role;
    if (_isHeading(role)) {
      final level = role.length == 1 ? '' : ' ${role.substring(1)}';
      return t('Heading$level', 'Überschrift$level', 'عنوان$level');
    }
    return switch (role) {
      'P' => t('Paragraph', 'Absatz', 'فقرة'),
      'Figure' => t('Figure', 'Abbildung', 'رسم'),
      'Caption' => t('Caption', 'Beschriftung', 'تسمية توضيحية'),
      'TH' => t('Table header', 'Tabellenkopf', 'رأس الجدول'),
      'TD' => t('Table cell', 'Tabellenzelle', 'خلية جدول'),
      'LI' || 'Lbl' || 'LBody' => t('List item', 'Listeneintrag', 'عنصر قائمة'),
      'Link' => t('Link', 'Link', 'رابط'),
      'Form' => t('Form', 'Formular', 'نموذج'),
      'Note' => t('Note', 'Anmerkung', 'ملاحظة'),
      _ => block.isFallback ? '' : role,
    };
  }

  TextDirection _sourceDirection(String language, String text) {
    final parts = language.toLowerCase().split('-');
    const rtlScripts = {
      'adlm',
      'arab',
      'hebr',
      'mand',
      'nkoo',
      'rohg',
      'samr',
      'syrc',
      'thaa',
    };
    for (final part in parts.skip(1)) {
      if (part.length == 1) break; // Language extensions follow this subtag.
      if (_scriptSubtag.hasMatch(part)) {
        return rtlScripts.contains(part)
            ? TextDirection.rtl
            : TextDirection.ltr;
      }
    }
    if (const {
      'ar',
      'dv',
      'fa',
      'he',
      'iw',
      'ur',
      'ps',
      'sd',
      'yi',
    }.contains(parts.first)) {
      return TextDirection.rtl;
    }
    return Bidi.detectRtlDirectionality(text)
        ? TextDirection.rtl
        : TextDirection.ltr;
  }

  Future<void> _copy(List<_ReadingRow> rows, {String? blockText}) async {
    if (rows.isEmpty ||
        !identical(rows, _rows) ||
        !widget.controller.canCopyText) {
      return;
    }
    final request = ++_copyRequest;
    _copyTimer?.cancel();
    var succeeded = false;
    try {
      await OfficeClipboard.instance.write(
        OfficeClipboardPayload.fromPlain(
          blockText ?? rows.map((row) => row.text).join('\n'),
        ),
      );
      succeeded = true;
    } on Object {
      // Keep clipboard failures local to the reading pane.
    }
    if (!mounted || request != _copyRequest || !identical(rows, _rows)) return;
    setState(() => _copySucceeded = succeeded);
    _copyTimer = Timer(const Duration(seconds: 2), () {
      setState(() => _copySucceeded = null);
    });
  }

  Widget _row(
    BuildContext context,
    List<_ReadingRow> rows,
    int index, {
    required bool fallback,
  }) {
    final t = widget.t;
    final row = rows[index];
    final block = row.block;
    final role = _roleLabel(block);
    final pageLabel = _pageLabel(row.page);
    final caption = [
      if (role.isNotEmpty) role,
      if (pageLabel != null)
        t('Page $pageLabel', 'Seite $pageLabel', 'الصفحة $pageLabel'),
      if (fallback) t('Page text', 'Seitentext', 'نص الصفحة'),
    ].join(' · ');
    final heading = _isHeading(block.role);
    final theme = Theme.of(context);
    final direction = _sourceDirection(block.language, row.text);
    final style = theme.textTheme.bodySmall?.copyWith(
      fontWeight: heading ? FontWeight.w700 : null,
    );
    return ListTile(
      dense: true,
      minTileHeight: 36,
      contentPadding: const EdgeInsetsDirectional.fromSTEB(12, 3, 4, 3),
      selected: index == _current,
      selectedTileColor: theme.colorScheme.secondaryContainer,
      title: Semantics(
        header: heading,
        child: _canCopy
            ? SelectableText(
                row.text,
                key: ValueKey(row),
                textDirection: direction,
                style: style,
              )
            : Text(row.text, textDirection: direction, style: style),
      ),
      subtitle: caption.isEmpty ? null : Text(caption),
      onTap: pageLabel == null ? null : () => _activate(rows, index),
      trailing: pageLabel == null && !_canCopy
          ? null
          : PopupMenuButton<_RowAction>(
              tooltip: t(
                'Reading block actions',
                'Leseblock-Aktionen',
                'إجراءات الكتلة',
              ),
              onSelected: (action) => switch (action) {
                _RowAction.navigate => _activate(rows, index),
                _RowAction.copy => unawaited(_copy(rows, blockText: row.text)),
              },
              itemBuilder: (_) => [
                if (pageLabel != null)
                  PopupMenuItem(
                    value: _RowAction.navigate,
                    child: Text(t('Go to text', 'Zum Text', 'انتقل إلى النص')),
                  ),
                if (_canCopy)
                  PopupMenuItem(
                    value: _RowAction.copy,
                    child: Text(
                      t('Copy block', 'Block kopieren', 'نسخ الكتلة'),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _toolbar(List<_ReadingRow> rows) {
    final t = widget.t;
    return Row(
      children: [
        Expanded(
          child: PopupMenuButton<_ReadingScope>(
            tooltip: t('Reading scope', 'Lesebereich', 'نطاق القراءة'),
            initialValue: _scope,
            position: PopupMenuPosition.under,
            itemBuilder: (_) => [
              for (final scope in _ReadingScope.values)
                PopupMenuItem(value: scope, child: Text(_scopeText(scope))),
            ],
            onSelected: (scope) {
              if (scope == _scope) return;
              setState(() {
                _scope = scope;
                _resetResult();
              });
              if (_scroll.hasClients) _scroll.jumpTo(0);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      _scopeText(_scope),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Icon(Icons.arrow_drop_down, size: 18),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: switch (_copySucceeded) {
            true => t('Copied', 'Kopiert', 'تم النسخ'),
            false => t('Copy failed', 'Kopieren fehlgeschlagen', 'فشل النسخ'),
            null => t(
              'Copy reading text',
              'Lesetext kopieren',
              'نسخ نص القراءة',
            ),
          },
          onPressed: rows.isEmpty || !widget.controller.canCopyText
              ? null
              : () => _copy(rows),
          icon: Icon(switch (_copySucceeded) {
            true => Icons.check,
            false => Icons.error_outline,
            null => Icons.content_copy,
          }, size: 18),
        ),
        IconButton(
          tooltip: t(
            'Accessibility and standards…',
            'Barrierefreiheit und Standards…',
            'إمكانية الوصول والمعايير…',
          ),
          onPressed: widget.onOpenStandards,
          icon: const Icon(Icons.info_outline, size: 19),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<PdfReadingBlock>>(
    future: _blocks,
    builder: (context, snapshot) {
      final t = widget.t;
      final blocks = snapshot.data ?? const <PdfReadingBlock>[];
      final ready = snapshot.connectionState == ConnectionState.done;
      final rows = _visible(
        ready && !snapshot.hasError ? blocks : const [],
        _page,
      );
      final tagged = widget.controller.file?.structTree != null;
      final hasTagText =
          ready && tagged && blocks.any((block) => !block.isFallback);
      final showFallback =
          hasTagText && blocks.any((block) => block.isFallback);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _toolbar(ready ? rows : const []),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: CallbackShortcuts(
              bindings: {
                if (_search.text.isNotEmpty)
                  const SingleActivator(LogicalKeyboardKey.escape): _clearQuery,
                if (_query.isNotEmpty)
                  const SingleActivator(
                    LogicalKeyboardKey.enter,
                    shift: true,
                  ): () =>
                      _next(rows, step: -1),
                if (_query.isNotEmpty)
                  const SingleActivator(LogicalKeyboardKey.enter): () =>
                      _next(rows),
              },
              child: TextField(
                key: const ValueKey('pdf-reading-search'),
                controller: _search,
                onChanged: _updateQuery,
                onSubmitted: (_) => _next(rows),
                decoration: InputDecoration(
                  isDense: true,
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: t(
                            'Clear search',
                            'Suche löschen',
                            'مسح البحث',
                          ),
                          onPressed: _clearQuery,
                          icon: const Icon(Icons.clear, size: 18),
                        ),
                  hintText: t(
                    'Find in reading text',
                    'Im Lesetext suchen',
                    'البحث في نص القراءة',
                  ),
                ),
              ),
            ),
          ),
          if (!ready) const LinearProgressIndicator(),
          if (ready && !snapshot.hasError)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 5),
              child: Text(
                showFallback
                    ? t(
                        'Tagged order with page text',
                        'Tag-Reihenfolge mit Seitentext',
                        'ترتيب الوسوم مع نص الصفحة',
                      )
                    : hasTagText
                    ? t(
                        'Tagged reading order',
                        'Lesereihenfolge der Tags',
                        'ترتيب القراءة حسب الوسوم',
                      )
                    : t(
                        'Page content order',
                        'Reihenfolge der Seiteninhalte',
                        'ترتيب محتوى الصفحة',
                      ),
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          Expanded(
            child: !ready
                ? const SizedBox.shrink()
                : snapshot.hasError
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          t(
                            'Reading text is unavailable.',
                            'Lesetext ist nicht verfügbar.',
                            'نص القراءة غير متاح.',
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            _resetResult();
                            _blocks = widget.controller.readingBlocksAsync(
                              refresh: true,
                            );
                          }),
                          child: Text(
                            t('Retry', 'Erneut versuchen', 'إعادة المحاولة'),
                          ),
                        ),
                      ],
                    ),
                  )
                : rows.isEmpty
                ? Center(
                    child: Text(
                      t(
                        'No matching text.',
                        'Kein passender Text.',
                        'لا يوجد نص مطابق.',
                      ),
                    ),
                  )
                : ListView.builder(
                    key: const ValueKey('pdf-reading-blocks'),
                    controller: _scroll,
                    itemCount: rows.length,
                    itemBuilder: (context, index) => _row(
                      context,
                      rows,
                      index,
                      fallback: showFallback && rows[index].block.isFallback,
                    ),
                  ),
          ),
        ],
      );
    },
  );
}
