import 'package:crisp_diacritics/crisp_diacritics.dart'
    show LatinToArabic, MarkedScript;
import 'package:crisp_marker/crisp_marker.dart';
import 'package:flutter/material.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

import 'studio_arabic_morph_host.dart';
import 'studio_greek_readings.dart';
import 'studio_hebrew_readings.dart';
import 'studio_marker_review.dart';
import 'studio_reading_editor.dart';
import 'studio_strings.dart';

/// Which of the words get marks by the rules: shows each of [words] with them,
/// in its other readings and as it is, and returns [changes] without those that the user does not
/// want; null if the user cancels.
Future<List<List<OfficeTextChange>>?> showStudioMarksReview(
  BuildContext context, {
  required String title,
  required List<String> texts,
  required List<List<OfficeTextChange>> changes,
  required List<StudioRuleWord> words,
  required MarkedScript script,
  required StudioLanguage language,
  StudioArabicMorphHost? arabicHost,
  void Function(String letters, String reading)? onChosen,
}) async {
  final all = [
    for (final word in words)
      StudioDoubtfulWord(
        word.text,
        MarkedWord(word.start, word.end, word.marked, [
          for (final reading in {
            ...word.others,
            texts[word.text].substring(word.start, word.end),
          })
            if (reading != word.marked) reading,
        ], word.unsure ? 0 : 1),
      ),
  ];
  for (final (i, word) in words.indexed) {
    if (word.learned case final reading?) {
      all[i].choice = all[i].readings.indexOf(reading);
    }
  }
  String t(String en, String de, String ar) => _in(language, en, de, ar);
  final insert = await _review(
    context,
    title: title,
    introduction: words.any((word) => word.others.isNotEmpty)
        ? t(
            'Which reading is meant?',
            'Welche Lesart ist gemeint?',
            'أي قراءة هي المقصودة؟',
          )
        : t(
            'With marks, or as it is now?',
            'Mit Zeichen oder so, wie es jetzt ist?',
            'بعلامات أم كما هي الآن؟',
          ),
    change: t('Mark all', 'Alle mit Zeichen', 'الكل بعلامات'),
    insert: t('Insert marks', 'Zeichen einfügen', 'إدراج العلامات'),
    texts: texts,
    words: all,
    textDirection: script == MarkedScript.greek
        ? TextDirection.ltr
        : TextDirection.rtl,
    language: language,
    script: script,
    arabicHost: arabicHost,
  );
  if (!insert) return null;
  if (onChosen != null) {
    studioChosenReadings(texts, words, all, script).forEach(onChosen);
  }
  return studioWithReadings(texts, changes, all);
}

/// The readings that the user took for words that the rules do not know, other
/// than what the rules or an earlier choice proposed, and always alike.
Map<String, String> studioChosenReadings(
  List<String> texts,
  List<StudioRuleWord> words,
  List<StudioDoubtfulWord> choices,
  MarkedScript script,
) {
  final taken = <String, Set<String>>{}, changed = <String>{};
  for (final (i, word) in words.indexed) {
    if (!word.unknown) continue;
    final reading = choices[i].readings[choices[i].choice];
    final letters = texts[word.text].substring(word.start, word.end);
    final (key, alone) = switch (script) {
      MarkedScript.greek => (
        studioGreekKey(letters),
        studioGreekAlone(reading),
      ),
      MarkedScript.hebrew => (
        studioHebrewKey(letters),
        studioHebrewAlone(reading, word.marked),
      ),
      MarkedScript.arabic => ('', ''),
    };
    if (reading == letters || alone.isEmpty) continue;
    (taken[key] ??= {}).add(alone);
    if (reading != (word.learned ?? word.marked)) changed.add(key);
  }
  return {
    for (final MapEntry(:key, :value) in taken.entries)
      if (changed.contains(key) && value.length == 1) key: value.single,
  };
}

/// How the words in Latin letters are written in Arabic: shows the spellings
/// of each of [words] and the word as it is, and returns [changes] with those
/// that the user takes; null if the user cancels. [onChosen] is told the Latin
/// letters and the Arabic of each word that got another spelling than the first
/// one, unless the user spells it in several ways.
Future<List<List<OfficeTextChange>>?> showStudioSpellingsReview(
  BuildContext context, {
  required String title,
  required List<String> texts,
  required List<List<OfficeTextChange>> changes,
  required List<StudioSpelledWord> words,
  required StudioLanguage language,
  void Function(String latin, String arabic)? onChosen,
}) async {
  final all = [
    for (final word in words)
      StudioDoubtfulWord(
        word.text,
        MarkedWord(word.start, word.end, word.spellings.first, [
          ...word.spellings.skip(1),
          texts[word.text].substring(word.start, word.end),
        ], word.unsure ? 0 : 1),
      ),
  ];
  String t(String en, String de, String ar) => _in(language, en, de, ar);
  final insert = await _review(
    context,
    title: title,
    introduction: t(
      'Which spelling is meant?',
      'Welche Schreibung ist gemeint?',
      'أي كتابة هي المقصودة؟',
    ),
    change: t('Convert all', 'Alle umwandeln', 'تحويل الكل'),
    insert: t('Convert', 'Umwandeln', 'تحويل'),
    texts: texts,
    words: all,
    textDirection: TextDirection.ltr,
    language: language,
  );
  if (!insert) return null;
  if (onChosen != null) {
    studioChosenSpellings(texts, all).forEach(onChosen);
  }
  return studioWithSpellings(changes, all);
}

