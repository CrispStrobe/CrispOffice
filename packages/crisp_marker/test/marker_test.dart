import 'dart:convert';

import 'package:crisp_marker/crisp_marker.dart';
import 'package:test/test.dart';

/// Tiny models with random weights, and what PyTorch makes of them. The scripts
/// of CrispEmbed in tools/diacritics write such models.
void main() {
  // Browsers cannot read files.
  late final Map<Object?, Object?> files;
  setUpAll(() async {
    files = await spawnHybridUri('fixtures.dart').stream.first as Map<Object?, Object?>;
  });

  for (final kind in ['lstm', 'gru']) {
    late final Marker marker;
    late final String text, marked;
    setUpAll(() {
      marker = Marker.read(base64.decode(files['marker-$kind.gguf']! as String));
      final expected = jsonDecode(files['marker.json']! as String) as Map<String, dynamic>;
      {'text': text as String, 'marked': marked as String} = expected[kind] as Map<String, dynamic>;
    });

    test('$kind: the marks are those of the original', () {
      final changes = marker.changes(text);
      expect(applyChanges(text, changes), marked);
      for (final c in changes) {
        expect(c.text, startsWith(text[c.start]));
        expect(c.text.length, greaterThan(c.end - c.start));
      }
    });

    test('$kind: what is marked stays', () {
      expect(applyChanges(marked, marker.changes(marked)), marked);
    });

    test('$kind: only the range changes, and is read with the rest', () {
      final all = marker.changes(text), end = text.length ~/ 2;
      expect(marker.changes(text, start: 3, end: end), [
        for (final c in all)
          if (c.start >= 3 && c.end <= end) c,
      ]);
      expect(marker.changes('$text ...', start: text.length), isEmpty);
    });

    test('$kind: texts do not change each other', () {
      final texts = ['ab', text, '', '𝔸 $text', 'cab abc', '. ,', text.substring(5)];
      expect(marker.steps(texts).last, [for (final t in texts) marker.changes(t)]);
    });

    test('$kind: words come with a second reading and how sure the model is', () {
      for (final source in [text, '𝔸𝔸 $text', marked, 'a\u{640}b, c-ab']) {
        final words = <MarkedWord>[];
        final changes = marker.steps([source], onWord: (i, w) => words.add(w)).last!.single;
        final all = applyChanges(source, changes);
        expect(
          [for (final w in words) ...w.changesTo(w.text, source)],
          [
            for (final c in changes)
              if (c.text != source.substring(c.start, c.end)) c,
          ],
        );
        var end = 0;
        for (final w in words) {
          expect(w.start, greaterThanOrEqualTo(end));
          end = w.end;
          expect(all, contains(w.text));
          expect(w.sure, inInclusiveRange(0, 1));
          final other = w.changesTo(w.other, source);
          final made = applyChanges(source, other);
          // Only marks are added, and one letter differs from the first reading.
          expect(made.substring(w.start), startsWith(w.other));
          expect(source.substring(w.start, w.end).runes.every(w.other.runes.contains), isTrue);
          if (w.other != w.text) expect(w.isDoubtful, w.sure < Marker.doubtful);
        }
        expect(words.map((w) => w.other).join(' '), isNot(words.map((w) => w.text).join(' ')));
        expect(() => words.first.changesTo('', source), throwsArgumentError);
      }
      // Outside the range nothing is told.
      final some = <MarkedWord>[];
      marker
          .steps([text], ranges: [(start: 3, end: text.length ~/ 2)], onWord: (_, w) => some.add(w))
          .last;
      expect(some.every((w) => w.start >= 3 && w.end <= text.length ~/ 2), isTrue);
    });

    test('$kind: places count in UTF-16', () {
      for (final c in marker.changes('𝔸𝔸 $text')) {
        expect('𝔸𝔸 $text'.substring(c.start, c.end), startsWith(c.text[0]));
      }
    });
  }

  test('other files are refused', () {
    expect(() => Marker.read(utf8.encode('not a model, only some text')), throwsFormatException);
  });

  test('the models are pinned', () {
    for (final m in markerModels) {
      expect(
        m.source,
        matches(RegExp(r'^https://huggingface\.co/.+/resolve/[0-9a-f]{40}/.+\.gguf$')),
      );
      expect(m.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
    }
  });
}
