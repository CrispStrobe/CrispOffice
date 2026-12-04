import 'package:flutter/material.dart';
import 'package:quds_office_engine/pdf_file.dart'
    show PdfOutlineNode, PdfPageLabelRange, PdfPageLabelStyle;

typedef _Translate = String Function(String, String, String);

/// The selected destination can keep the existing bookmark target, capture the
/// current view, jump to a physical page, or serve as an untargeted heading.
typedef StudioPdfBookmarkEdit = ({
  String title,
  int? pageIndex,
  bool isOpen,
  bool keepDestination,
  bool captureCurrentView,
});

Future<StudioPdfBookmarkEdit?> showStudioPdfBookmarkEditor(
  BuildContext context, {
  required int pageCount,
  required int currentPage,
  required String Function(String, String, String) t,
  String? initialTitle,
  int? initialPage,
  bool initialOpen = true,
  bool hasChildren = false,
  bool canCaptureCurrentView = true,
}) => showDialog<StudioPdfBookmarkEdit>(
  context: context,
  builder: (_) => _BookmarkEditor(
    pageCount: pageCount,
    currentPage: currentPage,
    t: t,
    initialTitle: initialTitle,
    initialPage: initialPage,
    initialOpen: initialOpen,
    hasChildren: hasChildren,
    canCaptureCurrentView: canCaptureCurrentView,
  ),
);

enum _BookmarkTarget { keep, currentView, page, heading }

class _BookmarkEditor extends StatefulWidget {
  const _BookmarkEditor({
    required this.pageCount,
    required this.currentPage,
    required this.t,
    required this.initialTitle,
    required this.initialPage,
    required this.initialOpen,
    required this.hasChildren,
    required this.canCaptureCurrentView,
  });

  final int pageCount;
  final int currentPage;
  final _Translate t;
  final String? initialTitle;
  final int? initialPage;
  final bool initialOpen;
  final bool hasChildren;
  final bool canCaptureCurrentView;

  @override
  State<_BookmarkEditor> createState() => _BookmarkEditorState();
}

class _BookmarkEditorState extends State<_BookmarkEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.initialTitle);
  late final _page = TextEditingController(
    text: '${(widget.initialPage ?? widget.currentPage) + 1}',
  );
  late var _target = widget.initialTitle != null
      ? _BookmarkTarget.keep
      : widget.canCaptureCurrentView
      ? _BookmarkTarget.currentView
      : _BookmarkTarget.page;
  late var _isOpen = widget.initialOpen;

  @override
  void dispose() {
    _title.dispose();
    _page.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final pageIndex = switch (_target) {
      _BookmarkTarget.keep => widget.initialPage,
      _BookmarkTarget.currentView => widget.currentPage,
      _BookmarkTarget.page => _readNumber(_page.text)! - 1,
      _BookmarkTarget.heading => null,
    };
    Navigator.pop(context, (
      title: _title.text.trim(),
      pageIndex: pageIndex,
      isOpen: _isOpen,
      keepDestination: _target == _BookmarkTarget.keep,
      captureCurrentView: _target == _BookmarkTarget.currentView,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final editing = widget.initialTitle != null;
    return _EditDialog(
      form: _form,
      title: editing
          ? t(
              'Edit bookmark',
              'Lesezeichen bearbeiten',
              'تحرير الإشارة المرجعية',
            )
          : t('Add bookmark', 'Lesezeichen hinzufügen', 'إضافة إشارة مرجعية'),
      t: t,
      onSave: _save,
      children: [
        TextFormField(
          key: const ValueKey('pdf-bookmark-title'),
          controller: _title,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: t('Title', 'Titel', 'العنوان'),
          ),
          validator: (value) {
            final title = value?.trim() ?? '';
            if (title.isEmpty) {
              return t(
                'Enter a title.',
                'Geben Sie einen Titel ein.',
                'أدخل عنوانًا.',
              );
            }
            return _validateLabelText(title, PdfOutlineNode.maxTitleLength, t);
          },
          onFieldSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<_BookmarkTarget>(
          key: const ValueKey('pdf-bookmark-target'),
          initialValue: _target,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: t('Destination', 'Ziel', 'الوجهة'),
          ),
          items: [
            if (editing)
              _option(
                _BookmarkTarget.keep,
                t(
                  'Keep existing destination',
                  'Vorhandenes Ziel beibehalten',
                  'الاحتفاظ بالوجهة الحالية',
                ),
              ),
            if (widget.canCaptureCurrentView)
              _option(
                _BookmarkTarget.currentView,
                t('Current view', 'Aktuelle Ansicht', 'العرض الحالي'),
              ),
            _option(
              _BookmarkTarget.page,
              t(
                'Physical page number',
                'Physische Seitenzahl',
                'رقم الصفحة الفعلي',
              ),
            ),
            _option(
              _BookmarkTarget.heading,
              t(
                'Heading without a destination',
                'Überschrift ohne Ziel',
                'عنوان بلا وجهة',
              ),
            ),
          ],
          onChanged: (target) {
            if (target != null) setState(() => _target = target);
          },
        ),
        if (_target == _BookmarkTarget.page) ...[
          const SizedBox(height: 12),
          _PageNumberField(
            key: const ValueKey('pdf-bookmark-page'),
            controller: _page,
            label: t('Page number', 'Seitenzahl', 'رقم الصفحة'),
            pageCount: widget.pageCount,
            t: t,
            onSubmit: _save,
          ),
        ],
        if (widget.hasChildren || _target == _BookmarkTarget.heading)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              t(
                'Expand children by default',
                'Untergeordnete Lesezeichen standardmäßig anzeigen',
                'توسيع الإشارات الفرعية افتراضيًا',
              ),
            ),
            value: _isOpen,
            onChanged: (value) => setState(() => _isOpen = value),
          ),
      ],
    );
  }
}

