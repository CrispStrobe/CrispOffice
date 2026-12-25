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
