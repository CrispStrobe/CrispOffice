import 'dart:convert';
import 'dart:io';

import 'package:crispoffice_cli/crispoffice_cli.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late StringBuffer out;
  late StringBuffer errors;
  setUp(() {
    root = Directory.systemTemp.createTempSync('linguistics-');
    out = StringBuffer();
    errors = StringBuffer();
  });
  tearDown(() => root.deleteSync(recursive: true));
  Future<int> run(List<String> args, [String text = 'test']) => runCrispOffice(
    ['--json', 'linguistics', ...args, '-'],
    output: out,
    errors: errors,
    readStdin: () async => text,
  );
  for (final (mode, original, expected) in [
    ('hebrew', 'בְּרֵאשִׁית', 'בראשית'),
    ('arabic', 'كَتَبَ', 'كتب'),
    ('greek', 'λόγος', 'λογος'),
  ]) {
    test('strip $mode from stdin', () async {
      expect(
        await run(['convert', '--mode', mode, '--strip'], original),
        0,
        reason: errors.toString(),
      );
      final result = jsonDecode(out.toString()) as Map<String, Object?>;
      expect(result['text'], expected);
    });
  }
  test('Beta Code uses the same converter as the editor', () async {
    expect(await run(['convert', '--mode', 'beta'], 'mh=nin'), 0);
    expect(
      (jsonDecode(out.toString()) as Map<String, Object?>)['text'],
      'μῆνιν',
    );
  });
  test('invalid options fail before attempting to open a model', () async {
    expect(await run(['analyze', '--language', 'fr', '--ner']), 64);
    expect(await run(['convert', '--mode', 'arabic', '--mishnah']), 64);
    expect(await run(['detect', '--document']), 64);
    expect(out.isEmpty, isTrue);
  });
  test('a missing Arabic setup causes no installation', () async {
    expect(await run(['morphology', '--root', root.path], 'كتب'), 1);
    expect(root.listSync(), isEmpty);
    expect(errors.toString(), contains('Camel Morph'));
  });
  test('reject an invalid CLD3 file without native code', () async {
    final path = File('${root.path}/model.gguf')..writeAsStringSync('invalid');
    expect(await run(['detect', '--model', path.path]), 1);
    expect(errors.toString(), contains('cld3-f16.gguf'));
  });
  test('empty and oversized input are rejected', () async {
    expect(await run(['convert', '--mode', 'beta'], '  '), 1);
    expect(await run(['convert', '--mode', 'beta'], 'α' * 32769), 1);
    expect(out.isEmpty, isTrue);
  });
}
