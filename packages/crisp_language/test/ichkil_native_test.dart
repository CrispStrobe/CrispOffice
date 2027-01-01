@TestOn('vm')
library;

import 'dart:io';

import 'package:crisp_language/crispnlp.dart';
import 'package:test/test.dart';

void main() {
  test('Ichkil rejects relative paths and mismatched local weights', () async {
    final env = {
      'CRISPNLP_CLASSICAL': '1',
      'CRISPNLP_AR_MANIFEST': 'manifest.json',
      'CRISPNLP_AR_SHA256': 'a' * 64,
      'CRISPNLP_AR_ICHKIL': 'model.gguf',
    };
    await expectLater(
      verifiedClassicalArabicArguments('ar', env),
      throwsFormatException,
    );
    final dir = await Directory.systemTemp.createTemp('ichkil-pin-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File.fromUri(dir.uri.resolve('invalid.gguf'));
    await file.writeAsString('not a model');
    env['CRISPNLP_AR_ICHKIL'] = file.absolute.path;
    await expectLater(
      verifiedClassicalArabicArguments('ar', env),
      throwsFormatException,
    );
  });
}
