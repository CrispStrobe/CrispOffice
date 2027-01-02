import 'dart:convert';
import 'dart:io';

import 'package:crisp_diacritics/crisp_diacritics.dart' show latinMarkChanges;
import 'package:crisp_language/classical.dart';
import 'package:crisp_language/crispnlp.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:quds_office_editor/quds_office_editor.dart';

import 'studio_latin_review.dart';
import 'studio_linguistic_analysis.dart';
import 'studio_native_paths.dart';
import 'studio_strings.dart';

class StudioCrispNlpDialog extends StatefulWidget {
  const StudioCrispNlpDialog({super.key, required this.controller, this.host});

  final WordEditorController controller;

  /// The dialog owns the supplied host and closes it on disposal.
  final CrispNlpHost? host;

  @override
  State<StudioCrispNlpDialog> createState() => _StudioCrispNlpDialogState();
}

class _StudioCrispNlpDialogState extends State<StudioCrispNlpDialog> {
  late final _host =
      widget.host ??
      NativeCrispNlpHost(
        directory: Directory(
          Platform.environment['CRISPOFFICE_CRISPNLP_MODELS'] ??
              p.join(studioPrivateDataDirectory(), 'crispnlp'),
        ),
      );
  CrispNlpModel _model = CrispNlpModel.arabic;
  StudioAnalysisSnapshot? _snapshot;
  CrispNlpResult? _result;
  LanguageAnalysis? _latin;
  WordTextScope? _scope;

  void _clearResults() {
    _snapshot = null;
    _result = null;
    _latin = null;
    _scope = null;
    _message = null;
  }

