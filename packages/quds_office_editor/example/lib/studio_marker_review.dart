import 'package:crisp_marker/crisp_marker.dart';
import 'package:flutter/material.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

/// A word that the model was not sure about, in one of the marked texts.
class StudioDoubtfulWord {
  StudioDoubtfulWord(this.text, this.word);

  /// The number of the text.
  final int text;
  final MarkedWord word;

  /// Whether the user prefers the model's second reading.
  bool takesOther = false;
}

/// [changes] with the second reading where the user prefers it.
List<List<OfficeTextChange>> studioWithReadings(
  List<String> texts,
  List<List<OfficeTextChange>> changes,
  Iterable<StudioDoubtfulWord> words,
) {
  final others = <int, List<MarkedWord>>{};
  for (final w in words) {
    if (w.takesOther) (others[w.text] ??= []).add(w.word);
  }
  return [
    for (final (i, list) in changes.indexed)
      if (others[i] case final chosen?) _with(texts[i], list, chosen) else list,
  ];
}

List<OfficeTextChange> _with(
  String text,
  List<OfficeTextChange> changes,
  List<MarkedWord> words,
) {
  words.sort((a, b) => a.start - b.start);
  final out = <OfficeTextChange>[];
  var next = 0;
  for (final word in words) {
    while (next < changes.length && changes[next].start < word.start) {
      out.add(changes[next++]);
    }
    while (next < changes.length && changes[next].start < word.end) {
      next++;
    }
    for (final c in word.changesTo(word.other, text)) {
      out.add((start: c.start, end: c.end, text: c.text));
    }
  }
  return out..addAll(changes.skip(next));
}

/// The words with both readings, each with the text around it.
class StudioMarkerReview extends StatefulWidget {
  const StudioMarkerReview({
    super.key,
    required this.title,
    required this.introduction,
    required this.texts,
    required this.words,
  });

  /// These stand above the words and scroll with them.
  final String title, introduction;
  final List<String> texts;
  final List<StudioDoubtfulWord> words;

  @override
  State<StudioMarkerReview> createState() => _StudioMarkerReviewState();
}

class _StudioMarkerReviewState extends State<StudioMarkerReview> {
  static const _style = TextStyle(
    fontFamily: 'Liberation Serif',
    fontFamilyFallback: ['Noto Naskh Arabic', 'Noto Serif Hebrew'],
    fontSize: 20,
    height: 1.5,
  );

  /// Up to [_context] characters before and after a word, cut at spaces.
  static const _context = 40;

  static String _before(String text, int start) {
    if (start <= _context) return text.substring(0, start);
    final from = text.indexOf(' ', start - _context);
    return '… ${text.substring(from < 0 || from >= start ? start : from + 1, start)}';
  }

  static String _after(String text, int end) {
    if (text.length - end <= _context) return text.substring(end);
    final to = text.lastIndexOf(' ', end + _context);
    return '${text.substring(end, to < end ? end : to)} …';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListView.separated(
      key: const ValueKey('studio-marker-review'),
      itemCount: widget.words.length + 1,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, row) {
        if (row == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 16),
                Text(widget.introduction),
              ],
            ),
          );
        }
        final i = row - 1;
        final entry = widget.words[i], word = entry.word;
        final text = widget.texts[entry.text];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    style: _style.copyWith(
                      fontSize: 15,
                      color: colors.onSurfaceVariant,
                    ),
                    children: [
                      TextSpan(text: _before(text, word.start)),
                      TextSpan(
                        text: text.substring(word.start, word.end),
                        style: TextStyle(
                          color: colors.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      TextSpan(text: _after(text, word.end)),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final other in [false, true])
                      ChoiceChip(
                        key: ValueKey('studio-reading-$i-${other ? 2 : 1}'),
                        label: Text(
                          other ? word.other : word.text,
                          style: _style,
                        ),
                        selected: entry.takesOther == other,
                        onSelected: (_) =>
                            setState(() => entry.takesOther = other),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
