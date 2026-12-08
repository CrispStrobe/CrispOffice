import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:quds_office_editor/quds_office_editor.dart' show PdfDocInfo;

import 'studio_files.dart';
import 'studio_pdf_archive.dart';

class StudioPdfArchiveDialog extends StatefulWidget {
  const StudioPdfArchiveDialog({
    super.key,
    required this.name,
    required this.pageCount,
    required this.readBytes,
    required this.t,
    this.sourcePath,
    this.properties,
  });

  final String name;
  final int pageCount;
  final Future<Uint8List> Function() readBytes;
  final String Function(String en, String de, String ar) t;
  final String? sourcePath;
  final PdfDocInfo? properties;

  @override
  State<StudioPdfArchiveDialog> createState() => _StudioPdfArchiveDialogState();
}

class _StudioPdfArchiveDialogState extends State<StudioPdfArchiveDialog> {
  var _running = false;
  var _stopping = false;
  var _saving = false;
  var _keepText = true;
  var _keepLinks = true;
  var _keepProperties = true;
  var _completed = 0;
  String? _message;
  Uint8List? _prepared;

  void _changeOption(VoidCallback change) {
    setState(() {
      change();
      _prepared = null;
      _message = null;
    });
  }

  Future<void> _export() async {
    if (_running) return;
    setState(() {
      _running = true;
      _stopping = false;
      _completed = _prepared == null ? 0 : widget.pageCount;
      _message = null;
    });
    final stem = widget.name.replaceFirst(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );
    try {
      final archive =
          _prepared ??
          await studioBuildPdfArchive(
            readBytes: widget.readBytes,
            pageCount: widget.pageCount,
            title: stem,
            keepText: _keepText,
            keepLinks: _keepLinks,
            properties: _keepProperties ? widget.properties : null,
            shouldContinue: () => mounted && !_stopping,
            onPage: (completed) => setState(() => _completed = completed),
          );
      if (!mounted) return;
      if (_stopping || archive == null) {
        setState(
          () => _message = widget.t(
            'Export stopped.',
            'Export gestoppt.',
            'توقّف التصدير.',
          ),
        );
        return;
      }
      setState(() {
        _prepared = archive;
        _saving = true;
      });
      final saved = await StudioFiles.save(
        bytes: archive,
        fileName: '$stem-PDF-A.pdf',
        ensureExtension: true,
        sourcePath: widget.sourcePath,
        shouldContinue: () => mounted && !_stopping,
      );
      if (saved && mounted) Navigator.of(context).pop();
    } on Object catch (error) {
      if (mounted && !_stopping) {
        setState(
          () => _message = error is StudioExportSourceCollision
              ? widget.t(
                  'Choose a different destination to keep the original PDF.',
                  'Wählen Sie ein anderes Ziel, um das Original-PDF zu behalten.',
                  'اختر وجهة أخرى للاحتفاظ بملف PDF الأصلي.',
                )
              : widget.t(
                  'Could not export this PDF as PDF/A.',
                  'Die Datei konnte nicht als PDF/A exportiert werden.',
                  'تعذّر تصدير الملف بصيغة PDF/A.',
                ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _saving = false;
        });
      }
    }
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
                  value: _completed >= widget.pageCount
                      ? null
                      : _completed / widget.pageCount,
                ),
                const SizedBox(height: 8),
                Text(
                  _saving
                      ? t(
                          'Saving PDF/A…',
                          'PDF/A wird gespeichert…',
                          'جارٍ حفظ PDF/A…',
                        )
                      : '$_completed / ${widget.pageCount}',
                ),
              ],
              if (_message case final message?) ...[
                const SizedBox(height: 12),
                Text(message),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving || (_running && _stopping)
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
            onPressed: _running ? null : _export,
            child: Text(t('Export', 'Exportieren', 'تصدير')),
          ),
        ],
      ),
    );
  }
}