/// The words that the user spells otherwise than proposed, and always alike.
Map<String, String> studioChosenSpellings(
  List<String> texts,
  List<StudioDoubtfulWord> words,
) {
  final chosen = <String, Set<int>>{}, out = <String, String>{};
  for (final w in words) {
    final latin = texts[w.text].substring(w.word.start, w.word.end);
    (chosen[latin] ??= {}).add(w.choice);
    out[latin] = w.readings[w.choice];
  }
  return out..removeWhere(
    (latin, arabic) =>
        arabic == latin ||
        chosen[latin]!.length > 1 ||
        chosen[latin]!.single == 0,
  );
}

/// [changes] with the spellings that the user has chosen. The last reading of
/// each word is the word as it was.
List<List<OfficeTextChange>> studioWithSpellings(
  List<List<OfficeTextChange>> changes,
  List<StudioDoubtfulWord> words,
) {
  final byPlace = {for (final w in words) (w.text, w.word.start): w};
  final byEnd = {for (final w in words) (w.text, w.word.end): w};
  bool stays(StudioDoubtfulWord? word) =>
      word != null && word.choice == word.readings.length - 1;
  return [
    for (final (i, list) in changes.indexed)
      [
        for (final change in list)
          if (byPlace[(i, change.start)] case final word?
              when word.word.end == change.end) ...[
            if (!stays(word))
              (
                start: change.start,
                end: change.end,
                text: word.readings[word.choice],
              ),
          ] else if (byEnd[(i, change.start)] case final word?) ...[
            // The space after "and" and the article goes only between Arabic
            // words, and punctuation follows the word before it.
            if (!stays(word) &&
                (change.text.isNotEmpty ||
                    LatinToArabic.joinsNext(word.readings[word.choice]) &&
                        !stays(byPlace[(i, change.end)])))
              change,
          ] else
            change,
      ],
  ];
}

String _in(StudioLanguage language, String en, String de, String ar) =>
    switch (language) {
      StudioLanguage.en => en,
      StudioLanguage.de => de,
      StudioLanguage.ar => ar,
    };

Future<bool> _review(
  BuildContext context, {
  required String title,
  required String introduction,
  required String change,
  required String insert,
  required List<String> texts,
  required List<StudioDoubtfulWord> words,
  required TextDirection textDirection,
  required StudioLanguage language,
  StudioArabicMorphHost? arabicHost,
  MarkedScript? script,
}) async {
  final direction = Directionality.of(context);
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => Directionality(
          textDirection: direction,
          child: _ReviewDialog(
            title: title,
            introduction: introduction,
            change: change,
            insert: insert,
            texts: texts,
            words: words,
            textDirection: textDirection,
            language: language,
            arabicHost: arabicHost,
            script: script,
          ),
        ),
      ) ??
      false;
}

/// A word in Latin letters with its likeliest [spellings] in Arabic, in the
/// text with the number [text].
typedef StudioSpelledWord = ({
  int text,
  int start,
  int end,
  List<String> spellings,
  bool unsure,
});

