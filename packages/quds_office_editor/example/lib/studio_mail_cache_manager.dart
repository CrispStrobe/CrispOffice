import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_store/quds_mail_store.dart';

import 'studio_downloads_manager.dart';
import 'studio_mail_mailbox_store.dart';
import 'studio_ocr_model.dart';
import 'studio_strings.dart';

const _mib = 1024 * 1024;

String studioMailCacheLabel(StudioLanguage language) => switch (language) {
  StudioLanguage.en => 'Mail cache',
  StudioLanguage.de => 'Mail-Cache',
  StudioLanguage.ar => 'ذاكرة البريد المؤقتة',
};

class StudioMailCacheManager extends StatefulWidget {
  const StudioMailCacheManager({
    super.key,
    required this.strings,
    required this.store,
    required this.isCurrent,
    this.mailbox,
  });

  final StudioStrings strings;
  final StudioMailCacheManagerStore store;
  final bool Function() isCurrent;
  final MailMailbox? mailbox;

  @override
  State<StudioMailCacheManager> createState() => _StudioMailCacheManagerState();
}

class _StudioMailCacheManagerState extends State<StudioMailCacheManager> {
  final _form = GlobalKey<FormState>();
  final _messageLimit = TextEditingController();
  final _sizeLimit = TextEditingController();
  MailCacheUsage? _usage;
  bool _retain = true;
  bool _automatic = true;
  MailFolderOfflinePolicy? _folderPolicy;
  bool? _ocr;
  bool? _initialOcr;
  bool _busy = true;
  bool _failed = false;
  bool _loaded = false;
  bool _scanBlocked = false;

  String _text(String en, String de, String ar) =>
      switch (widget.strings.language) {
        StudioLanguage.en => en,
        StudioLanguage.de => de,
        StudioLanguage.ar => ar,
      };

  bool get _current => mounted && widget.isCurrent();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() => _run(() async {
    final policy = await widget.store.loadCachePolicy();
    if (!_current) return;
    final usage = await widget.store.loadCacheUsage();
    if (!_current) return;
    if (widget.store case final StudioMailAttachmentOcrStore store) {
      _initialOcr = _ocr = await store.loadAttachmentOcrEnabled();
      await studioOcrModel.refresh();
      if (!_current) return;
    }
    if ((widget.store, widget.mailbox) case (
      final StudioMailFolderOfflineStore folders,
      final mailbox?,
    )) {
      _folderPolicy = await folders.loadFolderOfflinePolicy(mailbox.id);
      if (!_current) return;
    }
    _retain = policy.retainBodies;
    _automatic = policy.automaticDownload;
    _messageLimit.text = '${policy.maxMessages}';
    _sizeLimit.text = '${policy.maxBytes ~/ _mib}';
    _usage = usage;
    _loaded = true;
  });

  Future<void> _run(Future<void> Function() work) async {
    if (!_current) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await work();
    } on Object {
      if (_current) _failed = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (!_current || !_form.currentState!.validate()) return;
    await _run(() async {
      final policy = MailCachePolicy(
        retainBodies: _retain,
        automaticDownload: _automatic,
        maxMessages: int.parse(_messageLimit.text),
        maxBytes: int.parse(_sizeLimit.text) * _mib,
      );
      if ((widget.store, widget.mailbox, _folderPolicy) case (
        final StudioMailFolderOfflineStore folders,
        final mailbox?,
        final folderPolicy?,
      )) {
        await folders.saveFolderOfflineSettings(
          policy,
          mailbox.id,
          folderPolicy,
          attachmentOcr: _ocr != _initialOcr ? _ocr : null,
        );
      } else if (widget.store case final StudioMailAttachmentOcrStore store
          when _ocr != _initialOcr) {
        await store.saveCachePolicyWithOcr(policy, _ocr!);
      } else {
        await widget.store.saveCachePolicy(policy);
      }
    });
    if (mounted && widget.isCurrent() && !_failed) Navigator.of(context).pop();
  }