/// Physical mode restores labels to the positions of pages in the document.
enum StudioPdfPageLabelStyle {
  decimal(PdfPageLabelStyle.decimal),
  upperRoman(PdfPageLabelStyle.upperRoman),
  lowerRoman(PdfPageLabelStyle.lowerRoman),
  upperLetters(PdfPageLabelStyle.upperLetters),
  lowerLetters(PdfPageLabelStyle.lowerLetters),
  prefixOnly(PdfPageLabelStyle.prefixOnly),
  physical(null);

  const StudioPdfPageLabelStyle(this.engineStyle);

  /// Null indicates a reset to physical page numbers.
  final PdfPageLabelStyle? engineStyle;
}

/// An inclusive, zero-based range and the label pattern to apply to it.
class StudioPdfPageLabelsEdit {
  const StudioPdfPageLabelsEdit({
    required this.firstPage,
    required this.lastPage,
    required this.style,
    this.prefix = '',
    this.startNumber = 1,
  });

  final int firstPage;
  final int lastPage;
  final StudioPdfPageLabelStyle style;
  final String prefix;
  final int startNumber;
}

Future<StudioPdfPageLabelsEdit?> showStudioPdfPageLabelsEditor(
  BuildContext context, {
  required int pageCount,
  required int currentPage,
  required String Function(String, String, String) t,
  StudioPdfPageLabelsEdit? initialRange,
  String? initialLabel,
}) {
  final initial =
      initialRange ??
      StudioPdfPageLabelsEdit(
        firstPage: currentPage,
        lastPage: currentPage,
        style: initialLabel == null || initialLabel == '${currentPage + 1}'
            ? StudioPdfPageLabelStyle.decimal
            : StudioPdfPageLabelStyle.prefixOnly,
        prefix: initialLabel == '${currentPage + 1}' ? '' : initialLabel ?? '',
        startNumber: currentPage + 1,
      );
  return showDialog<StudioPdfPageLabelsEdit>(
    context: context,
    builder: (_) =>
        _PageLabelsEditor(pageCount: pageCount, initial: initial, t: t),
  );
}

class _PageLabelsEditor extends StatefulWidget {
  const _PageLabelsEditor({
    required this.pageCount,
    required this.initial,
    required this.t,
  });

  final int pageCount;
  final StudioPdfPageLabelsEdit initial;
  final _Translate t;

  @override
  State<_PageLabelsEditor> createState() => _PageLabelsEditorState();
}

class _PageLabelsEditorState extends State<_PageLabelsEditor> {
  final _form = GlobalKey<FormState>();
  late final _first = TextEditingController(
    text: '${widget.initial.firstPage + 1}',
  );
  late final _last = TextEditingController(
    text: '${widget.initial.lastPage + 1}',
  );
  late final _prefix = TextEditingController(text: widget.initial.prefix);
  late final _start = TextEditingController(
    text: '${widget.initial.startNumber}',
  );
  late var _style = widget.initial.style;

