import 'dart:convert';
import 'dart:io';

import 'package:crisp_language/classical.dart';
import 'package:crispoffice_cli/crispoffice_cli.dart';
import 'package:crispoffice_cli/georges.dart';
import 'package:test/test.dart';

void main() {
  const text = '😀 creavit, creavit liberos.';
  final query = GeorgesQuery(analyzeLatin(text));
  const result = {
    'start': 14,
    'end': 21,
    'text': 'creavit',
    'lemma': 'creo',
    'id': 'example.1',
    'definition': 'erschaffen',
    'gap': 0.1,
    'alternatives': [
      {'id': 'example.2', 'definition': 'wählen'},
    ],
    'url': 'https://www.e-rara.ch/zut/content/pageview/28180404',
    'reviewed': false,
  };
  Map<String, Object?> response(List<Object?> items) => {
    'model': 'georges-1843-v1',
    'source': 'georges-1843',
    'results': items,
  };

  test('only dictionary lemmas of one class use original byte ranges', () {
    expect(query.request(), {
      'text': text,
      'tokens': [
        for (final i in [5, 14])
          {
            'start': i,
            'end': i + 7,
            'text': 'creavit',
            'lemma': 'creo',
            'pos': 'VERB',
          },
      ],
    });
    final suggestions = query.decode(response([result]));
    expect(suggestions.keys, [1]);
    expect(suggestions[1]!.alternatives.single.definition, 'wählen');
    expect(suggestions[1]!.reviewed, isFalse);
  });

  test('only complete ranked examples for the reviewed sense survive JSON', () {
    const first = {'id': 'example.1', 'text': 'creavit', 'cosine': 0.9};
    const second = {'id': 'example.1', 'text': 'creare', 'cosine': 0.8};
    GeorgesHint decode(Object? pair, {bool reviewed = true}) => query.decode(
      response([
        {...result, 'reviewed': reviewed, 'model_examples': pair},
      ]),
    )[1]!;
    const pair = [first, second];
    expect(decode(pair).toJson()['model_examples'], pair);
    expect(decode(pair, reviewed: false).examples, isEmpty);
    for (final invalid in [
      null,
      [first],
      [second, first],
      [
        first,
        {...first, 'text': ' creavit '},
      ],
      [
        first,
        {...second, 'id': 'example.2'},
      ],
      [
        first,
        {...second, 'cosine': double.nan},
      ],
      [
        first,
        {...second, 'cosine': -1.1},
      ],
      [
        first,
        {...second, 'text': 'a' * 321},
      ],
    ]) {
      final hint = decode(invalid);
      expect(hint.sense.definition, 'erschaffen');
      expect(hint.toJson().containsKey('model_examples'), isFalse);
    }
  });

  test('spelling suggestions never become dictionary targets', () {
    final analysis = analyzeLatin('presbitero creavit');
    expect(analysis.tokens.first.issue, 'spelling');
    expect(analysis.tokens.first.preferred?.lemma, 'presbyter');
    final tokens = GeorgesQuery(analysis).request()['tokens'] as List;
    expect(tokens, [
      {
        'start': 11,
        'end': 18,
        'text': 'creavit',
        'lemma': 'creo',
        'pos': 'VERB',
      },
    ]);
  });

  test('fixed readings govern only their exact occurrences', () {
    final form = lookupLatin('liberos').firstWhere((r) => r.pos == 'noun');
    final selected = analyzeLatin('liberos liberos', choices: {8: form.id});
    final tokens = GeorgesQuery(selected).request()['tokens'] as List<Object?>;
    expect(tokens, [
      {
        'start': 8,
        'end': 15,
        'text': 'liberos',
        'lemma': form.lemma,
        'pos': 'NOUN',
      },
    ]);
    final supplied = analyzeLatin('liberos liberos', supplied: {8: form});
    expect(GeorgesQuery(supplied).request()['tokens'], tokens);
  });

  test('mismatched and duplicate suggestions never attach', () {
    expect(query.decode(response([result, result])), isEmpty);
    for (final mutation in [
      {'start': 5},
      {'lemma': 'credo'},
      {'text': 'creo'},
      {'gap': double.nan},
      {'gap': -1},
      {'gap': 0.034},
      {'url': 'https://other.invalid'},
      {'url': 'https://www.e-rara.ch/zut/content/pageview/1?unexpected'},
    ]) {
      expect(
        query.decode(
          response([
            {...result, ...mutation},
          ]),
        ),
        isEmpty,
      );
    }
    for (final key in ['source', 'model']) {
      expect(
        () => query.decode({
          ...response([result]),
          key: 'another',
        }),
        throwsFormatException,
      );
    }
  });

  test('live CLI aligns the reviewed Georges sense to creavit', () async {
    const sentence = 'Deus creavit caelum et terram.';
    final output = StringBuffer();
    final errors = StringBuffer();
    expect(
      await runCrispOffice(
        ['--json', 'nlp', 'latin', '--georges', '-'],
        output: output,
        errors: errors,
        readStdin: () async => sentence,
      ),
      0,
      reason: errors.toString(),
    );
    final doc = jsonDecode(output.toString()) as Map<String, Object?>;
    final georges = doc['georges'] as Map<String, Object?>;
    final results = (georges['results'] as List<Object?>)
        .cast<Map<String, Object?>>();
    final sense = results.singleWhere((r) => r['token'] == 1);
    expect(doc['text'], sentence);
    expect(sense['definition'], contains('erschaffen'));
    expect(sense['alternatives'], isNotEmpty);
    expect(sense['model_examples'], hasLength(2));
    expect(sense['url'], result['url']);
  }, skip: Platform.environment['CRISPOFFICE_GEORGES_LIVE'] != '1');

  test('long passages fail before sending', () {
    final large = GeorgesQuery(analyzeLatin('amo ' * 257));
    expect(large.tooLong, isTrue);
    expect(large.send(), throwsFormatException);
  });

  test('plain apply cannot discard requested dictionary results', () async {
    final output = StringBuffer();
    final errors = StringBuffer();
    expect(
      await runCrispOffice(
        ['nlp', 'latin', '--georges', '--apply', '-'],
        output: output,
        errors: errors,
        readStdin: () async => text,
      ),
      64,
    );
    expect(output.isEmpty, isTrue);
    expect(errors.toString(), contains('Use --json'));
  });
}
