import 'dart:convert';
import 'dart:io';

import 'package:crisp_marker/crisp_marker.dart';
import 'package:crispoffice_cli/crispoffice_cli.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late StringBuffer output;
  late StringBuffer errors;
  setUp(() {
    root = Directory.systemTemp.createTempSync('mark-cli-');
    output = StringBuffer();
    errors = StringBuffer();
  });
  tearDown(() => root.deleteSync(recursive: true));
  Future<int> run(List<String> args) => runCrispOffice(
    ['--json', 'linguistics', 'mark', ...args, '-'],
    output: output,
    errors: errors,
    readStdin: () async => 'كَتب الكتاب 123',
  );
  test(
    'Ichkil is preferred, the Arabic pilot has a separate id and file',
    () async {
      expect(
        markerModels.firstWhere((m) => m.language == 'ar'),
        arabicMarkerModel,
      );
      expect(arabicMarkerModel.experimental, isFalse);
      expect(tashkeelMarkerModel.experimental, isTrue);
      expect(tashkeelMarkerModel.id, 'marks-tashkeel');
      expect(
        markerModels.map((m) => m.id).toSet(),
        hasLength(markerModels.length),
      );
      expect(await run(['--model', '${root.path}/missing']), 1);
      expect(errors.toString(), contains('marks-ichkil'));
      expect(output.toString(), isEmpty);
      expect(root.listSync(), isEmpty);
    },
  );
  test(
    'an unverified pilot file cannot trigger inference or a fallback',
    () async {
      final path = '${root.path}/wrong.gguf';
      File(
        path,
      ).writeAsBytesSync(List<int>.filled(tashkeelMarkerModel.bytes, 0));
      expect(await run(['--marker', 'marks-tashkeel', '--model', path]), 1);
      expect(
        errors.toString(),
        contains('SHA-256 verification failed for marks-tashkeel'),
      );
      expect(output.toString(), isEmpty);
    },
  );
  final pilot = Platform.environment['CRISP_TASHKEEL_TEST_MODEL'];
  if (pilot != null) {
    test(
      'real pilot adds marks while keeping existing marks and digits',
      () async {
        expect(
          await run(['--marker', 'marks-tashkeel', '--model', pilot]),
          0,
          reason: errors.toString(),
        );
        final data = jsonDecode(output.toString()) as Map<String, Object?>;
        expect(data['marker'], 'marks-tashkeel');
        expect(data['experimental'], true);
        expect(data['warning'], contains('uncalibrated'));
        final marked = data['text'] as String;
        expect(marked, startsWith('كَ'));
        expect(marked, endsWith(' 123'));
        expect(marked.length, greaterThan('كَتب الكتاب 123'.length));
      },
    );
  }
}