  bool get _hasPrefix => _style != StudioPdfPageLabelStyle.physical;
  bool get _isNumbered =>
      _hasPrefix && _style != StudioPdfPageLabelStyle.prefixOnly;

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _prefix.dispose();
    _start.dispose();
    super.dispose();
  }

  void _apply() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(
      context,
      StudioPdfPageLabelsEdit(
        firstPage: _readNumber(_first.text)! - 1,
        lastPage: _readNumber(_last.text)! - 1,
        style: _style,
        prefix: _hasPrefix ? _prefix.text : '',
        startNumber: _isNumbered ? _readNumber(_start.text)! : 1,
      ),
    );
  }

  String _styleLabel(StudioPdfPageLabelStyle style) {
    final t = widget.t;
    return switch (style) {
      StudioPdfPageLabelStyle.decimal => t(
        'Decimal (1, 2, 3)',
        'Dezimal (1, 2, 3)',
        'أرقام عشرية (1، 2، 3)',
      ),
      StudioPdfPageLabelStyle.upperRoman => t(
        'Roman (I, II, III)',
        'Römisch (I, II, III)',
        'أرقام رومانية (I، II، III)',
      ),
      StudioPdfPageLabelStyle.lowerRoman => t(
        'Roman (i, ii, iii)',
        'Römisch (i, ii, iii)',
        'أرقام رومانية (i، ii، iii)',
      ),
      StudioPdfPageLabelStyle.upperLetters => t(
        'Letters (A, B, C)',
        'Großbuchstaben (A, B, C)',
        'حروف لاتينية كبيرة (A، B، C)',
      ),
      StudioPdfPageLabelStyle.lowerLetters => t(
        'Letters (a, b, c)',
        'Kleinbuchstaben (a, b, c)',
        'حروف لاتينية صغيرة (a، b، c)',
      ),
      StudioPdfPageLabelStyle.prefixOnly => t(
        'Fixed label',
        'Feste Seitenbezeichnung',
        'تسمية ثابتة',
      ),
      StudioPdfPageLabelStyle.physical => t(
        'Reset to physical numbers',
        'Auf physische Seitenzahlen zurücksetzen',
        'إعادة الأرقام الفعلية للصفحات',
      ),
    };
  }

  String? _validateStart(String? value) {
    if (!_isNumbered) return null;
    final number = _readNumber(value);
    final first = _readNumber(_first.text);
    final last = _readNumber(_last.text);
    final max = _style.engineStyle!.maximumOrdinal;
    if (number == null || number < 1 || number > max) {
      return widget.t(
        'Enter a number from 1 to $max.',
        'Geben Sie eine Zahl von 1 bis $max ein.',
        'أدخل رقمًا من 1 إلى $max.',
      );
    }
    if (first != null && last != null && number + last - first > max) {
      return widget.t(
        'The last label number is too large.',
        'Die letzte Seitenzahl ist zu groß.',
        'رقم التسمية الأخيرة كبير جدًا.',
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final stackedRange =
        MediaQuery.sizeOf(context).width < 460 ||
        MediaQuery.textScalerOf(context).scale(14) > 20;
    final first = _PageNumberField(
      key: const ValueKey('pdf-labels-first'),
      controller: _first,
      label: t(
        'First physical page',
        'Erste physische Seite',
        'أول صفحة فعلية',
      ),
      pageCount: widget.pageCount,
      t: t,
      autofocus: true,
      onSubmit: _apply,
    );
    final last = _PageNumberField(
      key: const ValueKey('pdf-labels-last'),
      controller: _last,
      label: t(
        'Last physical page',
        'Letzte physische Seite',
        'آخر صفحة فعلية',
      ),
      pageCount: widget.pageCount,
      t: t,
      onSubmit: _apply,
      validateNumber: (last) {
        final first = _readNumber(_first.text);
        return first != null && last < first
            ? t(
                'Use the first page or a later page.',
                'Wählen Sie die erste Seite oder eine spätere Seite.',
                'اختر الصفحة الأولى أو صفحة تليها.',
              )
            : null;
      },
    );
    return _EditDialog(
      form: _form,
      title: t('Page numbering', 'Seitennummerierung', 'ترقيم الصفحات'),
      t: t,
      applyLabel: t('Apply', 'Anwenden', 'تطبيق'),
      onSave: _apply,
      children: [
        if (stackedRange) ...[
          first,
          const SizedBox(height: 12),
          last,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: first),
              const SizedBox(width: 12),
              Expanded(child: last),
            ],
          ),
        const SizedBox(height: 12),
        DropdownButtonFormField<StudioPdfPageLabelStyle>(
          key: const ValueKey('pdf-labels-style'),
          initialValue: _style,
          isExpanded: true,
          decoration: InputDecoration(labelText: t('Style', 'Format', 'النمط')),
          items: [
            for (final style in StudioPdfPageLabelStyle.values)
              _option(style, _styleLabel(style)),
          ],
          onChanged: (style) {
            if (style != null) setState(() => _style = style);
          },
        ),
        if (_hasPrefix) ...[
          const SizedBox(height: 12),
          TextFormField(
            key: const ValueKey('pdf-labels-prefix'),
            controller: _prefix,
            textInputAction: TextInputAction.done,
            validator: (value) => _validateLabelText(
              value ?? '',
              PdfPageLabelRange.maxPrefixLength,
              t,
            ),
            decoration: InputDecoration(
              labelText: _isNumbered
                  ? t('Prefix', 'Präfix', 'البادئة')
                  : t('Label', 'Bezeichnung', 'التسمية'),
            ),
            onFieldSubmitted: (_) => _apply(),
          ),
        ],
        if (_isNumbered) ...[
          const SizedBox(height: 12),
          TextFormField(
            key: const ValueKey('pdf-labels-start'),
            controller: _start,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: t('Start at', 'Beginnen bei', 'البدء من'),
            ),
            validator: _validateStart,
            onFieldSubmitted: (_) => _apply(),
          ),
        ],
      ],
    );
  }
}

