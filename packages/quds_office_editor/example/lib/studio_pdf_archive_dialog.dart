import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:quds_office_editor/quds_office_editor.dart'
    show PdfDocInfo, PdfToolbox;

import 'studio_files.dart';
import 'studio_pdf_archive.dart';

enum _ArchiveScope { all, current, custom }

class StudioPdfArchiveDialog extends StatefulWidget {
  const StudioPdfArchiveDialog({
    super.key,
    required this.name,
    required this.pageCount,
    required this.readBytes,
    required this.t,
    this.sourcePath,
    this.properties,
    this.initialPage = 0,
    this.isSourceCurrent,
  });

  final String name;
  final int pageCount;
  final Future<Uint8List> Function() readBytes;
  final String Function(String en, String de, String ar) t;
  final String? sourcePath;
  final PdfDocInfo? properties;
  final int initialPage;
  final bool Function()? isSourceCurrent;

  @override
  State<StudioPdfArchiveDialog> createState() => _StudioPdfArchiveDialogState();
}

class _StudioPdfArchiveDialogState extends State<StudioPdfArchiveDialog> {
  var _running = false;
  var _stopping = false;
  StudioSaveStage? _saveStage;
  var _scope = _ArchiveScope.all;
  final _range = TextEditingController();
  List<int>? _customPages;
  var _keepText = true;
  var _keepLinks = true;
  var _keepProperties = true;
  var _completed = 0;
  String? _message;
  Uint8List? _prepared;

  bool get _sourceCurrent => widget.isSourceCurrent?.call() ?? true;
  bool get _canExport => _scope != _ArchiveScope.custom || _customPages != null;
  List<int>? get _pages => switch (_scope) {
    _ArchiveScope.all => null,
    _ArchiveScope.current => [widget.initialPage],
    _ArchiveScope.custom => _customPages,
  };
  int get _total => _pages?.length ?? widget.pageCount;

  @override
  void dispose() {
    _range.dispose();
    super.dispose();
  }

  void _changeRange(String text) {
    List<int>? pages;
    final value = text.trim();
    if (value.isNotEmpty && value.length <= 4096) {
      try {
        pages = PdfToolbox.resolveRange(
          value,
          widget.pageCount,
        ).toSet().toList()..sort();
      } on ArgumentError {
        // Keep the text visible for correction.
      } on FormatException {
        // Keep the text visible for correction.
      }
    }
    _changeOption(() => _customPages = pages);
  }

  String get _stopped =>
      widget.t('Export stopped.', 'Export gestoppt.', 'توقّف التصدير.');

  String get _sourceChanged => widget.t(
    'The source PDF changed. Reopen PDF/A export to use the current document.',
    'Die Quell-PDF wurde geändert. Öffnen Sie den PDF/A-Export erneut.',
    'تغيّر ملف PDF المصدر. أعد فتح تصدير PDF/A لاستخدام المستند الحالي.',
  );

  void _changeOption(VoidCallback change) {
    setState(() {
      change();
      _prepared = null;
      _message = null;
    });
  }

  Future<void> _export() async {
    if (_running || !_canExport) return;
    if (!_sourceCurrent) {
      setState(() {
        _prepared = null;
        _message = _sourceChanged;
      });
      return;
    }
    final pageIndices = _pages;
    final total = _total;
    setState(() {
      _running = true;
      _stopping = false;
      _completed = _prepared == null ? 0 : total;
      _message = null;
    });
    final sourceStem = widget.name
        .replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '')
        .trim();
    final stem = sourceStem.isEmpty ? 'Archive' : sourceStem;
    bool shouldContinue() => mounted && !_stopping && _sourceCurrent;