  String? _message;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(StudioCrispNlpDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
      _changed();
    }
  }

  void _changed() {
    final snap = _snapshot;
    if (snap != null && !snap.isCurrent(widget.controller, _model.sha256)) {
      setState(() {
        _clearResults();
        _message =
            'The text or language changed. Analyze again to see current results.';
      });
    }
  }

  Future<void> _install({bool repair = false}) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (repair && _host is NativeCrispNlpHost) {
        await _host.repair(_model);
        if (mounted) _message = 'Model verified.';
      } else {
        await _host.install(_model);
      }
    } on Object {
      if (mounted) {
        _message = 'Model download failed. Check your connection and storage.';
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _analyze({bool offline = false}) async {
    setState(() {
      _busy = true;
      _clearResults();
    });
    try {
      final StudioAnalysisSnapshot snap;
      try {
        snap = StudioAnalysisSnapshot.capture(
          widget.controller,
          generation: 0,
          configurationId: _model.sha256,
          crispNlp: _model,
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
      if (utf8.encode(text).length > languageInputLimit) {
        _message = 'Select a shorter passage.';
        return;
      }
      _snapshot = snap;
      if (_model == CrispNlpModel.latin) {
        _scope = widget.controller.captureTextScope(currentParagraphOnly: true);
        if (offline) {
          _latin = analyzeLatin(text);
          return;
        }
      }
      final result = await _host.analyze(_model, text);
      if (!mounted) return;
      _changed();
      if (identical(_snapshot, snap)) {
        _result = result;
        if (_model == CrispNlpModel.latin) {
          _latin = analyzeLatinResult(text, result, model: _model.filename);
        }
      }
    } on FormatException {
      _message =
          'Check that the model and crisp-ar executable match this release.';
    } on Object {
      _message =
          'Analysis could not finish. Check the local installation and try again.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _applyLatin(List<MarkEdit> edits) {
    final snap = _snapshot;
    final scope = _scope;
    if (snap == null || scope == null || edits.isEmpty) return;
    final controller = widget.controller;
    controller.commitPendingEdits();
    if (!snap.isCurrent(controller, _model.sha256)) {
      _changed();
      return;
    }
    final changes = latinMarkChanges(snap.request.text, edits);
    final origin = snap.request.startOffset;
    final count = controller.applyTextChanges(scope, [
      [
        for (final change in changes)
          (
            start: origin + change.start,
            end: origin + change.end,
            text: change.text,
          ),
      ],
    ]);
    setState(() {
      _clearResults();
      _message = count == changes.length
          ? 'Macrons applied. Use Undo to restore the original text.'
          : count == null || count == 0
          ? 'The text could not be changed.'
          : 'Some macrons were skipped in protected text. Use Undo to revert.';
    });
  }

  void _reveal(int start, int end, String text) {
    if (_snapshot?.revealRange(
          widget.controller,
          _model.sha256,
          start,
          end,
          text,
        ) !=
        true) {
      setState(
        () => _message =
            'This token cannot be selected at a complete text boundary.',
      );
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _host.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = StudioStrings.of(context);
    final t = strings.productivity;
    final result = _result;
    final available = _host.available;
    final installed = _host.installed(_model);
    return AlertDialog(
      title: const Text('CrispNLP v3'),
      content: SizedBox(
        width: 560,
        height: 420,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t(
                      'Analyze the selection or current paragraph locally. Check experimental predictions before using them.',
                    ),
                  ),
                  DropdownButton<CrispNlpModel>(
                    key: const Key('crispnlp-language'),
                    value: _model,
                    isExpanded: true,
                    items: [
                      for (final model in CrispNlpModel.values)
                        DropdownMenuItem(
                          value: model,
                          child: Text(t(model.label)),
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() {
                                _model = value;
                                _clearResults();
                              });
                            }
                          },
                  ),
                  if (_model == CrispNlpModel.latin)
                    TextButton.icon(
                      onPressed: _busy ? null : () => _analyze(offline: true),
                      icon: const Icon(Icons.menu_book),
                      label: Text(t('Inspect Latin offline')),
                    ),
                  if (!available)
                    Text(
                      t(
                        'Set CRISPOFFICE_CRISP_AR to the absolute path of crisp-ar and restart Studio.',
                      ),
                    )
                  else if (!installed)
                    Text(
                      strings.filled(
                        'Download {} from cstr/CrispNLP-GGUF on Hugging Face. Only the model is transferred.',
                        [
                          '${_model.filename} (${(_model.bytes / 1048576).toStringAsFixed(1)} MiB)',
                        ],
                      ),
                    )
                  else
                    Text(_model.filename),
                  if (_busy) const LinearProgressIndicator(),
                  if (_message != null)
                    Text(t(_message!), key: const Key('crispnlp-status')),
                  if (result != null && result.entities.isNotEmpty)
                    Text(
                      strings.filled('Named entities: {}', [
                        result.entities.join(' · '),
                      ]),
                    ),
                ],
              ),
            ),
            if (_latin case final latin?)
              StudioLatinReview(
                key: ObjectKey(latin),
                analysis: latin,
                onReveal: (token) =>
                    _reveal(token.start, token.end, token.text),
                onApply: _scope == null || _busy ? null : _applyLatin,
              ),
            if (result != null)
              SliverList.builder(
                itemCount: result.tokens.length,
                itemBuilder: (context, i) {
                  final token = result.tokens[i];
                  final stem = crispNlpStemPos(token);
                  return ListTile(
                    key: ValueKey('crispnlp-token-$i'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${i + 1}. ${token.text} · ${stem ?? token.pos}',
                    ),
                    subtitle: Text(
                      [
                        if (stem != null && stem != token.pos)
                          strings.filled('Model tag: {}', [token.pos]),
                        if (token.classical case final reading?)
                          [
                            reading.diac,
                            reading.lemma,
                            reading.root,
                            reading.pos,
                          ].where((s) => s.isNotEmpty).join(' · '),
                        if (token.segments.isNotEmpty)
                          formatCrispNlpSegments(token),
                        strings.filled('Dependency: {} · Head: {}', [
                          token.dependency,
                          token.head == i
                              ? t('root')
                              : '${token.head + 1}. ${result.tokens[token.head].text}',
                        ]),
                      ].join('\n'),
                    ),
                    trailing: IconButton(
                      tooltip: t('Select token in document'),
                      onPressed: () =>
                          _reveal(token.start, token.end, token.text),
                      icon: const Icon(Icons.my_location),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
      actions: [
        if (available && !installed)
          FilledButton(
            onPressed: _busy ? null : _install,
            child: Text(t('Download')),
          ),
        if (available && installed && _host is NativeCrispNlpHost)
          TextButton(
            onPressed: _busy ? null : () => _install(repair: true),
            child: Text(t('Verify and repair')),
          ),
        if (available && installed)
          FilledButton(
            onPressed: _busy ? null : _analyze,
            child: Text(t('Analyze text')),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t('Close')),
        ),
      ],
    );
  }
}
