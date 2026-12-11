import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

import 'studio_pdf_location.dart';

export 'studio_pdf_location.dart' show StudioPdfGoToTarget;

enum _TargetKind { label, physicalPage, namedDestination }

Future<StudioPdfGoToTarget?> showStudioPdfGoTo(
  BuildContext context, {
  required PdfFile file,
  int currentPage = 0,
  required String Function(String, String, String) t,
}) => showDialog<StudioPdfGoToTarget>(
  context: context,
  builder: (_) => _PdfGoToDialog(file: file, currentPage: currentPage, t: t),
);

class _PdfGoToDialog extends StatefulWidget {
  const _PdfGoToDialog({
    required this.file,
    required this.currentPage,
    required this.t,
  });

  final PdfFile file;
  final int currentPage;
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

  List<int> get _labelMatches => _kind == _TargetKind.label
      ? widget.file.matchingPageLabels(_input.text).toList(growable: false)
      : const [];

  StudioPdfGoToTarget? _resolve() {
    final value = _input.text;
    final trimmed = value.trim();
    final file = widget.file;
    if (_kind == _TargetKind.namedDestination) {
      final destination =
          file.resolveNamedDestination(value) ??
          file.resolveNamedDestination(trimmed);
      return destination == null
          ? null
          : (pageIndex: destination.pageIndex, destination: destination);
    }
    if (_kind == _TargetKind.label) {
      final labels = _labelMatches;
      if (labels.length > 1) return null;
      if (labels.length == 1) {
        return (pageIndex: labels.single, destination: null);
      }
      if (trimmed.startsWith('#')) {
        return studioResolvePdfLocation(file, trimmed);
      }
      final relative = file.resolveRelativePage(
        value,
        from: widget.currentPage,
      );
      if (relative != null) return (pageIndex: relative, destination: null);
    }
    final page = file.resolvePageLabel(value, physical: true);
    return page == null ? null : (pageIndex: page, destination: null);
  }

  void _choose(int pageIndex, [PdfDestination? destination]) {
    Navigator.pop(context, (pageIndex: pageIndex, destination: destination));
  }

  void _go() {
    final target = _resolve();
    if (target != null) {
      _choose(target.pageIndex, target.destination);
      return;
    }
    if (_labelMatches.length <= 1) setState(() => _invalid = true);
    _focus.requestFocus();
  }

  Widget? _choices(List<int> labels) {
    final t = widget.t;
    final file = widget.file;
    if (labels.length > 1) {
      final extent = math.max(
        44.0,
        MediaQuery.textScalerOf(context).scale(16) + 22,
      );
      return SizedBox(
        height: math.min(180, labels.length * extent),
        child: ListView.builder(
          itemExtent: extent,
          itemCount: labels.length,
          itemBuilder: (_, index) {
            final page = labels[index];
            final number = MaterialLocalizations.of(
              context,
            ).formatDecimal(page + 1);
            return ListTile(
              dense: true,
              title: Text(
                t(
                  'Physical page $number',
                  'Physische Seite $number',
                  'الصفحة الفعلية $number',
                ),
              ),
              onTap: () => _choose(page),
            );
          },
        ),
      );
    }
    if (_kind != _TargetKind.namedDestination) return null;
    final suggestions = file
        .findNamedDestinations(_input.text)
        .take(8)
        .toList();
    if (suggestions.isEmpty) return null;
    final extent = math.max(
      54.0,
      MediaQuery.textScalerOf(context).scale(30) + 24,
    );
    return SizedBox(
      height: math.min(220, suggestions.length * extent),
      child: ListView.builder(
        itemExtent: extent,
        itemCount: suggestions.length,
        itemBuilder: (_, index) {
          final item = suggestions[index];
          final page = item.destination.pageIndex;
          final number = MaterialLocalizations.of(
            context,
          ).formatDecimal(page + 1);
          return ListTile(
            dense: true,
            title: Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              t('Page $number', 'Seite $number', 'الصفحة $number'),
            ),
            onTap: () => _choose(page, item.destination),
          );
        },
      ),
    );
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
    final labels = _labelMatches;
    final choices = _choices(labels);
    final duplicates = labels.length > 1;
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
                helperText: duplicates
                    ? t(
                        'Choose a matching page below.',
                        'Wählen Sie unten eine passende Seite.',
                        'اختر صفحة مطابقة أدناه.',
                      )
                    : null,
                errorText: _invalid
                    ? t(
                        'Destination not found.',
                        'Ziel wurde nicht gefunden.',
                        'لم يتم العثور على الوجهة.',
                      )
                    : null,
              ),
              onChanged: (_) => setState(() => _invalid = false),
              onSubmitted: (_) => _go(),
            ),
            ?choices,
          ],
        ),
      ),
      actions: [
        if (widget.file.pageCount > 1) ...[
          IconButton(
            tooltip: t('First page', 'Erste Seite', 'الصفحة الأولى'),
            icon: const Icon(Icons.first_page),
            onPressed: () => _choose(0),
          ),
          IconButton(
            tooltip: t('Last page', 'Letzte Seite', 'الصفحة الأخيرة'),
            icon: const Icon(Icons.last_page),
            onPressed: () => _choose(widget.file.pageCount - 1),
          ),
        ],
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('Cancel', 'Abbrechen', 'إلغاء')),
        ),
        FilledButton(
          onPressed: duplicates ? null : _go,
          child: Text(t('Go', 'Gehe zu', 'انتقال')),
        ),
      ],
    );
  }
}
