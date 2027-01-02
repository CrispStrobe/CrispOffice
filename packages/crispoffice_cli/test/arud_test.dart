import 'dart:convert';
import 'dart:io';

import 'package:crispoffice_cli/arud.dart';
import 'package:crispoffice_cli/crispoffice_cli.dart';
import 'package:test/test.dart';

const _half = 'مُسْتَفْعِلُنْ مُسْتَفْعِلُنْ مُسْتَفْعِلُنْ';

void main() {
  test('diagnostics retain original line numbers including blank lines', () {
    final rows = ArudVerse.parse(
      'نص\r\n\r\nبيت # شعر\n',
      '{"status":"separator"}\n{"status":"separator"}\n{"status":"needs_vowels"}\n',
    );
    expect(rows.last.line, 3);
    expect(rows.last.text, 'بيت # شعر');
    expect(rows.last.matches, isEmpty);
    expect(rows[1].text, isEmpty);
  });
  test('review positions cannot count as exact matches', () {
    const review =
        '{"status":"first","first":"01","second":"10","ending":"لم","matches":[],"review":[{"form":"rajaz_tam","name":"الرجز","half":1,"position":1,"pattern":"10"}]}';
    final verse = ArudVerse.parse('سَ # لَمْ', review).single;
    expect(verse.matches, isEmpty);
    expect(verse.review.single['position'], 1);
    expect(
      () => ArudVerse.parse('x', review.replaceFirst('"first"', '"exact"')),
      throwsFormatException,
    );
    expect(
      () => ArudVerse.parse('x', review.replaceFirst('"half":1', '"half":3')),
      throwsFormatException,
    );
    expect(() => ArudVerse.parse('x\ny', review), throwsFormatException);
    expect(() => ArudVerse.parse('x', '{}'), throwsFormatException);
  });
  test('missing helper reports a setup error', () async {
    final errors = StringBuffer();
    final result = await runCrispOffice(
      [
        'linguistics',
        'arud',
        '--executable',
        '/missing-test-directory/crisp-arud',
        '-',
      ],
      readStdin: () async => '$_half # $_half',
      errors: errors,
    );
    expect(result, 1);
    expect(errors.toString(), contains('CRISP_ARUD_EXECUTABLE'));
  });
  if (Platform.environment.containsKey('CRISP_ARUD_EXECUTABLE')) {
    test(
      'native scan distinguishes exact rajaz, missing vowels and bad separators',
      () async {
        final output = StringBuffer();
        final errors = StringBuffer();
        final result = await runCrispOffice(
          ['--json', 'linguistics', 'arud', '-'],
          readStdin: () async =>
              '$_half # $_half\n$_half   $_half\nبيت # شعر\nنص\n',
          output: output,
          errors: errors,
        );
        expect(result, 0, reason: errors.toString());
        final data = jsonDecode(output.toString()) as ArudRecord;
        final verses = (data['verses'] as List<Object?>).cast<ArudRecord>();
        expect(verses.map((v) => v['status']), [
          'exact',
          'exact',
          'needs_vowels',
          'separator',
        ]);
        final matches = (verses.first['matches'] as List<Object?>)
            .cast<ArudRecord>();
        expect(matches.map((m) => m['form']), contains('rajaz_tam'));
        expect(verses.first['text'], '$_half # $_half');
      },
    );
  }
}