class _PageNumberField extends StatelessWidget {
  const _PageNumberField({
    super.key,
    required this.controller,
    required this.label,
    required this.pageCount,
    required this.t,
    required this.onSubmit,
    this.autofocus = false,
    this.validateNumber,
  });

  final TextEditingController controller;
  final String label;
  final int pageCount;
  final _Translate t;
  final VoidCallback onSubmit;
  final bool autofocus;
  final String? Function(int)? validateNumber;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    autofocus: autofocus,
    keyboardType: TextInputType.number,
    textInputAction: TextInputAction.done,
    decoration: InputDecoration(labelText: label, errorMaxLines: 3),
    validator: (value) {
      final number = _readNumber(value);
      if (number == null || number < 1 || number > pageCount) {
        return t(
          'Enter a page from 1 to $pageCount.',
          'Geben Sie eine Seite von 1 bis $pageCount ein.',
          'أدخل صفحة من 1 إلى $pageCount.',
        );
      }
      return validateNumber?.call(number);
    },
    onFieldSubmitted: (_) => onSubmit(),
  );
}

class _EditDialog extends StatelessWidget {
  const _EditDialog({
    required this.form,
    required this.title,
    required this.t,
    required this.onSave,
    required this.children,
    this.applyLabel,
  });

  final GlobalKey<FormState> form;
  final String title;
  final _Translate t;
  final VoidCallback onSave;
  final List<Widget> children;
  final String? applyLabel;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(title),
    content: SizedBox(
      width: 420,
      child: Form(
        key: form,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(t('Cancel', 'Abbrechen', 'إلغاء')),
      ),
      FilledButton(
        onPressed: onSave,
        child: Text(applyLabel ?? t('Save', 'Speichern', 'حفظ')),
      ),
    ],
  );
}

DropdownMenuItem<T> _option<T>(T value, String label) => DropdownMenuItem(
  value: value,
  child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
);

String? _validateLabelText(String value, int maxLength, _Translate t) =>
    value.length > maxLength
    ? t('The text is too long.', 'Der Text ist zu lang.', 'النص طويل جدًا.')
    : null;

int? _readNumber(String? value) {
  final digits = (value ?? '').trim().replaceAllMapped(RegExp('[٠-٩۰-۹]'), (
    match,
  ) {
    final code = match[0]!.codeUnitAt(0);
    return '${code >= 0x6f0 ? code - 0x6f0 : code - 0x660}';
  });
  return RegExp(r'^\d+$').hasMatch(digits) ? int.tryParse(digits) : null;
}
