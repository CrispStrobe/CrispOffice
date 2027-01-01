import 'package:crisp_language/classical.dart';
import 'package:crispoffice_cli/georges.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'studio_strings.dart';

/// Review the same token spans used by the CLI. The document is edited only
/// by the parent dialog after it revalidates the captured snapshot.
class StudioLatinReview extends StatefulWidget {
  const StudioLatinReview({
    super.key,
    required this.analysis,
    required this.onReveal,
    required this.onApply,
    this.lookup,
  });

  final LanguageAnalysis analysis;
  final Future<Map<int, GeorgesHint>> Function(GeorgesQuery)? lookup;
  final ValueChanged<AnalysisToken> onReveal;
  final ValueChanged<List<MarkEdit>>? onApply;

  @override
  State<StudioLatinReview> createState() => _StudioLatinReviewState();
}

class _StudioLatinReviewState extends State<StudioLatinReview> {
  bool _predict = false;
  late final _query = GeorgesQuery(widget.analysis);
  Map<int, GeorgesHint>? _hints;
  bool _lookingUp = false;
  bool _unavailable = false;

  Future<void> _lookup() async {
    setState(() {
      _lookingUp = true;
      _unavailable = false;
    });
    try {
      final hints = await (widget.lookup?.call(_query) ?? _query.send());
      if (mounted) setState(() => _hints = hints);
    } on Exception {
      if (mounted) setState(() => _unavailable = true);
    } finally {
      if (mounted) setState(() => _lookingUp = false);
    }
  }

  late final _certain = widget.analysis.changes();
  late final _tentative = widget.analysis.changes(predict: true);

