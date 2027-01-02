import 'dart:convert';
import 'dart:io';

import 'package:crispoffice_cli/crispnlp.dart';
import 'package:crispoffice_cli/crispoffice_cli.dart';
import 'package:path/path.dart' as p;
import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late StringBuffer output;
  late StringBuffer errors;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('nlp-test-');
    output = StringBuffer();
    errors = StringBuffer();
  });
  tearDown(() => dir.deleteSync(recursive: true));
  Future<int> run(List<String> args) => runCrispOffice(
    ['--json', 'nlp', ...args, '--model-dir', dir.path],
    output: output,
    errors: errors,
    readStdin: () async => 'Mārcus legit.',
  );
  test('the CLI and desktop use the same compact models', () async {
    expect(await run(['models']), 0);
    final list = jsonDecode(output.toString()) as Map<String, Object?>;
    final models = (list['models'] as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(
      models.map((m) => m['language']),
      unorderedEquals([
        'ar',
        'he',
        'fa',
        'grc',
        'la',
        'he-biblical',
        'he-biblical-broader',
        'he-biblical-library',
        'he-biblical-library-names',
        'he-biblical-expanded',
        'he-biblical-clitics',
        'ar-tafsir',
        'ar-tafsir-encoder',
      ]),
    );
    for (final model in CrispNlpModel.values) {
      final entry = models.singleWhere((m) => m['language'] == model.code);
      expect(entry['present'], isFalse);
      expect(entry['sha256'], model.sha256);
    }
    expect(dir.listSync(), isEmpty);
  });
  test('broader Biblical Hebrew resolves a separate pinned GGUF', () {
    const model = CrispNlpModel.broaderBiblicalHebrew;
    expect(model.code, 'he-biblical-broader');
    expect(model.language, 'he');
    expect(model.bytes, 9336480);
    expect(model.filename, 'he_v3_biblical-broader-q8_0.gguf');
    expect(
      model.sha256,
      '00d958169c004096387721fc891222f0fb75de8507d8d6c2d05d5b2eba6d6257',
    );
    expect(
      model.uri.toString(),
      'https://huggingface.co/cstr/CrispNLP-GGUF/resolve/'
      'a650cade6273683fc816c88e1c17a358e48e4afc/hebrew-biblical-broader/'
      'he_v3_biblical-broader-q8_0.gguf',
    );
    expect(model.filename, isNot(CrispNlpModel.hebrew.filename));
    expect(model.filename, isNot(CrispNlpModel.biblicalHebrew.filename));
  });
  test('31-book Biblical Hebrew resolves a separate pinned GGUF', () {
    const model = CrispNlpModel.libraryBiblicalHebrew;
    expect(model.code, 'he-biblical-library');
    expect(model.language, 'he');
    expect(model.bytes, 10949408);
    expect(model.filename, 'he_v3_biblical-library-q8_0.gguf');
    expect(
      model.sha256,
      '6f9487fd1016bd6200d93e7e9914bcbf1180fa481c4cc3f532155cd34e3ac261',
    );
    expect(
      model.uri.toString(),
      'https://huggingface.co/cstr/CrispNLP-GGUF/resolve/'
      'e5bacdab0d2fed429e0c82daaf8306572384284b/hebrew-biblical-library/'
      'he_v3_biblical-library-q8_0.gguf',
    );
    expect(model.filename, isNot(CrispNlpModel.hebrew.filename));
    expect(model.filename, isNot(CrispNlpModel.biblicalHebrew.filename));
  });
  test(
    'dictionary-assisted Biblical Hebrew resolves a separate pinned GGUF',
    () {
      const model = CrispNlpModel.namesBiblicalHebrew;
      expect(model.code, 'he-biblical-library-names');
      expect(model.language, 'he');
      expect(model.bytes, 11009664);
      expect(model.filename, 'he_v3_biblical-library-names-q8_0.gguf');
      expect(
        model.sha256,
        '234ccea5b9310ad0e1586ceaf9eb9a051f216ef88385178b80c37ffab8e56baa',
      );
      expect(
        model.uri.toString(),
        'https://huggingface.co/cstr/CrispNLP-GGUF/resolve/'
        '411f3f9bb15480503872024e84037224106a1ba0/hebrew-biblical-library-names/'
        'he_v3_biblical-library-names-q8_0.gguf',
      );
      expect(model.filename, isNot(CrispNlpModel.hebrew.filename));
      expect(model.filename, isNot(CrispNlpModel.biblicalHebrew.filename));
    },
  );
  test('expanded Biblical Hebrew resolves a separate pinned GGUF', () {
    const model = CrispNlpModel.expandedBiblicalHebrew;
    expect(model.code, 'he-biblical-expanded');
    expect(model.language, 'he');
    expect(model.bytes, 11009984);
    expect(model.filename, 'he_v3_biblical-expanded-q8_0.gguf');
    expect(
      model.sha256,
      'cb07da2893a377c8cb7c91dc1f3b4995e2bd1d71c5b706ced9eebc32e2ef4b67',
    );
    expect(
      model.uri.toString(),
      'https://huggingface.co/cstr/CrispNLP-GGUF/resolve/'
      '81ff1d3c7c0d7964764e12e9c94fc7b253d7240e/hebrew-biblical-expanded/'
      'he_v3_biblical-expanded-q8_0.gguf',
    );
    expect(model.filename, isNot(CrispNlpModel.hebrew.filename));
    expect(model.filename, isNot(CrispNlpModel.biblicalHebrew.filename));
  });
  test('Biblical Hebrew clitics resolves a separate pinned GGUF', () {
    const model = CrispNlpModel.cliticBiblicalHebrew;
    expect(model.code, 'he-biblical-clitics');
    expect(model.language, 'he');
    expect(model.bytes, 11636608);
    expect(model.filename, 'he_v3_biblical-clitics-q8_0.gguf');
    expect(
      model.sha256,
      '8b07df28a77f446125eacdaa0c1b7a650b8ed8331c5a956e0365e2066e9ea30b',
    );
    expect(
      model.uri.toString(),
      'https://huggingface.co/cstr/CrispNLP-GGUF/resolve/'
      '8e6f759c7c38dbd937db371765fded995a007165/hebrew-biblical-clitics/'
      'he_v3_biblical-clitics-q8_0.gguf',
    );
    expect(model.filename, isNot(CrispNlpModel.hebrew.filename));
    expect(model.filename, isNot(CrispNlpModel.biblicalHebrew.filename));
  });
  test('Biblical Hebrew uses its own file and the Hebrew runtime language', () {
    const biblical = CrispNlpModel.biblicalHebrew;
    expect(biblical.code, 'he-biblical');
    expect(biblical.language, 'he');
    expect(biblical.filename, 'he_v3_biblical-q8_0.gguf');
    expect(
      biblical.sha256,
      '5d4a479118fd9a5abfb781f27f88d4767a14e97d498eb6fa57e8778563c2f6f7',
    );
    expect(biblical.uri.path, contains('/hebrew-biblical/'));
    expect(CrispNlpModel.hebrew.filename, isNot(biblical.filename));
  });
  test(
    'Qurʾanic Arabic uses the pinned mixed file and Arabic runtime input',
    () {
      const tafsir = CrispNlpModel.tafsirArabic;
      expect(tafsir.code, 'ar-tafsir');
      expect(tafsir.language, 'ar');
      expect(tafsir.filename, 'ar_v3_tafsir-mixed.gguf');
      expect(
        tafsir.sha256,
        '99cf2d341f73c90a65ce2ce866e5effa9bd747185c6ea8a0b1cab64e241edd05',
      );
      expect(tafsir.uri.path, contains('/arabic-tafsir/'));
      expect(CrispNlpModel.arabic.filename, isNot(tafsir.filename));
    },
  );
  test('contextual Qurʾanic Arabic resolves its own pinned model', () async {
    const encoder = CrispNlpModel.tafsirArabicEncoder;
    expect(encoder.language, 'ar');
    expect(encoder.bytes, 13985472);
    expect(encoder.filename, 'ar_v3_tafsir-encoder-mixed.gguf');
    expect(
      encoder.sha256,
      'bff618aa977b1143dfcd96ae8aca63ac77de66601c3671ed43193ba1febc7cb9',
    );
    expect(
      encoder.uri.toString(),
      'https://huggingface.co/cstr/CrispNLP-GGUF/resolve/'
      '37aa8c6bb3e5b745f17bc8a626c0e55a4aced3a6/arabic-tafsir-encoder/'
      'ar_v3_tafsir-encoder-mixed.gguf',
    );
    final earlier = File(p.join(dir.path, CrispNlpModel.tafsirArabic.filename))
      ..writeAsStringSync('earlier checkpoint');
    expect(await run(['analyze', '-l', 'ar-tafsir-encoder', '-']), 1);
    expect(errors.toString(), contains('Missing ${encoder.filename}'));
    expect(earlier.readAsStringSync(), 'earlier checkpoint');
    expect(dir.listSync().map((entry) => entry.path), [earlier.path]);
  });
  test('usage failures leave files untouched', () async {
    expect(await run(['install']), 64);
    expect(await run(['install', '-l', 'fr']), 64);
    expect(await run(['analyze', '-l', 'la', '--document', '-']), 64);
    expect(dir.listSync(), isEmpty);
  });
  test('analysis never initiates a download', () async {
    expect(await run(['analyze', '-l', 'la', '-']), 1);
    expect(output.toString(), isEmpty);
    expect(errors.toString(), contains('nlp install'));
    expect(dir.listSync(), isEmpty);
  });
  test('install verifies existing files and refuses bad GGUF data', () async {
    final path = File('${dir.path}/${CrispNlpModel.latin.filename}')
      ..writeAsStringSync('bad');
    expect(await run(['install', '-l', 'la']), 1);
    expect(errors.toString(), contains('verification failed'));
    expect(path.readAsStringSync(), 'bad');
  });

  test('Latin syntax is opt-in and reports tentative roots', () async {
    expect(
      await runCrispOffice(
        ['--json', 'nlp', 'latin', '--syntax', '-'],
        output: output,
        errors: errors,
        readStdin: () async => 'creavit.',
      ),
      0,
    );
    final doc = jsonDecode(output.toString()) as Map<String, Object?>;
    final links = doc['syntaxHints'] as List<Object?>;
    expect((links.single as Map<String, Object?>)['relation'], 'root');
    expect(doc['text'], 'creavit.');
  });

  test('offline readings keep original offsets and flag agreement', () async {
    const input = '😀 amo legit. puella bonus.';
    expect(
      await runCrispOffice(
        ['--json', 'nlp', 'latin', '-'],
        output: output,
        errors: errors,
        readStdin: () async => input,
      ),
      0,
      reason: errors.toString(),
    );
    final doc = jsonDecode(output.toString()) as Map<String, Object?>;
    expect(doc['text'], input);
    expect(doc['preview'], '😀 amō legit. puella bonus.');
    expect(doc, isNot(contains('output')));
    final tokens = (doc['tokens'] as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(tokens.first['start'], 3);
    expect(tokens.first['byteStart'], 5);
    expect(tokens[1]['ambiguous'], true);
    expect(tokens.last['issue'], 'agreement');
    expect(tokens.last['suggestions'], contains('bona'));
    expect(tokens.last['agreesWith'], 2);
    expect(tokens.last['agreement'], 'Gender=Fem');
    expect(doc['changes'], [
      {'start': 5, 'end': 6, 'replacement': 'ō'},
    ]);
  });

  test(
    'explicit apply writes only marked text and leaves files intact',
    () async {
      const input = 'amo legit.\n';
      final file = File(p.join(dir.path, 'input.txt'))
        ..writeAsStringSync(input);
      for (final predict in [false, true]) {
        output.clear();
        expect(
          await runCrispOffice(
            ['nlp', 'latin', '--apply', if (predict) '--predict', file.path],
            output: output,
            errors: errors,
          ),
          0,
          reason: errors.toString(),
        );
        expect(output.toString(), predict ? 'amō lēgit.\n' : 'amō legit.\n');
        expect(file.readAsStringSync(), input);
      }
    },
  );

  test('offline inflection includes the case and headword', () async {
    expect(
      await runCrispOffice(
        ['--json', 'nlp', 'inflect', 'puella'],
        output: output,
        errors: errors,
      ),
      0,
      reason: errors.toString(),
    );
    final doc = jsonDecode(output.toString()) as Map<String, Object?>;
    final forms = (doc['forms'] as List<Object?>).cast<Map<String, Object?>>();
    expect(
      forms.any(
        (r) =>
            r['lemma'] == 'puella' &&
            r['form'] == 'puellam' &&
            (r['features'] as String).contains('Case=Acc'),
      ),
      isTrue,
    );
    expect(
      await runCrispOffice(['nlp', 'inflect', 'two words'], errors: errors),
      64,
    );
  });

  // Exercise the real document extractor, stdin, argument parser and I/O
  // whenever a hosted worker provides the helper and pinned compact models.
  final executable = Platform.environment['CRISPOFFICE_CRISP_AR'];
  final models = Platform.environment['CRISPOFFICE_CRISPNLP_MODELS'];
  if (executable != null && models != null) {
    test('live Latin analysis from stdin and DOCX', () async {
      final doc = File('${dir.path}/test.docx')
        ..writeAsBytesSync(
          (DocxDocumentBuilder()..paragraph('Mārcus legit.')).build(),
        );
      for (final args in [
        ['-'],
        ['--document', doc.path],
      ]) {
        final out = StringBuffer();
        expect(
          await runCrispOffice(
            ['--json', 'nlp', 'analyze', '-l', 'la', ...args],
            output: out,
            errors: errors,
            readStdin: () async => 'Mārcus legit.',
          ),
          0,
          reason: errors.toString(),
        );
        final result = jsonDecode(out.toString()) as Map<String, Object?>;
        final tokens = (result['tokens'] as List<Object?>)
            .cast<Map<String, Object?>>();
        expect(tokens.first['text'], 'Mārcus');
        expect(tokens.first['end'], 6);
        expect(result['offsetUnit'], 'utf16');
        final analysis = result['analysis'] as Map<String, Object?>;
        final words = (analysis['tokens'] as List<Object?>)
            .cast<Map<String, Object?>>();
        expect(words.first['text'], 'Mārcus');
        expect(words.first['byteEnd'], 7);
        expect(words.first['end'], 6);
        expect((words.first['prediction'] as Map)['pos'], tokens.first['pos']);
        expect(words[1]['readings'], isNotEmpty);
      }
    });
  }
}
