import 'dart:convert';
import 'dart:io';

import 'package:crispoffice_cli/crispoffice_cli.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late StringBuffer output;
  late StringBuffer errors;
  setUp(() {
    root = Directory.systemTemp.createTempSync('proof-');
    output = StringBuffer();
    errors = StringBuffer();
  });
  tearDown(() => root.deleteSync(recursive: true));
  Future<int> run(List<String> args) => runCrispOffice(
    ['--json', 'proof', ...args],
    output: output,
    errors: errors,
    readStdin: () async => 'This is an test.',
  );
  Map<String, Object?> result() =>
      jsonDecode(output.toString()) as Map<String, Object?>;
  test('catalog and check never download dictionaries', () async {
    expect(await run(['dictionaries', '--data-root', root.path]), 0);
    final items = (result()['dictionaries'] as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(
      items.singleWhere((d) => d['id'] == 'ayaspell-ar')['installed'],
      false,
    );
    expect(
      await run([
        'check',
        '--engine',
        'hunspell',
        '--id',
        'ayaspell-ar',
        '--data-root',
        root.path,
        '-l',
        'ar',
        '-',
      ]),
      1,
    );
    expect(errors.toString(), contains('proof install'));
    expect(root.listSync(), isEmpty);
  });
  test('invalid id and document stdin are usage errors', () async {
    expect(await run(['install', '--id', '../', '--data-root', root.path]), 64);
    expect(
      await run(['check', '--engine', 'harper', '-l', 'en', '--document', '-']),
      64,
    );
    expect(root.listSync(), isEmpty);
  });
  test('missing Harper library does not mean clean text', () async {
    expect(
      await run([
        'check',
        '--engine',
        'harper',
        '--library',
        '${root.path}/missing',
        '-l',
        'en-US',
        '-',
      ]),
      1,
    );
    expect(output.toString(), isEmpty);
    expect(errors.toString(), isNotEmpty);
  });
  test('missing thesaurus pack is an error', () async {
    expect(
      await run(['thesaurus', '--assets', root.path, '-l', 'en', 'fast']),
      1,
    );
    expect(output.toString(), isEmpty);
  });
  for (final entry in {'en': 'fast', 'de': 'Haus'}.entries) {
    test('verified ${entry.key} editor thesaurus returns senses', () async {
      expect(
        await run([
          'thesaurus',
          '--assets',
          '../quds_office_editor/assets/thesaurus',
          '-l',
          entry.key,
          entry.value,
        ]),
        0,
        reason: errors.toString(),
      );
      expect(result()['status'], 'ready');
      expect(result()['senses'], isNotEmpty);
      expect(result()['license'], isNotEmpty);
    });
  }
}