  void _close() {
    if (!_busy) Navigator.of(context).pop();
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          _text(
            'Clear cached messages?',
            'Mail-Cache leeren?',
            'مسح ذاكرة البريد؟',
          ),
        ),
        content: Text(
          _text(
            'Remove offline copies and their indexed attachment text from this account?',
            'Offline-Kopien und deren indizierten Anhangstext für dieses Konto entfernen?',
            'حذف النسخ المحلية ونصوص المرفقات المفهرسة لهذا الحساب؟',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(widget.strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_text('Clear', 'Leeren', 'مسح')),
          ),
        ],
      ),
    );
    if (confirmed != true || !_current || _busy) return;
    await _run(() async {
      while (_current && await widget.store.evictCachedBodies() > 0) {}
      if (_current) _usage = await widget.store.loadCacheUsage();
    });
  }

  Widget _ocrScanControls(
    StudioMailAttachmentOcrStore store,
  ) => ValueListenableBuilder<StudioMailOcrScan?>(
    valueListenable: store.attachmentOcrScan,
    builder: (context, scan, _) {
      final running = scan?.state == StudioMailOcrScanState.running;
      final format = MaterialLocalizations.of(context).formatDecimal;
      final status = switch (scan?.state) {
        StudioMailOcrScanState.running => _text(
          'Scanning saved attachments…',
          'Gespeicherte Anhänge werden geprüft…',
          'جارٍ فحص المرفقات المحفوظة…',
        ),
        StudioMailOcrScanState.complete => _text(
          'Scan complete',
          'Scan abgeschlossen',
          'اكتمل الفحص',
        ),
        StudioMailOcrScanState.stopped => _text(
          'Scan stopped',
          'Scan angehalten',
          'تم إيقاف الفحص',
        ),
        StudioMailOcrScanState.failed => _text(
          'Scan could not finish',
          'Scan konnte nicht abgeschlossen werden',
          'تعذر إكمال الفحص',
        ),
        null => null,
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton(
            onPressed: running
                ? store.cancelAttachmentOcr
                : !_current ||
                      _busy ||
                      !_retain ||
                      _ocr != true ||
                      _initialOcr != true ||
                      !studioOcrModel.mailInstalled
                ? null
                : () {
                    if (!_current) return;
                    final started = store.startAttachmentOcrScan();
                    setState(() => _scanBlocked = !started);
                  },
            child: Text(
              running
                  ? _text(
                      'Stop attachment scan',
                      'Scan anhalten',
                      'إيقاف فحص المرفقات',
                    )
                  : _text(
                      'Scan saved attachments',
                      'Gespeicherte Anhänge prüfen',
                      'فحص المرفقات المحفوظة',
                    ),
            ),
          ),
          if (scan != null && status != null)
            Text(
              _text(
                '$status · ${format(scan.messages)} messages checked · ${format(scan.indexed)} attachments indexed',
                '$status · ${format(scan.messages)} Nachrichten geprüft · ${format(scan.indexed)} Anhänge indiziert',
                '$status · فُحصت ${format(scan.messages)} رسالة · فُهرس ${format(scan.indexed)} مرفق',
              ),
            ),
          if (scan != null && scan.withoutText > 0)
            Text(
              _text(
                '${format(scan.withoutText)} attachments produced no text',
                '${format(scan.withoutText)} Anhänge ergaben keinen Text',
                'لم ينتج عن ${format(scan.withoutText)} مرفق أي نص',
              ),
            ),
          if (_scanBlocked)
            Text(
              _text(
                'An attachment scan is already running.',
                'Ein Anhangsscan läuft bereits.',
                'هناك فحص للمرفقات قيد التشغيل بالفعل.',
              ),
            ),
        ],
      );
    },
  );

  Widget _limit(TextEditingController controller, String label, int maximum) =>
      TextFormField(
        controller: controller,
        enabled: !_busy,
        decoration: InputDecoration(labelText: label, helperText: '1–$maximum'),
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        validator: (value) {
          final number = int.tryParse(value ?? '');
          return number == null || number < 1 || number > maximum
              ? _text(
                  'Enter a number in range',
                  'Zahl im Bereich eingeben',
                  'أدخل رقمًا ضمن النطاق',
                )
              : null;
        },
        onFieldSubmitted: _busy ? null : (_) => _save(),
      );

  String _folderRuleLabel(MailFolderOfflinePolicy policy) => switch (policy) {
    MailFolderOfflinePolicy.accountDefault => _text(
      'Account default',
      'Kontostandard',
      'إعداد الحساب الافتراضي',
    ),
    MailFolderOfflinePolicy.manual => _text(
      'Manual downloads',
      'Nur manuell herunterladen',
      'التنزيل اليدوي',
    ),
    MailFolderOfflinePolicy.days30 => _text(
      'Last 30 days',
      'Letzte 30 Tage',
      'آخر ٣٠ يومًا',
    ),
    MailFolderOfflinePolicy.days90 => _text(
      'Last 90 days',
      'Letzte 90 Tage',
      'آخر ٩٠ يومًا',
    ),
    MailFolderOfflinePolicy.days365 => _text(
      'Last year',
      'Letztes Jahr',
      'آخر سنة',
    ),
    MailFolderOfflinePolicy.allDates => _text(
      'All dates',
      'Alle Zeiträume',
      'كل التواريخ',
    ),
  };

  Widget _folderRule(MailFolderOfflinePolicy policy) =>
      DropdownButtonFormField<MailFolderOfflinePolicy>(
        initialValue: policy,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: _text(
            'Automatic downloads in this folder',
            'Automatische Downloads in diesem Ordner',
            'التنزيل التلقائي في هذا المجلد',
          ),
          helperText: widget.mailbox?.displayName,
        ),
        items: [
          for (final option in MailFolderOfflinePolicy.values)
            DropdownMenuItem(
              value: option,
              child: Text(_folderRuleLabel(option)),
            ),
        ],
        onChanged: _busy || !_retain || !_automatic
            ? null
            : (value) => setState(() => _folderPolicy = value),
      );

  String _size(int bytes) => bytes == 0
      ? '0 B'
      : bytes < _mib
      ? '${(bytes / 1024).toStringAsFixed(1)} KiB'
      : '${(bytes / _mib).toStringAsFixed(1)} MiB';

  @override
  void dispose() {
    _messageLimit.dispose();
    _sizeLimit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
    child: _dialog(context),
  );

  Widget _dialog(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(studioMailCacheLabel(widget.strings.language)),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_busy) const LinearProgressIndicator(),
                if (_usage case final usage?) ...[
                  Text(
                    _text(
                      'Cached messages · ${MaterialLocalizations.of(context).formatDecimal(usage.messages)}',
                      'Zwischengespeicherte Nachrichten · ${MaterialLocalizations.of(context).formatDecimal(usage.messages)}',
                      'الرسائل المخزنة · ${MaterialLocalizations.of(context).formatDecimal(usage.messages)}',
                    ),
                  ),
                  Text(
                    _text(
                      'Cache · ${_size(usage.bytes)} · Attachment index · ${_size(usage.attachmentIndexBytes)}',
                      'Cache · ${_size(usage.bytes)} · Anhangsindex · ${_size(usage.attachmentIndexBytes)}',
                      'الذاكرة المؤقتة · ${_size(usage.bytes)} · فهرس المرفقات · ${_size(usage.attachmentIndexBytes)}',
                    ),
                  ),
                ],
                if (_loaded) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      _text(
                        'Keep offline copies',
                        'Offline-Kopien behalten',
                        'الاحتفاظ بنسخ محلية',
                      ),
                    ),
                    value: _retain,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _retain = value),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      _text(
                        'Download while browsing',
                        'Beim Durchsehen herunterladen',
                        'التنزيل أثناء التصفح',
                      ),
                    ),
                    value: _automatic,
                    onChanged: _busy || !_retain
                        ? null
                        : (value) => setState(() => _automatic = value),
                  ),
                  if (_folderPolicy case final policy?) _folderRule(policy),
                  if (_ocr != null && (studioOcrModel.available || _ocr!))
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        _text(
                          'Recognize attachment text',
                          'Text in Anhängen erkennen',
                          'التعرّف على نص المرفقات',
                        ),
                      ),
                      subtitle: Text(
                        _text(
                          'Recognize text in cached images and scanned PDFs on this device.',
                          'Text in gespeicherten Bildern und gescannten PDFs auf diesem Gerät erkennen.',
                          'التعرّف على النص في الصور وملفات PDF الممسوحة المخزنة على هذا الجهاز.',
                        ),
                      ),
                      value: _ocr!,
                      onChanged:
                          _busy ||
                              (!studioOcrModel.mailInstalled && !_ocr!) ||
                              (!_retain && !_ocr!)
                          ? null
                          : (value) => setState(() => _ocr = value),
                    ),
                  if (_ocr != null && studioOcrModel.available)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                await showStudioDownloadsManager(
                                  context,
                                  language: widget.strings.language,
                                );
                                if (_current) setState(() {});
                              },
                        child: Text(
                          _text(
                            'OCR models…',
                            'OCR-Modelle…',
                            'نماذج التعرّف الضوئي…',
                          ),
                        ),
                      ),
                    ),
                  if (widget.store case final StudioMailAttachmentOcrStore store
                      when studioOcrModel.mailInstalled && _initialOcr == true)
                    _ocrScanControls(store),
                  _limit(
                    _messageLimit,
                    _text(
                      'Maximum messages',
                      'Höchstzahl Nachrichten',
                      'الحد الأقصى للرسائل',
                    ),
                    100000,
                  ),
                  _limit(
                    _sizeLimit,
                    _text(
                      'Maximum cache size (MiB)',
                      'Maximale Cache-Größe (MiB)',
                      'أقصى حجم للذاكرة المؤقتة (MiB)',
                    ),
                    1024,
                  ),
                ],
                if (_failed)
                  Text(
                    _text(
                      'Could not update the mail cache.',
                      'Der Mail-Cache konnte nicht aktualisiert werden.',
                      'تعذر تحديث ذاكرة البريد.',
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if ((_usage?.messages ?? 0) > 0)
          TextButton(
            onPressed: _busy ? null : _clear,
            child: Text(_text('Clear cache…', 'Cache leeren…', 'مسح الذاكرة…')),
          ),
        TextButton(
          autofocus: !_loaded,
          onPressed: _busy ? null : _close,
          child: Text(widget.strings.close),
        ),
        if (_loaded)
          FilledButton(
            autofocus: true,
            onPressed: _busy ? null : _save,
            child: Text(widget.strings.save),
          ),
      ],
    ),
  );
}
