import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_engine/pdf_file.dart';
import 'package:quds_office_studio/studio_pdf_properties.dart';

void main() {
  for (final (fixture, nativeStatus) in [
    ('signed-current', 'verifiedUntrusted'),
    ('signed-incremental', 'verifiedUntrusted'),
    ('certified-incremental', 'verifiedUntrusted'),
    ('certified-incremental', 'invalid'),
  ]) {
    final historical = fixture.endsWith('incremental');
    final certified = fixture.startsWith('certified');
    final verified = nativeStatus != 'invalid';
    final status = !verified
        ? 'Signature verification failed.'
        : historical
        ? 'Earlier revision signature verified. Certificate trust could not be established.'
        : 'Signature verified. Certificate trust could not be established.';
    testWidgets('properties pass only covered bytes for $fixture $nativeStatus', (
      tester,
    ) async {
      final bytes = File(
        '../../quds_office_engine/test/fixtures/pdf_security/$fixture.pdf',
      ).readAsBytesSync();
      final file = PdfFile.open(bytes);
      final input = file.signatureInputs().single;
      final messenger = tester.binding.defaultBinaryMessenger;
      const channel = MethodChannel('com.crispoffice/pdf_signatures');
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls++;
        expect(call.method, 'verifyDetached');
        final args = call.arguments as Map;
        expect(args['cms'], input.cms);
        expect(args['signed'], [
          ...bytes.take(input.gapStart),
          ...bytes.getRange(input.gapEnd, input.signedEnd),
        ]);
        return nativeStatus;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showStudioPdfProperties(
                  context,
                  file: file,
                  canEdit: false,
                  t: (en, _, _) => en,
                ),
                child: const Text('Open properties'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open properties'));
      await tester.pumpAndSettle();
      expect(calls, 0);
      await tester.ensureVisible(find.text('Signatures'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Signatures'));
        final end = DateTime.now().add(const Duration(seconds: 15));
        do {
          await Future<void>.delayed(const Duration(milliseconds: 12));
          await tester.pump(const Duration(milliseconds: 24));
          if (find.text(status).evaluate().isNotEmpty) {
            return;
          }
        } while (DateTime.now().isBefore(end));
        fail('Signature status did not appear');
      });
      expect(calls, 1);
      expect(
        find.text(
          'Earlier revision only. Later revisions are outside this signature check.',
        ),
        historical ? findsOneWidget : findsNothing,
      );
      expect(
        find.text(
          certified ? 'Synthetic PDF certification' : 'Synthetic PDF signer',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Signature verified. Certificate trusted on this Mac.'),
        findsNothing,
      );
      final policyVisible = certified && verified
          ? findsOneWidget
          : findsNothing;
      expect(
        find.text('Fields locked by this signature: account'),
        policyVisible,
      );
      expect(
        find.text('Restricted fields changed or removed: account'),
        policyVisible,
      );
      expect(
        find.text('Content streams differ on certified pages: 1'),
        policyVisible,
      );
      expect(
        find.text('Review of modification permissions is partial.'),
        policyVisible,
      );
    }, variant: const TargetPlatformVariant({TargetPlatform.macOS}));
  }
}
