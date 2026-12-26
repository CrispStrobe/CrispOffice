import 'package:crisp_marker/crisp_marker.dart';
import 'package:flutter/material.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

import 'studio_marker_review.dart';
import 'studio_strings.dart';

/// Which of the words get marks by the rules: shows each [StudioDoubtfulWord]
/// of [words] with and without them, and returns [changes] without those that
/// the user does not want; null if the user cancels.
Future<List<List<OfficeTextChange>>?> showStudioMarksReview(
  BuildContext context, {
  required String title,
  required List<String> texts,
  required List<List<OfficeTextChange>> changes,
  required List<StudioRuleWord> words,
  required TextDirection textDirection,
  required StudioLanguage language,
}) {
  final direction = Directionality.of(context);
  return showDialog<List<List<OfficeTextChange>>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Directionality(
      textDirection: direction,
      child: _MarksReviewDialog(
        title,
        texts,
        changes,
        words,
        textDirection,
        language,
      ),
    ),
  );
}

/// A word that the rules add marks to, in the text with the number [text].
typedef StudioRuleWord = ({
  int text,
  int start,
  int end,
  String marked,
  bool unsure,
});

class _MarksReviewDialog extends StatefulWidget {
  const _MarksReviewDialog(
    this.title,
    this.texts,
    this.changes,
    this.words,
    this.textDirection,
    this.language,
  );
  final String title;
  final List<String> texts;
  final List<List<OfficeTextChange>> changes;
  final List<StudioRuleWord> words;
  final TextDirection textDirection;
  final StudioLanguage language;

  @override
  State<_MarksReviewDialog> createState() => _MarksReviewDialogState();
}

class _MarksReviewDialogState extends State<_MarksReviewDialog> {
  late final List<StudioDoubtfulWord> _all = [
    for (final word in widget.words)
      StudioDoubtfulWord(
        word.text,
        MarkedWord(word.start, word.end, word.marked, [
          widget.texts[word.text].substring(word.start, word.end),
        ], word.unsure ? 0 : 1),
      ),
  ];
  late final List<StudioDoubtfulWord> _unsure = [
    for (final word in _all)
      if (word.word.sure == 0) word,
  ];
  late final bool _split = _unsure.isNotEmpty && _unsure.length < _all.length;
  late bool _onlyUnsure = _split;

  List<StudioDoubtfulWord> get _shown => _onlyUnsure ? _unsure : _all;

  String _t(String en, String de, String ar) => switch (widget.language) {
    StudioLanguage.en => en,
    StudioLanguage.de => de,
    StudioLanguage.ar => ar,
  };

  void _choose(int choice) => setState(() {
    for (final word in _shown) {
      word.choice = choice;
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
        introduction: _t(
          'With marks, or as it is now?',
          'Mit Zeichen oder so, wie es jetzt ist?',
          'بعلامات أم كما هي الآن؟',
        ),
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
              onPressed: () => _choose(0),
              child: Text(_t('Mark all', 'Alle mit Zeichen', 'الكل بعلامات')),
            ),
            TextButton(
              key: const ValueKey('studio-marks-review-none'),
              onPressed: () => _choose(1),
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
        onPressed: () => Navigator.pop(
          context,
          studioWithReadings(widget.texts, widget.changes, _all),
        ),
        child: Text(_t('Insert marks', 'Zeichen einfügen', 'إدراج العلامات')),
      ),
    ],
  );
}
