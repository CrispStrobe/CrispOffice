import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

import 'studio_downloads_manager.dart';
import 'studio_files.dart';
import 'studio_ocr_model.dart';
import 'studio_pdf_ocr_xlsx.dart';
import 'studio_strings.dart';

class StudioPdfOcrDialog extends StatefulWidget {
  const StudioPdfOcrDialog({
    super.key,
    required this.model,
    required this.language,
    required this.name,
    required this.pageCount,
    required this.currentPage,
    required this.readBytes,
    this.sourcePath,
    this.archivalProfile,
    this.searchableCopyAllowed = true,
  });

  final StudioOcrModel model;
  final StudioLanguage language;
  final String name;
  final int pageCount;
  final int currentPage;
  final Future<Uint8List> Function() readBytes;
  final String? sourcePath;
  final String? archivalProfile;
  final bool searchableCopyAllowed;

  @override
  State<StudioPdfOcrDialog> createState() => _StudioPdfOcrDialogState();
}

typedef _RecognizedTable = ({
  int page,
  int number,
  String text,
  StudioPdfOcrTableLayout? layout,
});

class _StudioPdfOcrDialogState extends State<StudioPdfOcrDialog> {
  late final _pages = TextEditingController(text: '${widget.currentPage + 1}');
  final _output = TextEditingController();
  final _recognized = <int, String>{};
  final _positioned = <int, List<PdfOcrLine>>{};
  final _tables = <_RecognizedTable>[];
  Uint8List? _snapshot;
  String? _packageId;
  String? _message;
  var _loading = true;
  var _running = false;
  var _stopped = false;
  var _saving = false;
  var _forceRaster = false;
  var _includeTextTables = false;
  Object? _scan;
  var _failed = 0;
  var _done = 0;
  var _total = 0;

