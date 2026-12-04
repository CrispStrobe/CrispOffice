import 'package:flutter/material.dart';
import 'package:quds_office_editor/quds_office_editor.dart' show PdfFormField;

typedef _Translate = String Function(String, String, String);

Future<Map<String, String>?> showStudioPdfForms(
  BuildContext context, {
  required List<PdfFormField> fields,
  required bool canEdit,
  required String Function(String, String, String) t,
}) => showDialog<Map<String, String>>(
  context: context,
  builder: (_) => _PdfFormsDialog(fields: fields, canEdit: canEdit, t: t),
);

class _PdfFormsDialog extends StatefulWidget {
  const _PdfFormsDialog({
    required this.fields,
    required this.canEdit,
    required this.t,
  });

  final List<PdfFormField> fields;
  final bool canEdit;
  final _Translate t;

  @override
  State<_PdfFormsDialog> createState() => _PdfFormsDialogState();
}

class _PdfFormsDialogState extends State<_PdfFormsDialog> {
  final _changes = <String, String>{};
  final _invalid = <String>{};
  var _query = '';

  void _edit(PdfFormField field, String value) {
    setState(() {
      if (value == field.value) {
        _changes.remove(field.name);
        _invalid.remove(field.name);
      } else {
        _changes[field.name] = value;
        if (field.acceptsValue(value)) {
          _invalid.remove(field.name);
        } else {
          _invalid.add(field.name);
        }
      }
    });
  }

  String _pageLabel(PdfFormField field) {
    final pages =
        (field.widgets.map((widget) => widget.pageIndex + 1).toSet()
              ..add(field.pageIndex + 1))
            .toList()
          ..sort();
    final numbers = pages.take(5).join(', ');
    final range = pages.length > 5 ? '$numbers…' : numbers;
    return pages.length == 1
        ? widget.t('Page $range', 'Seite $range', 'الصفحة $range')
        : widget.t('Pages $range', 'Seiten $range', 'الصفحات $range');
  }

  Widget _fieldEditor(PdfFormField field) {
    final t = widget.t;
    final value = _changes[field.name] ?? field.value;
    final label = field.isRequired ? '${field.name} *' : field.name;
    final pages = _pageLabel(field);
    final decoration = InputDecoration(
      labelText: label,
      helperText: pages,
      errorText: _invalid.contains(field.name)
          ? t('Invalid value.', 'Ungültiger Wert.', 'قيمة غير صالحة.')
          : null,
      border: const OutlineInputBorder(),
      isDense: true,
    );
    final key = ValueKey(field.name);
    if (!widget.canEdit || !field.canEdit) {
      final displayed = field.isPassword && value.isNotEmpty ? '••••••' : value;
      return ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: Text(displayed.isEmpty ? pages : '$pages · $displayed'),
        trailing: Tooltip(
          message: t('Read only', 'Schreibgeschützt', 'للقراءة فقط'),
          child: const Icon(Icons.lock_outline, size: 18),
        ),
      );
    }
    if (field.type == 'Btn') {
      final states = field.buttonValues;
      if (!field.isRadio && states.length == 1) {
        final on = states.single;
        return CheckboxListTile(
          key: key,
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          subtitle: Text(pages),
          value: value == on,
          onChanged: (checked) => _edit(field, checked == true ? on : 'Off'),
        );
      }
      return _choices(
        field,
        {
          'Off': t('None', 'Keine Auswahl', 'بلا اختيار'),
          for (final state in states)
            if (state != 'Off') state: state,
        },
        decoration,
        key,
        value,
      );
    }
    if (field.type == 'Ch' && !field.allowsCustomChoice) {
      return _choices(
        field,
        {
          '': t('None', 'Keine Auswahl', 'بلا اختيار'),
          for (final (index, option) in field.options.indexed)
            if (index < field.optionValues.length)
              field.optionValues[index]: option,
        },
        decoration,
        key,
        value,
      );
    }
    return TextFormField(
      key: key,
      initialValue: value,
      obscureText: field.isPassword,
      autocorrect: !field.isPassword,
      enableSuggestions: !field.isPassword,
      maxLines: field.multiline && !field.isPassword ? 3 : 1,
      textInputAction: field.multiline && !field.isPassword
          ? TextInputAction.newline
          : TextInputAction.next,
      decoration: decoration,
      onChanged: (value) => _edit(field, value),
    );
  }

  Widget _choices(
    PdfFormField field,
    Map<String, String> choices,
    InputDecoration decoration,
    Key key,
    String value,
  ) => DropdownButtonFormField<String>(
    key: key,
    initialValue: choices.containsKey(value) ? value : null,
    isExpanded: true,
    decoration: decoration,
    items: [
      for (final entry in choices.entries)
        DropdownMenuItem(
          value: entry.key,
          child: Text(entry.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (next) {
      if (next != null) _edit(field, next);
    },
  );

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final fields = widget.fields
        .where((field) => field.name.toLowerCase().contains(_query))
        .toList(growable: false);
    return AlertDialog(
      title: Text(t('Form fields', 'Formularfelder', 'حقول النموذج')),
      content: SizedBox(
        width: 520,
        height: 440,
        child: Column(
          children: [
            if (widget.fields.length > 5)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    labelText: t(
                      'Find fields',
                      'Felder suchen',
                      'البحث عن الحقول',
                    ),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                ),
              ),
            Expanded(
              child: fields.isEmpty
                  ? Center(
                      child: Text(
                        t(
                          'No matching fields.',
                          'Keine passenden Felder.',
                          'لا توجد حقول مطابقة.',
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.only(top: 6),
                      itemCount: fields.length,
                      itemBuilder: (_, index) => _fieldEditor(fields[index]),
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            widget.canEdit
                ? t('Cancel', 'Abbrechen', 'إلغاء')
                : t('Close', 'Schließen', 'إغلاق'),
          ),
        ),
        if (widget.canEdit)
          FilledButton(
            autofocus: true,
            onPressed: _changes.isEmpty || _invalid.isNotEmpty
                ? null
                : () =>
                      Navigator.pop(context, Map<String, String>.of(_changes)),
            child: Text(t('Apply', 'Übernehmen', 'تطبيق')),
          ),
      ],
    );
  }
}
