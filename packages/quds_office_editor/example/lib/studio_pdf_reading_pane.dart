import 'package:flutter/material.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

enum _ReadingScope { document, page, headings }

typedef _ReadingRow = ({PdfReadingBlock block, String text});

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
  var _copied = false;
  PdfReadingBlock? _current;
  List<PdfReadingBlock>? _lastBlocks;
  (int, _ReadingScope, String)? _lastFilter;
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
      _listen();
    }
  }

  void _listen() {
    final controller = widget.controller;
    _blocks = controller.readingBlocksAsync();
    _page = controller.pageIndex;
    controller.addListener(_changed);
  }

  void _changed() {
    final controller = widget.controller;
    final blocks = controller.readingBlocksAsync();
    final page = controller.pageIndex;
    if (identical(_blocks, blocks) &&
        (_scope != _ReadingScope.page || _page == page)) {
      _page = page;
      return;
    }
    setState(() {
      if (!identical(_blocks, blocks)) _copied = false;
      _blocks = blocks;
      _page = page;
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  List<_ReadingRow> _visible(List<PdfReadingBlock> blocks, int page) {
    final filter = (_scope == _ReadingScope.page ? page : -1, _scope, _query);
    if (identical(_lastBlocks, blocks) && filter == _lastFilter) return _rows;
    _lastBlocks = blocks;
    _lastFilter = filter;
    final rows = <_ReadingRow>[];
    for (final block in blocks) {
      if (_scope == _ReadingScope.headings && !_isHeading(block.role)) continue;
      final text = _textForPage(block, page);
      if (text.isEmpty ||
          (_query.isNotEmpty &&
              !text.toLowerCase().contains(_query) &&
              !block.role.toLowerCase().contains(_query))) {
        continue;
      }
      rows.add((block: block, text: text));
    }
    return _rows = rows;
  }

  String _textForPage(PdfReadingBlock block, int page) {
    if (_scope != _ReadingScope.page) return block.text;
    if (block.spans.isEmpty) return block.pageIndex == page ? block.text : '';
    if (block.spans.every((span) => span.pageIndex == page)) return block.text;
    return block.selectedText((spanPage, runIndex) {
      if (page != spanPage) return null;
      final run = widget.controller.lists[spanPage].runs[runIndex];
      return (0, run.text.length);
    });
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

  TextDirection? _sourceDirection(String language) {
    if (language.isEmpty) return null;
    final primary = language.split('-').first.toLowerCase();
    return const {'ar', 'fa', 'he', 'ur', 'ps', 'sd', 'yi'}.contains(primary)
        ? TextDirection.rtl
        : TextDirection.ltr;
  }

  Future<void> _copy(List<_ReadingRow> rows) async {
    if (rows.isEmpty || !widget.controller.canCopyText) return;
    await OfficeClipboard.instance.write(
      OfficeClipboardPayload.fromPlain(rows.map((row) => row.text).join('\n')),
    );
    if (mounted && identical(rows, _rows)) setState(() => _copied = true);
  }

  Widget _row(BuildContext context, _ReadingRow row, {required bool fallback}) {
    final t = widget.t;
    final file = widget.controller.file;
    final block = row.block;
    final page = _scope == _ReadingScope.page
        ? _page
        : block.spans.firstOrNull?.pageIndex ?? block.pageIndex;
    final role = _roleLabel(block);
    final number = page == null ? null : file?.pageAt(page).label;
    final pageLabel = page == null
        ? ''
        : number == null || number.isEmpty
        ? '${page + 1}'
        : number;
    final caption = [
      if (role.isNotEmpty) role,
      if (pageLabel.isNotEmpty)
        t('Page $pageLabel', 'Seite $pageLabel', 'الصفحة $pageLabel'),
      if (fallback) t('Page text', 'Seitentext', 'نص الصفحة'),
    ].join(' · ');
    final heading = _isHeading(block.role);
    final theme = Theme.of(context);
    return ListTile(
      dense: true,
      minTileHeight: 36,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      selected: identical(block, _current),
      selectedTileColor: theme.colorScheme.secondaryContainer,
      title: Semantics(
        header: heading,
        child: Text(
          row.text,
          textDirection: _sourceDirection(block.language),
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: heading ? FontWeight.w700 : null,
          ),
        ),
      ),
      subtitle: caption.isEmpty ? null : Text(caption),
      onTap: page == null
          ? null
          : () {
              setState(() => _current = block);
              widget.controller.goToReadingBlock(
                block,
                onPage: _scope == _ReadingScope.page ? _page : null,
              );
            },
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
            onSelected: (scope) => setState(() {
              _scope = scope;
              _copied = false;
            }),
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
          tooltip: _copied
              ? t('Copied', 'Kopiert', 'تم النسخ')
              : t('Copy reading text', 'Lesetext kopieren', 'نسخ نص القراءة'),
          onPressed: rows.isEmpty || !widget.controller.canCopyText
              ? null
              : () => _copy(rows),
          icon: Icon(_copied ? Icons.check : Icons.content_copy, size: 18),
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
      final rows = _visible(ready ? blocks : const [], _page);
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
            child: TextField(
              key: const ValueKey('pdf-reading-search'),
              onChanged: (value) => setState(() {
                _query = value.trim().toLowerCase();
                _copied = false;
              }),
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.search, size: 18),
                hintText: t(
                  'Find in reading text',
                  'Im Lesetext suchen',
                  'البحث في نص القراءة',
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
                    itemCount: rows.length,
                    itemBuilder: (context, index) => _row(
                      context,
                      rows[index],
                      fallback: showFallback && rows[index].block.isFallback,
                    ),
                  ),
          ),
        ],
      );
    },
  );
}
