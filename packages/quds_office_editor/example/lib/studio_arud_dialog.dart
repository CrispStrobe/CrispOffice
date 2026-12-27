import 'dart:convert';
import 'dart:io';

import 'package:crispoffice_cli/arud.dart';
import 'package:crispoffice_cli/crispnlp.dart';
import 'package:flutter/material.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

import 'studio_linguistic_analysis.dart';
import 'studio_strings.dart';

class StudioArudDialog extends StatefulWidget {
  const StudioArudDialog({super.key, required this.controller, this.scan});
  final WordEditorController controller;
  final Future<List<ArudVerse>> Function(String)? scan;

  @override
  State<StudioArudDialog> createState() => _StudioArudDialogState();
}

class _StudioArudDialogState extends State<StudioArudDialog> {
  static const _id = 'crisp-arud';
  late final _scanner = ArudScanner();
  StudioAnalysisSnapshot? _snapshot;
  List<ArudVerse> _verses = const [];
  String? _message;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  void _changed() {
    final snap = _snapshot;
    if (snap != null && !snap.isCurrent(widget.controller, _id)) {
      setState(() {
        _snapshot = null;
        _verses = const [];
        _message =
            'The text or language changed. Analyze again to see current results.';
      });
    }
  }

  Future<void> _scan() async {
    setState(() {
      _snapshot = null;
      _verses = const [];
      _message = null;
      _busy = true;
    });
    try {
      final StudioAnalysisSnapshot snap;
      try {
        // Only the explicit Arabic locale is used. Scansion needs no GGUF.
        snap = StudioAnalysisSnapshot.capture(
          widget.controller,
          generation: 0,
          configurationId: _id,
          crispNlp: CrispNlpModel.arabic,
        );
      } on FormatException catch (error) {
        _message = error.message;
        return;
      }
      final text = snap.request.text;
      if (text.trim().isEmpty) {
        _message = 'The input is empty.';
        return;
      }
      if (utf8.encode(text).length > 65536) {
        _message = 'Select a shorter passage.';
        return;
      }
      _snapshot = snap;
      final verses = await (widget.scan ?? _scanner.scan)(text);
      if (mounted &&
          identical(_snapshot, snap) &&
          snap.isCurrent(widget.controller, _id)) {
        _verses = verses;
      }
    } on ProcessException {
      _message =
          'Install crisp-arud on PATH or set CRISP_ARUD_EXECUTABLE and restart Studio.';
    } on Object {
      _message =
          'Analysis could not finish. Check the local installation and try again.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    if (widget.scan == null) _scanner.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = StudioStrings.of(context);
    final t = strings.productivity;
    return AlertDialog(
      title: Text(t('Arabic metre')),
      content: SizedBox(
        width: 560,
        height: 380,
        child: ListView.builder(
          itemCount: 1 + _verses.length,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t(
                      'Scan the selection or current paragraph. Put one vowelled verse per line and separate its halves with # or three spaces.',
                    ),
                  ),
                  if (_busy) const LinearProgressIndicator(),
                  if (_message != null)
                    Text(
                      t(_message!),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              );
            }
            final verse = _verses[index - 1];
            final data = verse.report;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Divider(),
                SelectableText(verse.text, textDirection: TextDirection.rtl),
                Text(
                  '${verse.line}. ${t(verse.description)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (data.containsKey('first')) ...[
                  SelectableText(
                    "${data['first']} / ${data['second']}",
                    textDirection: TextDirection.ltr,
                  ),
                  Text(strings.filled('Ending {}', [data['ending']!])),
                ],
                for (final m in verse.matches) ...[
                  Text("${m['name']} (${m['form']})"),
                  SelectableText(
                    "${m['first']} / ${m['second']}",
                    textDirection: TextDirection.ltr,
                  ),
                ],
                for (final r in verse.review) ...[
                  Text(
                    strings.filled('Review {} ({}) at half {}, position {}.', [
                      r['name']!,
                      r['form']!,
                      r['half']!,
                      r['position']!,
                    ]),
                  ),
                  SelectableText(
                    r['pattern']! as String,
                    textDirection: TextDirection.ltr,
                  ),
                ],
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t('Close')),
        ),
        FilledButton(
          onPressed: _busy ? null : _scan,
          child: Text(t('Scan verse')),
        ),
      ],
    );
  }
}
