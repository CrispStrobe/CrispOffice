import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_ui/quds_mail_ui.dart';

void main() {
  testWidgets(
    'Plain, HTML and safe RTF have separate views and a Copy action',
    (tester) async {
      final message = MailMessage(
        raw: MailBytes(Uint8List(0)),
        envelope: MailEnvelope(subject: 'Alternative formats'),
        body: const MailBody(
          plainText: 'Plain sample',
          html: '<p>HTML sample</p>',
          htmlPartPath: '2',
          rtfHtml:
              '<p>Rich sample</p><script>hidden</script>'
              '<img src="https://example.test/blocked.png">',
          rtfPartPath: '3',
        ),
      );
      final reader = MailReaderController(
        result: MailParseResult(
          status: MailParseStatus.complete,
          message: message,
        ),
        includeHeaders: false,
      );
      addTearDown(reader.dispose);
      final copied = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MailMessageView(
              controller: reader,
              richHtml: true,
              onCopy: (text) async => copied.add(text),
            ),
          ),
        ),
      );
      final copy = find.byKey(const ValueKey('mail-copy'));
      expect(copy, findsOneWidget);
      expect(reader.presentation.bodyText, contains('HTML sample'));

      Future<void> select(String name) async {
        await tester.tap(find.byKey(const ValueKey('mail-toggle-format')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('mail-view-format-$name')));
        await tester.pumpAndSettle();
      }

      await select('rtf');
      expect(reader.contentMode, MailReaderContentMode.rtf);
      expect(reader.presentation.bodyText, contains('Rich sample'));
      expect(reader.presentation.bodyText, isNot(contains('hidden')));
      expect(reader.presentation.safeHtml, isNot(contains('<script')));
      expect(reader.presentation.remoteImageUrls, isEmpty);
      expect(copy, findsOneWidget);

      await select('plain');
      expect(reader.contentMode, MailReaderContentMode.plain);
      expect(reader.presentation.bodyText, 'Plain sample');
      reader.selectAll();
      await tester.pump();
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(copied, ['Plain sample']);
    },
  );
}
