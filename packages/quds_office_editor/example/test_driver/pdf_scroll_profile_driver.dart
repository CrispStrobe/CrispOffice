import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  responseDataCallback: (data) async {
    if (data == null) throw StateError('PDF profile results were missing.');
    final output = File(
      Platform.environment['CRISPOFFICE_PDF_PROFILE_REPORT'] ??
          'build/pdf_scroll_profile.json',
    );
    await output.parent.create(recursive: true);
    await output.writeAsString(
      const JsonEncoder.withIndent('  ').convert(data),
    );
    stdout.writeln(output.absolute.path);
  },
);
