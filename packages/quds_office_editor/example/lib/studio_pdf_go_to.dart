import 'package:flutter/material.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

typedef StudioPdfGoToTarget = ({int pageIndex, PdfDestination? destination});

enum _TargetKind { label, physicalPage, namedDestination }

Future<StudioPdfGoToTarget?> showStudioPdfGoTo(
  BuildContext context, {
  required PdfFile file,
  required String Function(String, String, String) t,
}) => showDialog<StudioPdfGoToTarget>(
  context: context,
  builder: (_) => _PdfGoToDialog(file: file, t: t),
);

class _PdfGoToDialog extends StatefulWidget {
  const _PdfGoToDialog({required this.file, required this.t});

  final PdfFile file;
  final String Function(String, String, String) t;

  @override
  State<_PdfGoToDialog> createState() => _PdfGoToDialogState();
}

class _PdfGoToDialogState extends State<_PdfGoToDialog> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  _TargetKind _kind = _TargetKind.label;
  bool _invalid = false;

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  StudioPdfGoToTarget? _resolve() {
    var value = _input.text;
    final fragment = value.trim();
    var kind = _kind;
    if (kind == _TargetKind.label && fragment.startsWith('#page=')) {
      kind = _TargetKind.physicalPage;
      value = fragment.substring('#page='.length);
    } else if (kind == _TargetKind.label &&
        fragment.startsWith('#nameddest=')) {
      kind = _TargetKind.namedDestination;
      try {
        value = Uri.decodeComponent(fragment.substring('#nameddest='.length));
      } on ArgumentError {
        return null;
      } on FormatException {
        return null;
      }
    }
    if (kind == _TargetKind.namedDestination) {
      final destination = widget.file.resolveNamedDestination(value);
      return destination == null
          ? null
          : (pageIndex: destination.pageIndex, destination: destination);
    }
    final page = widget.file.resolvePageLabel(
      value,
      physical: kind == _TargetKind.physicalPage,
    );
    return page == null ? null : (pageIndex: page, destination: null);
  }

  void _go() {
    final target = _resolve();
    if (target != null) {
      Navigator.pop(context, target);
      return;
    }
    setState(() => _invalid = true);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final label = switch (_kind) {
      _TargetKind.label => t(
        'Page label or number',
        'Seitenlabel oder Seitenzahl',
        'تسمية الصفحة أو رقمها',
      ),
      _TargetKind.physicalPage => t('Page number', 'Seitenzahl', 'رقم الصفحة'),
      _TargetKind.namedDestination => t(
        'Destination name',
        'Zielname',
        'اسم الوجهة',
      ),
    };
    return AlertDialog(
      scrollable: true,
      title: Text(t('Go To…', 'Gehe zu…', 'انتقال إلى…')),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<_TargetKind>(
              initialValue: _kind,
              decoration: InputDecoration(
                labelText: t('Target', 'Ziel', 'الهدف'),
              ),
              items: [
                DropdownMenuItem(
                  value: _TargetKind.label,
                  child: Text(
                    t(
                      'Page label or number',
                      'Seitenlabel oder Seitenzahl',
                      'تسمية الصفحة أو رقمها',
                    ),
                  ),
                ),
                DropdownMenuItem(
                  value: _TargetKind.physicalPage,
                  child: Text(
                    t(
                      'Physical page number',
                      'Physische Seitenzahl',
                      'رقم الصفحة الفعلي',
                    ),
                  ),
                ),
                DropdownMenuItem(
                  value: _TargetKind.namedDestination,
                  child: Text(
                    t('Named destination', 'Benanntes Ziel', 'وجهة مسماة'),
                  ),
                ),
              ],
              onChanged: (kind) {
                if (kind == null) return;
                setState(() {
                  _kind = kind;
                  _invalid = false;
                });
                _focus.requestFocus();
              },
              isExpanded: true,
            ),
            const SizedBox(height: 12),
            TextField(
              autofocus: true,
              focusNode: _focus,
              controller: _input,
              decoration: InputDecoration(
                labelText: label,
                errorText: _invalid
                    ? t(
                        'Destination not found.',
                        'Ziel wurde nicht gefunden.',
                        'لم يتم العثور على الوجهة.',
                      )
                    : null,
              ),
              onChanged: (_) {
                if (_invalid) setState(() => _invalid = false);
              },
              onSubmitted: (_) => _go(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('Cancel', 'Abbrechen', 'إلغاء')),
        ),
        FilledButton(onPressed: _go, child: Text(t('Go', 'Gehe zu', 'انتقال'))),
      ],
    );
  }
}
