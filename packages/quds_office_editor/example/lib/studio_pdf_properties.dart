import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quds_office_engine/pdf_file.dart'
    show PdfConformanceInspection, PdfDocInfo, PdfFile;

import 'studio_pdf_standards.dart';
import 'studio_pdf_signatures.dart';

typedef _Translate = String Function(String, String, String);

/// The complete editable metadata after confirmation. Empty values clear a field.
typedef StudioPdfPropertiesEdit = ({
  String title,
  String author,
  String subject,
  String keywords,
  String creator,
  String language,
});

/// Shows PDF metadata and file details. A successful edit closes the dialog.
/// If the apply callback fails, the entered values stay available for retry.
Future<void> showStudioPdfProperties(
  BuildContext context, {
  required PdfFile file,
  required bool canEdit,
  required String Function(String, String, String) t,
  String? fileName,
  String? language,
  bool showStandards = false,
  FutureOr<void> Function(StudioPdfPropertiesEdit)? onApply,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _PdfPropertiesDialog(
    file: file,
    canEdit: canEdit,
    t: t,
    fileName: fileName,
    language: language,
    showStandards: showStandards,
    onApply: onApply,
  ),
);

enum _PdfPropertiesTab { metadata, details, standards, signatures, xmp }

enum _PdfMetadataField { title, author, subject, keywords, creator, language }

class _PdfPropertiesDialog extends StatefulWidget {
  const _PdfPropertiesDialog({
    required this.file,
    required this.canEdit,
    required this.t,
    required this.fileName,
    required this.language,
    required this.showStandards,
    required this.onApply,
  });

  final PdfFile file;
  final bool canEdit;
  final _Translate t;
  final String? fileName;
  final String? language;
  final bool showStandards;
  final FutureOr<void> Function(StudioPdfPropertiesEdit)? onApply;

  @override
  State<_PdfPropertiesDialog> createState() => _PdfPropertiesDialogState();
}

class _PdfPropertiesDialogState extends State<_PdfPropertiesDialog>
    with SingleTickerProviderStateMixin {
  late final _hasSignatureFields = widget.file.form.fields.any(
    (field) => field.type == 'Sig',
  );
  late final _availableTabs = [
    for (final tab in _PdfPropertiesTab.values)
      if (tab != _PdfPropertiesTab.signatures || _hasSignatureFields) tab,
  ];
  late final _tabs = TabController(
    length: _availableTabs.length,
    vsync: this,
    initialIndex: _availableTabs.indexOf(_currentTab),
  )..addListener(_tabChanged);
  late _PdfPropertiesTab _currentTab = widget.showStandards
      ? _PdfPropertiesTab.standards
      : _PdfPropertiesTab.metadata;

  late final PdfDocInfo _info = widget.file.info;
  late final _standards = PdfConformanceInspection.inspect(widget.file);
  late final String _xmp = widget.file.documentXmp;
  late final _initial = <_PdfMetadataField, String>{
    _PdfMetadataField.title: _info.title,
    _PdfMetadataField.author: _info.author,
    _PdfMetadataField.subject: _info.subject,
    _PdfMetadataField.keywords: _info.keywords,
    _PdfMetadataField.creator: _info.creator,
    _PdfMetadataField.language: widget.language ?? _info.language,
  };
  late final _fields = <_PdfMetadataField, TextEditingController>{
    for (final entry in _initial.entries)
      entry.key: TextEditingController(text: entry.value),
  };

  bool _applying = false;
  bool _showValidation = false;
  bool _xmpCopied = false;
  String? _error;
  String? _copyError;

  bool get _editable => widget.canEdit && widget.onApply != null;
  bool get _copyAllowed => widget.file.permissions?.canCopy ?? true;

  @override
  void dispose() {
    _tabs.dispose();
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _tabChanged() {
    final tab = _availableTabs[_tabs.index];
    if (tab == _currentTab) return;
    setState(() {
      _currentTab = tab;
      _xmpCopied = false;
      _copyError = null;
    });
  }

  String _value(_PdfMetadataField field) {
    final value = _fields[field]!.text;
    if (field == _PdfMetadataField.language && value != _initial[field]) {
      return value.trim();
    }
    return value;
  }

  String? _fieldError(_PdfMetadataField field, String value) {
    final t = widget.t;
    if (value == _initial[field]) return null;
    if (field == _PdfMetadataField.language) {
      return PdfDocInfo.isValidLanguage(value)
          ? null
          : t(
              'Enter a language tag such as en-US.',
              'Geben Sie ein Sprachkürzel wie de-DE ein.',
              'أدخل وسم لغة مثل ar-SA.',
            );
    }
    if (value.length > PdfDocInfo.maxTextLength) {
      return t(
        'The text is too long.',
        'Der Text ist zu lang.',
        'النص طويل جدًا.',
      );
    }
    return PdfDocInfo.isValidText(value)
        ? null
        : t(
            'Remove unsupported control characters.',
            'Entfernen Sie nicht unterstützte Steuerzeichen.',
            'أزل محارف التحكم غير المدعومة.',
          );
  }

  Future<void> _apply() async {
    if (!_editable || _applying) return;
    final values = <_PdfMetadataField, String>{
      for (final field in _PdfMetadataField.values) field: _value(field),
    };
    if (values.entries.every((entry) => entry.value == _initial[entry.key])) {
      Navigator.pop(context);
      return;
    }
    if (values.entries.any(
      (entry) => _fieldError(entry.key, entry.value) != null,
    )) {
      setState(() => _showValidation = true);
      _tabs.animateTo(_PdfPropertiesTab.metadata.index);
      return;
    }
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      await widget.onApply!((
        title: values[_PdfMetadataField.title]!,
        author: values[_PdfMetadataField.author]!,
        subject: values[_PdfMetadataField.subject]!,
        keywords: values[_PdfMetadataField.keywords]!,
        creator: values[_PdfMetadataField.creator]!,
        language: values[_PdfMetadataField.language]!,
      ));
    } on Object {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _error = widget.t(
          'Changes could not be applied.',
          'Die Änderungen konnten nicht übernommen werden.',
          'تعذّر تطبيق التغييرات.',
        );
      });
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _copyXmp() async {
    if (!_copyAllowed || _xmp.isEmpty) return;
    try {
      await Clipboard.setData(ClipboardData(text: _xmp));
      if (!mounted || _currentTab != _PdfPropertiesTab.xmp) return;
      setState(() {
        _xmpCopied = true;
        _copyError = null;
      });
    } on PlatformException {
      _showCopyError();
    } on MissingPluginException {
      _showCopyError();
    }
  }

  void _showCopyError() {
    if (!mounted || _currentTab != _PdfPropertiesTab.xmp) return;
    setState(() {
      _xmpCopied = false;
      _copyError = widget.t(
        'XMP could not be copied.',
        'XMP konnte nicht kopiert werden.',
        'تعذّر نسخ XMP.',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final name = widget.fileName;
    return PopScope(
      canPop: !_applying,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: SizedBox(
          width: _hasSignatureFields ? 660 : 580,
          height: 610,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t(
                        'Document Properties',
                        'Dokumenteigenschaften',
                        'خصائص المستند',
                      ),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (name != null && name.isNotEmpty)
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              _tabBar(),
              Expanded(
                child: switch (_currentTab) {
                  _PdfPropertiesTab.metadata => _metadata(),
                  _PdfPropertiesTab.details => _details(),
                  _PdfPropertiesTab.standards => StudioPdfStandards(
                    report: _standards,
                    t: t,
                    copyAllowed: _copyAllowed,
                  ),
                  _PdfPropertiesTab.signatures => StudioPdfSignatures(
                    file: widget.file,
                    t: t,
                  ),
                  _PdfPropertiesTab.xmp => _rawXmp(),
                },
              ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: OverflowBar(
                  spacing: 8,
                  alignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _applying
                          ? null
                          : () => Navigator.pop(context),
                      child: Text(
                        _editable
                            ? t('Cancel', 'Abbrechen', 'إلغاء')
                            : t('Close', 'Schließen', 'إغلاق'),
                      ),
                    ),
                    if (_editable)
                      FilledButton(
                        onPressed: _applying ? null : _apply,
                        child: Text(
                          _applying
                              ? t(
                                  'Applying…',
                                  'Wird übernommen…',
                                  'جارٍ التطبيق…',
                                )
                              : t('Apply', 'Übernehmen', 'تطبيق'),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabBar() => LayoutBuilder(
    builder: (context, constraints) {
      final t = widget.t;
      final compact =
          constraints.maxWidth < 400 ||
          MediaQuery.textScalerOf(context).scale(14) > 22;
      Tab tab(String label, IconData icon) => compact
          ? Tab(
              icon: Tooltip(message: label, child: Icon(icon)),
            )
          : Tab(text: label);
      return TabBar(
        controller: _tabs,
        isScrollable: !compact,
        tabAlignment: compact ? TabAlignment.fill : TabAlignment.start,
        tabs: [
          tab(t('Metadata', 'Metadaten', 'البيانات الوصفية'), Icons.edit_note),
          tab(
            t('File details', 'Dateidetails', 'تفاصيل الملف'),
            Icons.info_outline,
          ),
          tab(t('Standards', 'Standards', 'المعايير'), Icons.verified_outlined),
          if (_hasSignatureFields)
            tab(
              t('Signatures', 'Signaturen', 'التوقيعات'),
              Icons.assignment_turned_in_outlined,
            ),
          const Tab(text: 'XMP'),
        ],
      );
    },
  );

  String _label(_PdfMetadataField field) {
    final t = widget.t;
    return switch (field) {
      _PdfMetadataField.title => t('Title', 'Titel', 'العنوان'),
      _PdfMetadataField.author => t('Author', 'Autor', 'المؤلف'),
      _PdfMetadataField.subject => t('Subject', 'Thema', 'الموضوع'),
      _PdfMetadataField.keywords => t(
        'Keywords',
        'Stichwörter',
        'الكلمات المفتاحية',
      ),
      _PdfMetadataField.creator => t(
        'Creator application',
        'Erstellungsprogramm',
        'تطبيق الإنشاء',
      ),
      _PdfMetadataField.language => t(
        'Document language',
        'Dokumentsprache',
        'لغة المستند',
      ),
    };
  }

  KeyEventResult _metadataKey(FocusNode _, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (!_editable ||
        event is! KeyDownEvent ||
        !(event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter) ||
        keyboard.isShiftPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        _fields.values.any((field) {
          final composing = field.value.composing;
          return composing.isValid && !composing.isCollapsed;
        })) {
      return KeyEventResult.ignored;
    }
    unawaited(_apply());
    return KeyEventResult.handled;
  }

  Widget _metadata() => Focus(
    canRequestFocus: false,
    onKeyEvent: _metadataKey,
    child: _metadataForm(),
  );

  Widget _metadataForm() => SingleChildScrollView(
    key: const PageStorageKey('pdf-properties-scroll-metadata'),
    padding: const EdgeInsets.all(20),
    child: Form(
      autovalidateMode: _showValidation
          ? AutovalidateMode.always
          : AutovalidateMode.disabled,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_editable)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                widget.t(
                  'Read-only metadata',
                  'Schreibgeschützte Metadaten',
                  'بيانات وصفية للقراءة فقط',
                ),
              ),
            ),
          for (final field in _PdfMetadataField.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextFormField(
                key: ValueKey('pdf-properties-${field.name}'),
                controller: _fields[field],
                autofocus: _editable && field == _PdfMetadataField.title,
                readOnly: !_editable || _applying,
                enableInteractiveSelection: _copyAllowed,
                textInputAction: TextInputAction.done,
                textDirection: field == _PdfMetadataField.language
                    ? TextDirection.ltr
                    : null,
                decoration: InputDecoration(
                  labelText: _label(field),
                  hintText: field == _PdfMetadataField.language
                      ? 'en-US'
                      : null,
                  border: const OutlineInputBorder(),
                ),
                validator: (_) =>
                    _editable ? _fieldError(field, _value(field)) : null,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onFieldSubmitted: _editable ? (_) => _apply() : null,
              ),
            ),
        ],
      ),
    ),
  );

  Widget _details() {
    final t = widget.t;
    final file = widget.file;
    final permissions = file.permissions;
    final locale = MaterialLocalizations.of(context);
    String permission(bool allowed) => allowed
        ? t('Allowed', 'Zulässig', 'مسموح')
        : t('Restricted', 'Eingeschränkt', 'مقيّد');
    final facts = <(String, String)>[
      (t('PDF version', 'PDF-Version', 'إصدار PDF'), file.version),
      (t('Pages', 'Seiten', 'الصفحات'), locale.formatDecimal(file.pageCount)),
      if (_standards.pdfA case final profile?)
        (
          t(
            'Declared archival profile',
            'Deklariertes Archivprofil',
            'ملف الأرشفة المعلن',
          ),
          profile.label,
        ),
      (
        t('Encryption', 'Verschlüsselung', 'التشفير'),
        file.encrypted
            ? t('Encrypted', 'Verschlüsselt', 'مشفّر')
            : t('None', 'Keine', 'بلا تشفير'),
      ),
      if (_info.producer.isNotEmpty)
        (t('PDF producer', 'PDF-Erzeuger', 'برنامج إنتاج PDF'), _info.producer),
      if (_info.creationDate.isNotEmpty)
        (t('Created', 'Erstellt', 'تاريخ الإنشاء'), _info.creationDate),
      if (_info.modificationDate.isNotEmpty)
        (t('Modified', 'Geändert', 'تاريخ التعديل'), _info.modificationDate),
      if (permissions != null) ...[
        (
          t('Security revision', 'Sicherheitsrevision', 'مراجعة الأمان'),
          'R${permissions.revision}',
        ),
        (
          t('Printing', 'Drucken', 'الطباعة'),
          permissions.canPrint && !permissions.canPrintHighQuality
              ? t(
                  'Low resolution only',
                  'Nur niedrige Auflösung',
                  'دقة منخفضة فقط',
                )
              : permission(permissions.canPrint),
        ),
        (
          t(
            'Editing in CrispOffice',
            'Bearbeiten in CrispOffice',
            'التحرير في CrispOffice',
          ),
          t('Read only', 'Schreibgeschützt', 'للقراءة فقط'),
        ),
        (
          t('Document changes', 'Dokumentänderungen', 'تعديل المستند'),
          permission(permissions.canModify),
        ),
        (t('Copying', 'Kopieren', 'النسخ'), permission(permissions.canCopy)),
        (
          t('Annotations', 'Anmerkungen', 'التعليقات التوضيحية'),
          permission(permissions.canAnnotate),
        ),
      ],
    ];
    return ListView.separated(
      key: const PageStorageKey('pdf-properties-scroll-details'),
      padding: const EdgeInsets.all(20),
      itemCount: facts.length,
      separatorBuilder: (_, _) => const Divider(height: 17),
      itemBuilder: (_, index) {
        final (label, value) = facts[index];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 3),
            if (_copyAllowed) SelectableText(value) else Text(value),
          ],
        );
      },
    );
  }

  Widget _rawXmp() {
    final t = widget.t;
    const maxPreview = 64 * 1024;
    final clipped = _xmp.length > maxPreview;
    final visible = clipped
        ? _xmp.substring(
            0,
            (_xmp.codeUnitAt(maxPreview - 1) & 0xFC00) == 0xD800
                ? maxPreview - 1
                : maxPreview,
          )
        : _xmp;
    final rawStyle = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(fontFamily: 'monospace');
    final copyMessage =
        _copyError ??
        (_xmpCopied ? t('XMP copied', 'XMP kopiert', 'تم نسخ XMP') : null);

    return SingleChildScrollView(
      key: const PageStorageKey('pdf-properties-scroll-xmp'),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_xmp.isEmpty)
            Text(
              t(
                'This PDF has no XMP metadata.',
                'Diese PDF-Datei enthält keine XMP-Metadaten.',
                'لا يحتوي ملف PDF هذا على بيانات XMP.',
              ),
            )
          else ...[
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  t(
                    'Current XMP packet',
                    'Aktuelles XMP-Paket',
                    'حزمة XMP الحالية',
                  ),
                ),
                if (_copyAllowed)
                  TextButton.icon(
                    onPressed: _copyXmp,
                    icon: const Icon(Icons.copy, size: 18),
                    label: Text(t('Copy XMP', 'XMP kopieren', 'نسخ XMP')),
                  ),
              ],
            ),
            if (copyMessage != null)
              Semantics(liveRegion: true, child: Text(copyMessage)),
            if (clipped)
              Text(
                t(
                  'Showing the beginning of the packet.',
                  'Der Anfang des Pakets wird angezeigt.',
                  'يُعرض الجزء الأول من الحزمة.',
                ),
              ),
            const SizedBox(height: 8),
            if (_copyAllowed)
              SelectableText(
                visible,
                textDirection: TextDirection.ltr,
                style: rawStyle,
              )
            else
              Text(visible, textDirection: TextDirection.ltr, style: rawStyle),
          ],
        ],
      ),
    );
  }
}