    try {
      final archive =
          _prepared ??
          await studioBuildPdfArchive(
            readBytes: widget.readBytes,
            pageCount: widget.pageCount,
            pageIndices: pageIndices,
            title: stem,
            keepText: _keepText,
            keepLinks: _keepLinks,
            properties: _keepProperties ? widget.properties : null,
            shouldContinue: shouldContinue,
            onPage: (completed) {
              if (shouldContinue()) setState(() => _completed = completed);
            },
          );
      if (!mounted) return;
      if (!shouldContinue() || archive == null) {
        setState(() => _message = _stopping ? _stopped : _sourceChanged);
        return;
      }
      _prepared = archive;
      final saved = await StudioFiles.save(
        bytes: archive,
        fileName: '$stem-PDF-A.pdf',
        ensureExtension: true,
        sourcePath: widget.sourcePath,
        shouldContinue: shouldContinue,
        onStage: (stage) {
          if (mounted) setState(() => _saveStage = stage);
        },
      );
      if (!mounted) return;
      if (saved) {
        Navigator.of(context).pop();
        return;
      }
      if (!_sourceCurrent) {
        _prepared = null;
        _message = _sourceChanged;
      } else {
        _message = widget.t(
          'Archive ready. Choose a destination to save it.',
          'Archiv bereit. Wählen Sie einen Speicherort.',
          'الأرشيف جاهز. اختر وجهة لحفظه.',
        );
      }
    } on Object catch (error) {
      if (!mounted) return;
      _message = _stopping
          ? _stopped
          : !_sourceCurrent
          ? _sourceChanged
          : error is StudioExportSourceCollision
          ? widget.t(
              'Choose a different destination to keep the original PDF.',
              'Wählen Sie ein anderes Ziel, um das Original-PDF zu behalten.',
              'اختر وجهة أخرى للاحتفاظ بملف PDF الأصلي.',
            )
          : widget.t(
              'Could not export this PDF as PDF/A.',
              'Die Datei konnte nicht als PDF/A exportiert werden.',
              'تعذّر تصدير الملف بصيغة PDF/A.',
            );
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _saveStage = null;
        });
      }
    }
  }

  Widget _pageScope() {
    final t = widget.t;
    final page = widget.initialPage + 1;
    return DropdownButtonFormField<_ArchiveScope>(
      initialValue: _scope,
      isExpanded: true,
      decoration: InputDecoration(labelText: t('Pages', 'Seiten', 'الصفحات')),
      onChanged: _running
          ? null
          : (scope) {
              if (scope != null && scope != _scope) {
                _changeOption(() => _scope = scope);
              }
            },
      items: [
        DropdownMenuItem(
          value: _ArchiveScope.all,
          child: Text(t('All pages', 'Alle Seiten', 'كل الصفحات')),
        ),
        if (page >= 1 && page <= widget.pageCount)
          DropdownMenuItem(
            value: _ArchiveScope.current,
            child: Text(
              t(
                'Current page ($page)',
                'Aktuelle Seite ($page)',
                'الصفحة الحالية ($page)',
              ),
            ),
          ),
        DropdownMenuItem(
          value: _ArchiveScope.custom,
          child: Text(t('Page ranges', 'Seitenbereiche', 'نطاقات الصفحات')),
        ),
      ],
    );
  }

  String _progress() {
    final t = widget.t;
    if (_stopping) return t('Stopping…', 'Wird gestoppt…', 'جارٍ الإيقاف…');
    return switch (_saveStage) {
      StudioSaveStage.picking => t(
        'Choose a destination…',
        'Speicherort auswählen…',
        'اختر وجهة…',
      ),
      StudioSaveStage.writing => t(
        'Saving PDF/A…',
        'PDF/A wird gespeichert…',
        'جارٍ حفظ PDF/A…',
      ),
      null when _completed == _total => t(
        'Building PDF/A…',
        'PDF/A wird erstellt…',
        'جارٍ إنشاء PDF/A…',
      ),
      null => '$_completed / $_total',
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    return PopScope(
      canPop: !_running,
      child: AlertDialog(
        scrollable: true,
        title: Text(t('PDF to PDF/A', 'PDF als PDF/A', 'تحويل PDF إلى PDF/A')),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                t(
                  'Creates a PDF/A-2b with rendered pages at up to 150 dpi. Keep the source PDF for its forms, signatures, and attachments.',
                  'Erstellt eine PDF/A-2b mit Seitenbildern bis zu 150 dpi. Bewahren Sie die Quelldatei für Formulare, Signaturen und Anhänge auf.',
                  'ينشئ ملف PDF/A-2b يحتوي على صور الصفحات بدقة تصل إلى 150 نقطة في البوصة. احتفظ بملف PDF الأصلي للنماذج والتوقيعات والمرفقات.',
                ),
              ),
              if (widget.pageCount > 1) _pageScope(),
              if (_scope == _ArchiveScope.custom)
                TextField(
                  controller: _range,
                  enabled: !_running,
                  onChanged: _changeRange,
                  onSubmitted: (_) => _export(),
                  decoration: InputDecoration(
                    hintText: '1–3, 5',
                    labelText: t(
                      'Page numbers or ranges',
                      'Seitenzahlen oder Bereiche',
                      'أرقام الصفحات أو نطاقاتها',
                    ),
                    errorText: _range.text.trim().isNotEmpty && !_canExport
                        ? t(
                            'Enter pages from 1 to ${widget.pageCount}.',
                            'Seiten von 1 bis ${widget.pageCount} eingeben.',
                            'أدخل صفحات من 1 إلى ${widget.pageCount}.',
                          )
                        : null,
                    helperText: _customPages == null
                        ? null
                        : t(
                            '$_total selected',
                            '$_total ausgewählt',
                            '$_total محددة',
                          ),
                  ),
                ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                controlAffinity: ListTileControlAffinity.leading,
                value: _keepText,
                onChanged: _running
                    ? null
                    : (value) => _changeOption(() => _keepText = value ?? true),
                title: Text(
                  t(
                    'Keep selectable text',
                    'Auswählbaren Text behalten',
                    'الاحتفاظ بالنص القابل للتحديد',
                  ),
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                controlAffinity: ListTileControlAffinity.leading,
                value: _keepLinks,
                onChanged: _running
                    ? null
                    : (value) =>
                          _changeOption(() => _keepLinks = value ?? true),
                title: Text(
                  t(
                    'Keep links and bookmarks',
                    'Links und Lesezeichen behalten',
                    'الاحتفاظ بالروابط والإشارات المرجعية',
                  ),
                ),
              ),
              if (widget.properties != null)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _keepProperties,
                  onChanged: _running
                      ? null
                      : (value) => _changeOption(
                          () => _keepProperties = value ?? true,
                        ),
                  title: Text(
                    t(
                      'Keep document properties',
                      'Dokumenteigenschaften beibehalten',
                      'الاحتفاظ بخصائص المستند',
                    ),
                  ),
                ),
              if (_running) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(
                  value: _completed >= _total ? null : _completed / _total,
                ),
                const SizedBox(height: 8),
                Semantics(liveRegion: true, child: Text(_progress())),
              ],
              if (_message case final message?) ...[
                const SizedBox(height: 12),
                Semantics(liveRegion: true, child: Text(message)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saveStage != null || (_running && _stopping)
                ? null
                : _running
                ? () => setState(() => _stopping = true)
                : () => Navigator.pop(context),
            child: Text(
              _running
                  ? t('Stop', 'Stoppen', 'إيقاف')
                  : t('Cancel', 'Abbrechen', 'إلغاء'),
            ),
          ),
          FilledButton(
            autofocus: true,
            onPressed: _running || !_canExport ? null : _export,
            child: Text(t('Export', 'Exportieren', 'تصدير')),
          ),
        ],
      ),
    );
  }
}
