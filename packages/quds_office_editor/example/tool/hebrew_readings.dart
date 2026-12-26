// Makes assets/readings/hebrew.txt, the Hebrew words that the rules of
// crisp-diacritics point wrongly in some places, with their readings.
//
//     dart run tool/hebrew_readings.dart <crisp-diacritics>/data
//
// The folder needs the corpora that scripts/prepare_hebrew_data.py of that
// repository writes. The readings are counted in the texts that the rules were
// made from. Which words need them is seen in texts that the rules were not
// made from: the literary "dev" text and every other block of 2000 lines of the
// classical and modern test texts. The other blocks, and the literary and Dicta
// test texts, stay unseen and tell how good the list is.
import 'dart:io';
import 'dart:isolate';

import 'package:crisp_diacritics/crisp_diacritics.dart';

const _marks = {MarkKind.hebrewPoints, MarkKind.hebrewAccents};
const _dagesh = 0x5BC, _meteg = 0x5BD, _vav = 0x5D5, _he = 0x5D4;
final _word = RegExp(r"[\p{L}\p{M}'’׳״]+", unicode: true);

/// The parts of the literary texts that are read side by side.
const _parts = 3;

/// A form with fewer places than this is taken for a slip of the pen.
const _places = 3;
const _share = .02;

/// A word is offered with its readings if one of them would have mended so many
/// mistakes, and is in doubt if it would have done so in so many of its places.
const _offered = 2, _doubted = 3, _doubtedShare = .2;

Future<void> main(List<String> arguments) async {
  final data = arguments.single;
  final (counts, checks) = await (
    Future.wait([
      for (var i = 0; i < _parts; i++)
        Isolate.run(() => _count('$data/hebrew_literary_train.txt', i, 5)),
      Isolate.run(() => _count('$data/hebrew_classical_train.txt', 0, 1)),
      Isolate.run(() => _count('$data/hebrew_modern_train.txt', 0, 1)),
    ]),
    Future.wait([
      for (var i = 0; i < 2; i++)
        Isolate.run(() => _check('$data/hebrew_literary_dev.txt', i, 2)),
      for (final kind in ['classical', 'modern'])
        Isolate.run(
          () => _check('$data/hebrew_${kind}_test.txt', 0, 1, half: true),
        ),
    ]),
  ).wait;

  final forms = <String, Map<String, int>>{};
  for (final part in counts) {
    part.forEach((form, n) {
      final word = forms[withoutMarks(form, _marks)] ??= {};
      word[form] = (word[form] ?? 0) + n;
    });
  }
  final all = <String, int>{}, wrong = <String, Map<String, int>>{};
  for (final (seen, mistakes) in checks) {
    seen.forEach((word, n) => all[word] = (all[word] ?? 0) + n);
    mistakes.forEach((want, n) {
      final word = wrong[withoutMarks(want, _marks)] ??= {};
      word[want] = (word[want] ?? 0) + n;
    });
  }

  final lines = <String>[];
  for (final MapEntry(key: word, value: mistakes) in wrong.entries) {
    final readings = _readings(forms[word] ?? const {});
    final soft = readings.map(_soft).toSet();
    var mended = 0;
    mistakes.forEach((want, n) {
      if (soft.contains(_soft(want))) mended += n;
    });
    if (readings.length < 2 || mended < _offered) continue;
    final doubted = mended >= _doubted && mended >= _doubtedShare * all[word]!;
    lines.add('${doubted ? '? ' : ''}${readings.map(compose).join(' ')}');
  }
  lines.sort(
    (a, b) => a.replaceAll('? ', '').compareTo(b.replaceAll('? ', '')),
  );
  File('assets/readings/hebrew.txt')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync('${lines.join('\n')}\n');
  final doubted = lines.where((line) => line.startsWith('?')).length;
  stdout.writeln('${lines.length} words, $doubted of them in doubt');
}