  String _t(String en, String de, String ar) => switch (widget.language) {
    StudioLanguage.en => en,
    StudioLanguage.de => de,
    StudioLanguage.ar => ar,
  };

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    try {
      await widget.model.refresh();
    } on Object {
      if (mounted) {
        _message = _t(
          'Could not read the installed models.',
          'Die installierten Modelle konnten nicht gelesen werden.',
          'تعذّرت قراءة النماذج المثبتة.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    if (_running) widget.model.cancelRecognition(this);
    _pages.dispose();
    _output.dispose();
    super.dispose();
  }

  Future<void> _run(String packageId) async {
    if (_running || _saving || widget.model.busy || widget.model.scanReserved) {
      return;
    }
    final List<int> pages;
    try {
      pages = PdfToolbox.resolveRange(
        _pages.text,
        widget.pageCount,
      ).toSet().toList()..sort();
    } on ArgumentError {
      setState(
        () => _message = _t(
          'Enter pages between 1 and ${widget.pageCount}.',
          'Seiten zwischen 1 und ${widget.pageCount} eingeben.',
          'أدخل صفحات من ١ إلى ${widget.pageCount}.',
        ),
      );
      return;
    }
    final scan = _scan = Object();
    final pending = pages.toSet();
    setState(() {
      _running = true;
      _stopped = false;
      _message = null;
      _done = 0;
      _failed = 0;
      _total = pages.length;
      _recognized.clear();
      _positioned.clear();
      _tables.clear();
      _snapshot = null;
      _output.clear();
    });
    try {
      await widget.model.recognizePdf(
        readBytes: () async {
          final bytes = await widget.readBytes();
          if (mounted && identical(scan, _scan) && !_stopped) _snapshot = bytes;
          return bytes;
        },
        packageId: packageId,
        pages: pages,
        owner: this,
        forceRaster: _forceRaster,
        includeTextTables: _includeTextTables,
        onPage: (page, result) {
          if (!mounted ||
              !identical(scan, _scan) ||
              _stopped ||
              !pending.remove(page)) {
            return;
          }
          final text = result?.text;
          if (widget.searchableCopyAllowed &&
              result != null &&
              result.lines.isNotEmpty) {
            _positioned[page] = result.lines;
          }
          if (result != null) {
            for (final (index, table) in result.tables.indexed) {
              _tables.add((
                page: page + 1,
                number: index + 1,
                text: table,
                layout: index < result.tableLayouts.length
                    ? result.tableLayouts[index]
                    : null,
              ));
            }
          }
          if (text != null && text.trim().isNotEmpty) {
            final number = page + 1;
            _recognized[page] =
                '${_t('Page $number', 'Seite $number', 'صفحة $number')}\n$text';
          }
          setState(() {
            _done++;
            if (result == null) _failed++;
          });
        },
      );
      if (mounted) {
        final unreadable = _failed + pending.length;
        _message = _stopped
            ? _t(
                'Stopped after $_done of $_total pages.',
                'Nach $_done von $_total Seiten gestoppt.',
                'توقفت بعد $_done من $_total صفحة.',
              )
            : unreadable > 0
            ? _t(
                'Processed ${_total - unreadable} of $_total pages. $unreadable could not be read.',
                '${_total - unreadable} von $_total Seiten verarbeitet. $unreadable konnten nicht gelesen werden.',
                'تمت معالجة ${_total - unreadable} من $_total صفحة. تعذّرت قراءة $unreadable.',
              )
            : _recognized.isEmpty
            ? _t(
                'No text was found on the selected pages.',
                'Auf den ausgewählten Seiten wurde kein Text erkannt.',
                'لم يُعثر على نص في الصفحات المحددة.',
              )
            : _t(
                'Processed $_done pages.',
                '$_done Seiten verarbeitet.',
                'تمت معالجة $_done صفحة.',
              );
      }
    } on Object {
      if (mounted) {
        _message = _t(
          'Text recognition could not finish.',
          'Die Texterkennung konnte nicht abgeschlossen werden.',
          'تعذّر إكمال التعرّف على النص.',
        );
      }
    } finally {
      if (mounted) {
        _scan = null;
        if (_positioned.isEmpty) _snapshot = null;
        _output.text = [
          for (final page in pages) ?_recognized[page],
        ].join('\n\n');
        _tables.sort((a, b) {
          final page = a.page.compareTo(b.page);
          return page == 0 ? a.number.compareTo(b.number) : page;
        });
        setState(() => _running = false);
      }
    }
  }

  Future<void> _save({
    bool pdf = false,
    _RecognizedTable? table,
    bool workbook = false,
  }) async {
    if (_saving || _running) return;
    setState(() => _saving = true);
    try {
      final stem = widget.name.replaceFirst(
        RegExp(r'\.pdf$', caseSensitive: false),
        '',
      );
      final Uint8List bytes;
      final String fileName;
      if (pdf) {
        await StudioFiles.installBundledAssets();
        final font = StudioFiles.bundledFont('LiberationSans-Regular.ttf');
        if (font == null) throw StateError('OCR font unavailable');
        final source = _snapshot!;
        bytes = await compute(_writeSearchableCopy, (
          source: source,
          lines: _positioned,
          font: font,
        ));
        if (bytes.length == source.length) {
          if (mounted) {
            setState(
              () => _message = _t(
                'No usable text positions are available for a searchable copy.',
                'Für eine durchsuchbare Kopie fehlen nutzbare Textpositionen.',
                'لا تتوفر مواضع نصية صالحة لإنشاء نسخة قابلة للبحث.',
              ),
            );
          }
          return;
        }
        fileName = '$stem-searchable.pdf';
      } else if (table != null) {
        bytes = workbook
            ? await compute(_writeTableWorkbook, table)
            : utf8.encode('${normalizeOcrTableTsv(table.text)}\n');
        final extension = workbook ? 'xlsx' : 'tsv';
        fileName = '$stem-page-${table.page}-table-${table.number}.$extension';
      } else {
        bytes = utf8.encode(_output.text);
        fileName = '$stem-ocr.txt';
      }
      if (!mounted) return;
      final saved = await StudioFiles.save(
        bytes: bytes,
        fileName: fileName,
        ensureExtension: true,
        sourcePath: pdf ? widget.sourcePath : null,
      );
      if (mounted && saved) {
        setState(
          () => _message = _t(
            'Saved $fileName.',
            '$fileName gespeichert.',
            'تم حفظ $fileName.',
          ),
        );
      }
    } on StudioExportSourceCollision {
      if (mounted) {
        setState(
          () => _message = _t(
            'Choose a different file for the searchable copy.',
            'Wählen Sie für die durchsuchbare Kopie eine andere Datei.',
            'اختر ملفًا آخر للنسخة القابلة للبحث.',
          ),
        );
      }
    } on Object {
      if (mounted) {
        _message = _t(
          'Could not save the OCR result.',
          'Das OCR-Ergebnis konnte nicht gespeichert werden.',
          'تعذّر حفظ نتيجة التعرّف على النص.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _tableExportMenu({required bool workbook}) {
    final format = workbook ? 'XLSX' : 'TSV';
    final label = _t('Save $format…', '$format speichern…', 'حفظ $format…');
    return PopupMenuButton<_RecognizedTable>(
      key: ValueKey(workbook ? 'pdf-ocr-save-xlsx' : 'pdf-ocr-save-table'),
      enabled: !_saving,
      tooltip: _t(
        'Save table as $format',
        'Tabelle als $format speichern',
        'حفظ الجدول بصيغة $format',
      ),
      onSelected: (table) => _save(table: table, workbook: workbook),
      itemBuilder: (context) => [
        for (final table in _tables)
          PopupMenuItem(
            value: table,
            child: Text(
              _t(
                'Page ${table.page} · Table ${table.number}',
                'Seite ${table.page} · Tabelle ${table.number}',
                'الصفحة ${table.page} · الجدول ${table.number}',
              ),
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(label),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final installed = widget.model.packages
          .where(
            (package) =>
                package.availableForPdf &&
                widget.model.packageInstalled(package.id),
          )
          .toList();
      final selected =
          installed.where((pack) => pack.id == _packageId).firstOrNull ??
          installed.where((pack) => pack.id == 'pp-ocr-v6-tiny').firstOrNull ??
          installed.where((pack) => pack.id == 'pp-ocr-v6-small').firstOrNull ??
          installed.firstOrNull;
      final ready = !_loading && !_running && !_saving && !widget.model.busy;
      final canRun = ready && selected != null && !widget.model.scanReserved;
      final hasText = _output.text.isNotEmpty;
      final theme = Theme.of(context);
      return PopScope(
        canPop: !_running && !_saving,
        child: AlertDialog(
          title: Text(
            _t('Recognize text', 'Text erkennen', 'التعرّف على النص'),
          ),
          content: SizedBox(
            width: 540,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_loading)
                    const LinearProgressIndicator()
                  else if (!widget.model.available)
                    Text(
                      _t(
                        'Local OCR is unavailable in this build.',
                        'Lokale Texterkennung ist in dieser Version nicht verfügbar.',
                        'التعرّف المحلي على النص غير متاح في هذا الإصدار.',
                      ),
                    )
                  else ...[
                    if (installed.isEmpty)
                      Text(
                        _t(
                          'Install an OCR model to get started.',
                          'Installieren Sie ein Modell für die Texterkennung.',
                          'ثبّت نموذجاً للتعرّف على النص للبدء.',
                        ),
                      )
                    else
                      DropdownButton<String>(
                        key: const ValueKey('pdf-ocr-model'),
                        isExpanded: true,
                        value: selected?.id,
                        items: [
                          for (final pack in installed)
                            DropdownMenuItem(
                              value: pack.id,
                              child: Text(
                                pack.title,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: ready
                            ? (id) => setState(() => _packageId = id)
                            : null,
                      ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: ready
                            ? () => showStudioDownloadsManager(
                                context,
                                language: widget.language,
                                ocrModel: widget.model,
                                ocrOnly: true,
                              )
                            : null,
                        icon: const Icon(Icons.download_outlined),
                        label: Text(
                          _t(
                            'Manage OCR models',
                            'OCR-Modelle verwalten',
                            'إدارة نماذج التعرّف على النص',
                          ),
                        ),
                      ),
                    ),
                    if (selected != null) ...[
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('pdf-ocr-pages'),
                        controller: _pages,
                        enabled: ready,
                        decoration: InputDecoration(
                          labelText: _t('Pages', 'Seiten', 'الصفحات'),
                          helperText: _t(
                            'Example: 1-3, 5. Leave empty for all pages.',
                            'Beispiel: 1-3, 5. Leer lassen für alle Seiten.',
                            'مثال: 1-3, 5. اترك الحقل فارغاً لكل الصفحات.',
                          ),
                        ),
                        onSubmitted: canRun
                            ? (_) => unawaited(_run(selected.id))
                            : null,
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        visualDensity: VisualDensity.compact,
                        value: _forceRaster,
                        onChanged: ready
                            ? (value) =>
                                  setState(() => _forceRaster = value ?? false)
                            : null,
                        title: Text(
                          _t(
                            'Also OCR pages with selectable text',
                            'Auch Seiten mit auswählbarem Text erkennen',
                            'تعرّف أيضًا على الصفحات التي تحتوي على نص قابل للتحديد',
                          ),
                        ),
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        visualDensity: VisualDensity.compact,
                        value: _includeTextTables,
                        onChanged: ready
                            ? (value) => setState(
                                () => _includeTextTables = value ?? false,
                              )
                            : null,
                        title: Text(
                          _t(
                            'Include text-only borderless tables',
                            'Auch rahmenlose Tabellen mit reinem Text erkennen',
                            'تضمين الجداول النصية بلا حدود',
                          ),
                        ),
                      ),
                    ],
                    if (!_running && widget.model.scanReserved)
                      Text(
                        _t(
                          'Text recognition is in use.',
                          'Die Texterkennung wird gerade verwendet.',
                          'التعرّف على النص قيد الاستخدام.',
                        ),
                      ),
                  ],
                  if (_running) ...[
                    const SizedBox(height: 16),
                    LinearProgressIndicator(
                      value: _done > 0 ? _done / _total : null,
                    ),
                    Text('$_done / $_total', textAlign: TextAlign.end),
                  ],
                  if (_message case final message?) ...[
                    const SizedBox(height: 12),
                    Text(message, style: theme.textTheme.bodySmall),
                  ],
                  if (hasText && !widget.searchableCopyAllowed) ...[
                    const SizedBox(height: 8),
                    Text(
                      _t(
                        'This PDF permits text export only.',
                        'Bei dieser PDF-Datei ist nur der Textexport möglich.',
                        'يمكن تصدير نص هذا الملف فقط.',
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  if (!_running && _positioned.isNotEmpty)
                    if (widget.archivalProfile case final profile?) ...[
                      const SizedBox(height: 8),
                      Text(
                        _t(
                          'This file declares $profile. Validate the searchable copy before archiving.',
                          'Diese Datei deklariert $profile. Prüfen Sie die durchsuchbare Kopie vor der Archivierung.',
                          'يعلن هذا الملف عن $profile. تحقّق من النسخة القابلة للبحث قبل الأرشفة.',
                        ),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  if (hasText) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      height: math.min(
                        MediaQuery.sizeOf(context).height * .32,
                        320,
                      ),
                      child: TextField(
                        key: const ValueKey('pdf-ocr-result'),
                        controller: _output,
                        readOnly: true,
                        expands: true,
                        maxLines: null,
                        textAlignVertical: TextAlignVertical.top,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 4,
              children: [
                if (hasText) ...[
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => Clipboard.setData(
                            ClipboardData(text: _output.text),
                          ),
                    child: Text(_t('Copy text', 'Text kopieren', 'نسخ النص')),
                  ),
                  TextButton(
                    onPressed: _saving ? null : () => _save(),
                    child: Text(
                      _t('Save text…', 'Text speichern…', 'حفظ النص…'),
                    ),
                  ),
                ],
                if (!_running && _tables.isNotEmpty) ...[
                  _tableExportMenu(workbook: false),
                  _tableExportMenu(workbook: true),
                ],
                if (!_running && _snapshot != null && _positioned.isNotEmpty)
                  FilledButton.tonal(
                    key: const ValueKey('pdf-ocr-save-searchable'),
                    onPressed: _saving ? null : () => _save(pdf: true),
                    child: Text(
                      _t(
                        'Save searchable PDF…',
                        'Durchsuchbare PDF speichern…',
                        'حفظ PDF قابل للبحث…',
                      ),
                    ),
                  ),
                TextButton(
                  onPressed: _saving || (_running && _stopped)
                      ? null
                      : () {
                          if (_running) {
                            setState(() => _stopped = true);
                            widget.model.cancelRecognition(this);
                          } else {
                            Navigator.of(context).pop();
                          }
                        },
                  child: Text(
                    _running
                        ? _t('Stop', 'Stoppen', 'إيقاف')
                        : _t('Close', 'Schließen', 'إغلاق'),
                  ),
                ),
                if (!_running)
                  FilledButton(
                    key: const ValueKey('pdf-ocr-run'),
                    onPressed: canRun ? () => _run(selected.id) : null,
                    child: Text(_t('Recognize', 'Erkennen', 'تعرّف')),
                  ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

Uint8List _writeSearchableCopy(
  ({Uint8List source, Map<int, List<PdfOcrLine>> lines, SfntFont font}) input,
) => PdfOcrTextLayer.write(input.source, input.lines, font: input.font);

Uint8List _writeTableWorkbook(_RecognizedTable table) => buildOcrTableXlsx(
  table.text,
  merges: table.layout?.merges ?? const [],
  rightToLeft: table.layout?.rightToLeft ?? false,
);
