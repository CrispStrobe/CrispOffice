import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_ui/quds_mail_ui.dart';
import 'package:quds_office_studio/studio_link_safety.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'the Studio reader opens the checked destination only after approval',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      const href = 'https://checkout.example/invoice?reference=123';
      final controller = MailReaderController(
        result: MailParseResult(
          status: MailParseStatus.complete,
          message: MailMessage(
            raw: MailBytes(Uint8List(0)),
            envelope: MailEnvelope(subject: 'Invoice'),
            body: const MailBody(
              html: '<p><a href="$href">https://billing.example</a></p>',
            ),
          ),
        ),
      );
      final opened = <Uri>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StudioGuardedMailView(
              controller: controller,
              openLink: (uri) async => opened.add(uri),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final link = find.text('https://billing.example', findRichText: true);
      await tester.tapAt(tester.getRect(link).centerLeft + const Offset(3, 0));
      await tester.pumpAndSettle();
      expect(find.text('Check this link'), findsOneWidget);
      expect(find.text('checkout.example'), findsOneWidget);
      expect(opened, isEmpty);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      await tester.tapAt(tester.getRect(link).centerLeft + const Offset(3, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open anyway'));
      await tester.pumpAndSettle();
      expect(opened, [Uri.parse(href)]);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
}