/// How often each pointed form stands in every [of]th line from [first] on.
Map<String, int> _count(String file, int first, int of) {
  final out = <String, int>{};
  final lines = File(file).readAsLinesSync();
  for (var i = first; i < lines.length; i += of) {
    for (final match in _word.allMatches(lines[i])) {
      final word = match[0]!, bare = withoutMarks(word, _marks);
      if (bare == word || bare.length < 2) continue;
      final form = _form(word);
      out[form] = (out[form] ?? 0) + 1;
    }
  }
  return out;
}

/// How often each word stands in the text, and the forms that the rules miss.
(Map<String, int>, Map<String, int>) _check(
  String file,
  int first,
  int of, {
  bool half = false,
}) {
  final rules = Diacritizer.read(
    File('../../crisp_diacritics/lib/assets/hebrew.cdr').readAsBytesSync(),
  );
  final seen = <String, int>{}, mistakes = <String, int>{};
  final lines = File(file).readAsLinesSync();
  for (var i = first; i < lines.length; i += of) {
    if (half && (i ~/ 2000).isOdd) continue;
    final bare = withoutMarks(lines[i], _marks);
    final words = _word.allMatches(bare).toList();
    final want = _word.allMatches(lines[i]).toList();
    final have = _word.allMatches(rules.convert(bare)).toList();
    final known = _word
        .allMatches(
          rules.convert(bare, options: const {MarkOption.knownWordsOnly}),
        )
        .toList();
    if (want.length != words.length ||
        have.length != words.length ||
        known.length != words.length) {
      continue;
    }
    for (final (k, match) in words.indexed) {
      final word = match[0]!;
      // Guesses count as uncertain anyway.
      if (word.length < 2 || want[k][0] == word || known[k][0] != have[k][0]) {
        continue;
      }
      seen[word] = (seen[word] ?? 0) + 1;
      if (_essence(want[k][0]!) == _essence(have[k][0]!)) continue;
      final form = _form(want[k][0]!);
      mistakes[form] = (mistakes[form] ?? 0) + 1;
    }
  }
  return (seen, mistakes);
}

/// The forms that are frequent enough, the most frequent first, and only one of
/// those that differ in nothing but dagesh.
List<String> _readings(Map<String, int> forms) {
  final total = forms.values.fold(0, (a, b) => a + b);
  final byCount = forms.entries.toList()
    ..sort(
      (a, b) => a.value == b.value ? a.key.compareTo(b.key) : b.value - a.value,
    );
  final out = <String>[], seen = <String>{};
  for (final MapEntry(key: form, value: n) in byCount) {
    if (n < _places || n < _share * total || out.length == 5) break;
    // An edition that does not point its shins
    if (_bareShin.hasMatch(form)) continue;
    if (seen.add(_soft(form))) out.add(form);
  }
  return out;
}

final _bareShin = RegExp('ש(?![\u05B0-\u05BC]*[\u05C1\u05C2])');

String _soft(String form) => form.replaceAll(String.fromCharCode(_dagesh), '');

/// [word] without meteg, and with a dagesh in the first letter if it can have
/// one: that depends on the word before.
String _form(String word) {
  final runes = decompose(word).where((c) => c != _meteg).toList();
  if (!'בגדכפת'.runes.contains(runes.first)) return String.fromCharCodes(runes);
  final end = runes.indexWhere((c) => !isMark(c), 1);
  final marks = runes.sublist(1, end < 0 ? runes.length : end)..remove(_dagesh);
  return String.fromCharCodes(
    decompose(
      String.fromCharCodes([
        runes.first,
        ...marks,
        _dagesh,
        if (end > 0) ...runes.skip(end),
      ]),
    ),
  );
}

/// [word] without what editions leave out at will: dagesh, but not the dot of a
/// shuruq or mappiq, meteg, and the special signs for two vowels.
String _essence(String word) {
  final runes = decompose(word);
  final last = runes.lastIndexWhere((c) => !isMark(c));
  return String.fromCharCodes([
    for (final (i, c) in runes.indexed)
      if (c != _meteg &&
          (c != _dagesh ||
              i > 0 && runes[i - 1] == _vav ||
              i > last && runes[last] == _he))
        switch (c) {
          0x5C7 => 0x5B8, // Qamats qatan
          0x5BA => 0x5B9, // Holam haser
          _ => c,
        },
  ]);
}