/// A word that the rules add marks to, in the text with the number [text].
typedef StudioRuleWord = ({
  int text,
  int start,
  int end,
  String marked,
  List<String> others,

  /// Whether the rules only guess at the word or leave it.
  bool unknown,

  /// The one of [others] that the user took for the word before, if any.
  String? learned,
  bool unsure,
});

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog({
    required this.title,
    required this.introduction,
    required this.change,
    required this.insert,
    required this.texts,
    required this.words,
    required this.textDirection,
    required this.language,
    this.arabicHost,
    this.script,
  });

  /// [change] is on the button that takes the first reading of all words.
  final String title, introduction, change, insert;
  final List<String> texts;
  final List<StudioDoubtfulWord> words;
  final TextDirection textDirection;
  final StudioLanguage language;

  final StudioArabicMorphHost? arabicHost;

  /// The marks that the user can set themselves, if any.
  final MarkedScript? script;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  List<StudioDoubtfulWord> get _all => widget.words;
  late final List<StudioDoubtfulWord> _unsure = [
    for (final word in _all)
      if (word.word.sure == 0) word,
  ];
  late final bool _split = _unsure.isNotEmpty && _unsure.length < _all.length;
  late bool _onlyUnsure = _split;

  List<StudioDoubtfulWord> get _shown => _onlyUnsure ? _unsure : _all;

  String _t(String en, String de, String ar) =>
      _in(widget.language, en, de, ar);

  Future<String?> _lookup(StudioDoubtfulWord entry) async {
    final host = widget.arabicHost!;
    final key = host.configurationKey;
    final readings = arabicVowelReadings(
      host.morphology,
      widget.texts[entry.text],
      entry.word.start,
      entry.word.end,
      contextual: host.grammarReading == ArabicGrammarReading.contextual,
    );
    final source = host.status.bundle;
    const style = TextStyle(fontFamily: 'Noto Naskh Arabic', fontSize: 24);
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(source.displayName),
        content: SizedBox(
          width: 440,
          height: 320,
          child: FutureBuilder<List<ArabicVowelReading>>(
            future: readings,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final items = snapshot.data;
              if (items == null || key != host.configurationKey) {
                return Text(
                  _t(
                    'Dictionary unavailable.',
                    'Wörterbuch nicht verfügbar.',
                    'المعجم غير متاح.',
                  ),
                );
              }
              if (items.isEmpty) {
                return Text(
                  _t(
                    'No reading matches the letters and existing marks.',
                    'Keine Lesart passt zu den Buchstaben und vorhandenen Zeichen.',
                    'لا توجد قراءة توافق الحروف والحركات الحالية.',
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (items.first.rank != null)
                    Text(
                      _t(
                        'Ordered by sentence context',
                        'Nach Satzkontext geordnet',
                        'مرتبة حسب سياق الجملة',
                      ),
                    ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (context, i) {
                        final item = items[i];
                        return ListTile(
                          title: Text(
                            item.text,
                            style: style,
                            textDirection: TextDirection.rtl,
                          ),
                          subtitle: Text(
                            [
                              if (item.lemma.isNotEmpty)
                                "${_t('Lemma', 'Lemma', 'المدخل')}  ${item.lemma}",
                              if (item.root.isNotEmpty)
                                "${_t('Root', 'Wurzel', 'الجذر')}  ${item.root}",
                            ].join('   ·   '),
                            style: const TextStyle(
                              fontFamilyFallback: ['Noto Naskh Arabic'],
                            ),
                          ),
                          onTap: () => Navigator.pop(context, item.text),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_t('Cancel', 'Abbrechen', 'إلغاء')),
          ),
        ],
      ),
    );
    return key == host.configurationKey ? choice : null;
  }

  /// Takes the first reading of all words that are shown, or leaves them.
  void _choose({required bool first}) => setState(() {
    for (final word in _shown) {
      word.choice = first
          ? 0
          : word.readings.indexOf(
              widget.texts[word.text].substring(word.word.start, word.word.end),
            );
    }
  });

  @override
  Widget build(BuildContext context) => AlertDialog(
    semanticLabel: widget.title,
    // On a phone the words need the room.
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    contentPadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
    content: SizedBox(
      width: 520,
      child: StudioMarkerReview(
        title: widget.title,
        introduction: widget.introduction,
        header: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_split)
              SegmentedButton<bool>(
                key: const ValueKey('studio-marks-review-filter'),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: true,
                    label: Text(
                      _t(
                        'Uncertain: ${_unsure.length}',
                        'Unsicher: ${_unsure.length}',
                        'غير مؤكدة: ${_unsure.length}',
                      ),
                    ),
                  ),
                  ButtonSegment(
                    value: false,
                    label: Text(
                      _t(
                        'All: ${_all.length}',
                        'Alle: ${_all.length}',
                        'الكل: ${_all.length}',
                      ),
                    ),
                  ),
                ],
                selected: {_onlyUnsure},
                onSelectionChanged: (now) =>
                    setState(() => _onlyUnsure = now.single),
              )
            else
              Text(
                _t(
                  'Words: ${_all.length}',
                  'Wörter: ${_all.length}',
                  'الكلمات: ${_all.length}',
                ),
              ),
            TextButton(
              key: const ValueKey('studio-marks-review-all'),
              onPressed: () => _choose(first: true),
              child: Text(widget.change),
            ),
            TextButton(
              key: const ValueKey('studio-marks-review-none'),
              onPressed: () => _choose(first: false),
              child: Text(
                _t('Leave all', 'Alle so lassen', 'إبقاء الكل كما هو'),
              ),
            ),
          ],
        ),
        everywhere: (words) => _t(
          'The same for this word everywhere (+$words)',
          'Bei diesem Wort überall so (+$words)',
          'الأمر نفسه لهذه الكلمة في كل موضع (+$words)',
        ),
        lookup: widget.arabicHost == null ? null : _lookup,
        lookupTooltip: _t(
          'Arabic dictionary readings',
          'Arabische Lesarten im Wörterbuch',
          'قراءات المعجم العربي',
        ),
        write: switch (widget.script) {
          null => null,
          final script => (word) => showStudioReadingEditor(
            context,
            word: word.readings[word.choice],
            script: script,
            language: widget.language,
          ),
        },
        writeTooltip: _t('Another reading', 'Andere Lesart', 'قراءة أخرى'),
        direction: widget.textDirection,
        texts: widget.texts,
        words: _shown,
      ),
    ),
    actions: [
      TextButton(
        key: const ValueKey('studio-marks-review-cancel'),
        onPressed: () => Navigator.pop(context),
        child: Text(_t('Cancel', 'Abbrechen', 'إلغاء')),
      ),
      FilledButton(
        key: const ValueKey('studio-marks-review-insert'),
        onPressed: () => Navigator.pop(context, true),
        child: Text(widget.insert),
      ),
    ],
  );
}