  @override
  Widget build(BuildContext context) {
    final t = StudioStrings.of(context).productivity;
    final analysis = widget.analysis;
    final edits = _predict ? _tentative : _certain;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Divider(),
              Text(
                t('Macron preview'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SelectableText(
                analysis.preview(predict: _predict),
                key: const Key('latin-preview'),
                textDirection: TextDirection.ltr,
              ),
              if (_tentative.length > _certain.length)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('Include tentative macrons')),
                  value: _predict,
                  onChanged: (value) => setState(() => _predict = value!),
                ),
              if (edits.isEmpty)
                Text(t('No new macrons in this preview.'))
              else if (widget.onApply == null)
                Text(
                  t('Editing requires writable text with Track changes off.'),
                )
              else
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton(
                    onPressed: () => widget.onApply!(edits),
                    child: Text(t('Apply macrons')),
                  ),
                ),
              if (!_query.empty) ...[
                const Divider(),
                if (_query.tooLong)
                  Text(t('Select a shorter passage for Georges 1843.'))
                else if (_lookingUp)
                  const LinearProgressIndicator()
                else if (_hints == null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: _lookup,
                      icon: const Icon(Icons.menu_book_outlined),
                      label: Text(
                        t(
                          'Send this passage to local Georges 1843 (127.0.0.1)',
                        ),
                      ),
                    ),
                  )
                else if (_hints!.isEmpty)
                  Text(t('No contextual Georges suggestions.')),
                if (_unavailable)
                  Text(t('Check the local Georges helper on 127.0.0.1:8766.')),
              ],
            ],
          ),
        ),
        SliverList.builder(
          itemCount: analysis.tokens.length,
          itemBuilder: (context, index) => _token(context, index),
        ),
      ],
    );
  }

  Widget _token(BuildContext context, int index) {
    final strings = StudioStrings.of(context);
    final t = strings.productivity;
    final tokens = widget.analysis.tokens;
    final token = tokens[index];
    final related = token.agreesWith;
    final reading = token.preferred;
    final suggestions = token.suggestions;
    final hint = _hints?[index];
    final info = [
      if (reading != null)
        [
          reading.lemma,
          reading.pos,
          reading.features,
        ].where((s) => s.isNotEmpty).join(' · ')
      else
        t('No known reading.'),
      if (hint != null)
        'Georges 1843 · ${hint.reviewed ? t('Reviewed') : t('Unverified OCR')} · ${hint.sense.definition}',
      if (token.syllables.isNotEmpty)
        [
          for (final (i, syllable) in token.syllables.indexed)
            i == token.stress ? 'ˈ$syllable' : syllable,
        ].join('·'),
      if (related != null)
        strings.filled(
          token.issue == 'agreement'
              ? 'Check agreement with {} ({})'
              : 'Agrees with {} ({})',
          [tokens[related].text, token.agreement ?? ''],
        ),
      if (suggestions.isNotEmpty)
        strings.filled('Suggested forms: {}', [suggestions.join(' · ')]),
    ];
    return ExpansionTile(
      key: PageStorageKey('latin-word-$index'),
      tilePadding: EdgeInsets.zero,
      leading: IconButton(
        tooltip: t('Select token in document'),
        icon: const Icon(Icons.my_location),
        onPressed: () => widget.onReveal(token),
      ),
      title: Text('${index + 1}. ${token.text}'),
      subtitle: Text(info.join('\n')),
      children: [
        if (hint != null) ...[
          Text(
            '${hint.sense.id} · ${strings.filled('Cosine gap {}', [hint.gap.toStringAsFixed(3)])}',
          ),
          if (hint.reviewed && hint.examples.isNotEmpty)
            ExpansionTile(
              key: PageStorageKey('georges-examples-$index'),
              title: Text(t('Why this meaning?')),
              children: [
                Text(
                  t(
                    'The model compares your passage with normalized or expanded dictionary examples.',
                  ),
                ),
                for (final example in hint.examples)
                  ListTile(
                    title: SelectableText(
                      example.text,
                      key: PageStorageKey(example.text),
                    ),
                    subtitle: Text(
                      strings.filled('Cosine similarity {}', [
                        example.cosine.toStringAsFixed(3),
                      ]),
                    ),
                  ),
              ],
            ),
          for (final other in hint.alternatives)
            Text(
              '${t('Alternative')} · ${other.reviewed ? t('Reviewed') : t('Unverified OCR')} · ${other.id} · ${other.definition}',
            ),
          TextButton.icon(
            icon: const Icon(Icons.open_in_new, size: 16),
            label: Text(t('Open the scan at ETH Zürich')),
            onPressed: () async {
              final opened = await launchUrl(
                Uri.parse(hint.url),
                mode: LaunchMode.externalApplication,
              ).catchError((_) => false);
              if (!opened && context.mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: SelectableText(hint.url)));
              }
            },
          ),
        ],
        if (token.evidence.isNotEmpty)
          Text(strings.filled('Evidence: {}', [token.evidence.join(' · ')])),
        for (final r in token.readings)
          ListTile(
            title: Text('${r.form} · ${r.lemma} · ${r.pos}'),
            subtitle: Text(
              [
                r.features,
                r.citation,
                r.source,
              ].where((s) => s.isNotEmpty).join('\n'),
            ),
          ),
        Wrap(
          children: [
            for (final lemma in token.readings.map((r) => r.lemma).toSet())
              TextButton(
                onPressed: () => _inflections(context, lemma),
                child: Text(strings.filled('Inflect {}', [lemma])),
              ),
          ],
        ),
      ],
    );
  }

  Future<void> _inflections(BuildContext context, String lemma) {
    final t = StudioStrings.of(context).productivity;
    final forms = inflectLatin(lemma);
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(lemma),
        content: SizedBox(
          width: 460,
          child: forms.isEmpty
              ? Text(t('No known inflections.'))
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: forms.length,
                  itemBuilder: (context, index) {
                    final r = forms[index];
                    return ListTile(
                      title: Text(r.form),
                      subtitle: Text('${r.pos} · ${r.features}'),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(t('Close')),
          ),
        ],
      ),
    );
  }
}
