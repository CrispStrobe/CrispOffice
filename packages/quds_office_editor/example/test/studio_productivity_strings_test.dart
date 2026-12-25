import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_studio/studio_productivity_strings.dart';
import 'package:quds_office_studio/studio_strings.dart';

const _files = [
  'studio_tasks.dart',
  'studio_calendar.dart',
  'studio_calendar_assistant.dart',
  'studio_calendar_grid.dart',
  'studio_productivity_export.dart',
];

/// Names of services.
const _untranslated = {
  'CalDAV',
  'Microsoft To Do',
  'Google Tasks',
  'Exchange EWS',
};

String _source(String file) => File('lib/$file').readAsStringSync();

void main() {
  bool translated(String text) {
    final german = const StudioStrings(StudioLanguage.de).productivity(text);
    final arabic = const StudioStrings(StudioLanguage.ar).productivity(text);
    return german != text && arabic != text;
  }

  test('every text that Tasks and Calendar look up is translated', () {
    // The first text of a call; both texts of `flag ? 'One' : 'Other'`.
    final call = RegExp(
      r"(?:\b_label|\btext|\btranslate|\bproductivity)\(\s*(?:\w+\s*\?\s*'([^'$\n]+)'\s*:\s*)?'([^'$\n]+)',?\s*\)",
    );
    final found = {
      for (final file in _files)
        for (final match in call.allMatches(_source(file))) ...[
          ?match[1],
          match[2]!,
        ],
    };
    expect(found.length, greaterThan(100));
    expect(found.where((text) => !translated(text)), isEmpty);
    for (final period in ['day', 'week', 'month']) {
      for (final text in [
        'Previous $period',
        'Next $period',
        'No events this $period.',
        'No more events this $period.',
      ]) {
        expect(translated(text), isTrue, reason: text);
      }
    }
  });

  test('no text is shown in English only', () {
    final literal = RegExp(
      r"(?:\bText\(|\b(?:tooltip|hintText|labelText|helperText|title):)\s*'([A-Z][^']+)'",
    );
    expect([
      for (final file in _files)
        for (final match in literal.allMatches(_source(file)))
          if (!_untranslated.contains(match[1])) '$file: ${match[1]}',
    ], isEmpty);
  });

  test('a number or name has a place in each language', () {
    for (final MapEntry(key: english, value: (german, arabic))
        in studioProductivityTexts.entries) {
      final places = '{}'.allMatches(english).length;
      expect('{}'.allMatches(german), hasLength(places), reason: english);
      expect('{}'.allMatches(arabic), hasLength(places), reason: english);
    }
  });
}
