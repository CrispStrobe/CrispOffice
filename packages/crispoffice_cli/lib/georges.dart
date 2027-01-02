/// Read-only suggestions from the user's local CrispNLP Georges helper.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crisp_language/classical.dart';

typedef _Json = Map<String, Object?>;
typedef GeorgesSense = ({String id, String definition, bool reviewed});

typedef GeorgesExample = ({String text, double cosine});

List<GeorgesExample> _examples(_Json result) {
  final raw = result['model_examples'];
  if (result['reviewed'] != true || raw is! List || raw.length != 2) {
    return const [];
  }
  final examples = <GeorgesExample>[];
  for (final item in raw) {
    if (item is! _Json || item['id'] != result['id']) return const [];
    final text = item['text'], score = item['cosine'];
    if (text is! String ||
        text.trim().isEmpty ||
        text.length > 320 ||
        score is! num ||
        !score.isFinite ||
        score.abs() > 1 ||
        examples.any((e) => e.text == text.trim() || e.cosine < score)) {
      return const [];
    }
    examples.add((text: text.trim(), cosine: score.toDouble()));
  }
  return examples;
}

class GeorgesHint {
  const GeorgesHint({
    required this.sense,
    required this.gap,
    required this.alternatives,
    required this.url,
    this.examples = const [],
  });

  final List<GeorgesExample> examples;
  final GeorgesSense sense;
  final double gap;
  final List<GeorgesSense> alternatives;
  final String url;
  bool get reviewed => sense.reviewed;

  Map<String, Object?> toJson() => {
    'id': sense.id,
    'definition': sense.definition,
    'gap': gap,
    'reviewed': reviewed,
    'url': url,
    if (reviewed && examples.isNotEmpty)
      'model_examples': [
        for (final example in examples)
          {'id': sense.id, 'text': example.text, 'cosine': example.cosine},
      ],
    'alternatives': [
      for (final s in alternatives)
        {'id': s.id, 'definition': s.definition, 'reviewed': s.reviewed},
    ],
  };
}

const georgesSource = 'georges-1843';
const georgesModel = 'georges-1843-v1';
const georgesUnavailable = 'Check the local Georges helper on 127.0.0.1:8766.';
const georgesTooLong = 'Select a shorter passage.';
const _pos = {
  'noun': 'NOUN',
  'verb': 'VERB',
  'adj': 'ADJ',
  'adv': 'ADV',
  'prep': 'ADP',
  'pron': 'PRON',
  'num': 'NUM',
  'interj': 'INTJ',
};

/// Use the original text's UTF-8 byte ranges, including any punctuation or
/// non-BMP characters before the target. Avoid guessing between headwords.
class GeorgesQuery {
  GeorgesQuery(this.analysis) {
    if (analysis.language != 'la') return;
    final wholeWord = RegExp(r'^\p{L}+$', unicode: true);
    for (final (index, token) in analysis.tokens.indexed) {
      // The service only accepts alphabetic tokens. A single decomposed
      // spelling must not invalidate all the other words in the paragraph.
      if (!wholeWord.hasMatch(token.text)) continue;
      final fixed =
          token.evidence.contains('choice') ||
          token.evidence.contains('edition');
      final keys = {
        for (final reading in fixed ? token.readings.take(1) : token.readings)
          if (reading.source != 'spelling') (reading.lemma, reading.pos),
      };
      if (keys.length != 1 || token.prediction?['pos'] == 'PROPN') continue;
      final (lemma, pos) = keys.single;
      if (lemma.isEmpty) continue;
      _tokens[index] = {
        'start': token.byteStart,
        'end': token.byteEnd,
        'text': token.text,
        'lemma': lemma,
        'pos': ?_pos[pos],
      };
    }
  }

  final LanguageAnalysis analysis;
  final _tokens = <int, _Json>{};
  bool get empty => _tokens.isEmpty;
  bool get tooLong => _tokens.length > 256 || analysis.text.length > 16384;

  Map<String, Object?> request() => {
    'text': analysis.text,
    'tokens': _tokens.values.toList(),
  };

  /// Index by the token in this snapshot. Unrecognized or duplicate ranges
  /// must never produce a hint for an adjacent occurrence of the same word.
  Map<int, GeorgesHint> decode(Object? data) {
    if (data is! _Json ||
        data['model'] != georgesModel ||
        data['source'] != georgesSource ||
        data['results'] is! List<Object?>) {
      throw const FormatException(georgesUnavailable);
    }
    final results = (data['results'] as List<Object?>).whereType<_Json>();
    final hints = <int, GeorgesHint>{};
    for (final MapEntry(key: index, value: target) in _tokens.entries) {
      final matches = results.where(
        (r) => r['start'] == target['start'] && r['end'] == target['end'],
      );
      final item = matches.singleOrNull;
      if (item == null ||
          item['text'] != target['text'] ||
          item['lemma'] != target['lemma']) {
        continue;
      }
      final gap = item['gap'];
      final reviewed = item['reviewed'];
      final alternatives = item['alternatives'];
      final url = item['url'];
      final sense = _sense(item);
      if (sense == null ||
          gap is! num ||
          !gap.isFinite ||
          gap < 0.035 ||
          alternatives is! List<Object?> ||
          reviewed is! bool ||
          url is! String) {
        continue;
      }
      if (!RegExp(
        r'^https://www\.e-rara\.ch/zut/content/pageview/[0-9]+$',
      ).hasMatch(url)) {
        continue;
      }
      hints[index] = GeorgesHint(
        sense: sense,
        examples: _examples(item),
        gap: gap.toDouble(),
        alternatives: [
          for (final alt in alternatives)
            if (_sense(alt) case final s? when s.id != sense.id) s,
        ],
        url: url,
      );
    }
    return hints;
  }

  GeorgesSense? _sense(Object? value) {
    if (value is! _Json) return null;
    if (value case {
      'id': final String id,
      'definition': final String gloss,
    } when id.isNotEmpty && gloss.trim().isNotEmpty) {
      return (id: id, definition: gloss, reviewed: value['reviewed'] == true);
    }
    return null;
  }

  Future<Map<int, GeorgesHint>> send() async {
    if (empty) return {};
    if (tooLong) throw const FormatException(georgesTooLong);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      return await _post(client).timeout(const Duration(seconds: 60));
    } on Exception {
      throw const FormatException(georgesUnavailable);
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<int, GeorgesHint>> _post(HttpClient client) async {
    final req = await client.postUrl(
      Uri.parse('http://127.0.0.1:8766/v1/georges'),
    );
    req.followRedirects = false;
    req.headers.contentType = ContentType.json;
    final body = utf8.encode(jsonEncode(request()));
    req.contentLength = body.length;
    req.add(body);
    final response = await req.close();
    if (response.statusCode != 200) {
      throw const FormatException(georgesUnavailable);
    }
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 4 * 1024 * 1024) {
        throw const FormatException(georgesUnavailable);
      }
      bytes.addAll(chunk);
    }
    return decode(jsonDecode(utf8.decode(bytes)));
  }
}
