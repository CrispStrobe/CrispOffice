import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_store/quds_mail_store.dart';
import 'package:quds_office_studio/studio_mail_recipient_field.dart';

void main() {
  test('recent contacts validate addresses and preserve recent ordering', () {
    final contacts = studioComposeRecentAddresses(const [
      MailRecentCorrespondent(MailAddress('Owner@site.test'), null),
      MailRecentCorrespondent(MailAddress('bad\n@site.test'), null),
      MailRecentCorrespondent(MailAddress('bea@Site.test'), null),
      MailRecentCorrespondent(
        MailAddress('bea@site.test', displayName: ' Bea\u202e '),
        null,
      ),
      MailRecentCorrespondent(MailAddress('BOB@site.test'), null),
    ], 'owner@site.test');
    expect(contacts.map((x) => x.address), ['bea@site.test', 'BOB@site.test']);
    expect(contacts.first.displayName, 'Bea');
  });

  test('recipient matching continues through a partial DNS domain', () {
    final token = StudioMailRecipientToken.fromValue(
      const TextEditingValue(
        text: 'bea@site',
        selection: TextSelection.collapsed(offset: 8),
      ),
    );
    expect(token?.matches(const MailAddress('bea@site.test')), isTrue);
    expect(token?.matches(const MailAddress('bea@site')), isFalse);
  });

  testWidgets('recent addresses follow the caret and preserve separators', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var loads = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 320,
              child: StudioMailRecipientField(
                controller: controller,
                decoration: const InputDecoration(labelText: 'To'),
                loadRecent: () async {
                  loads++;
                  return const [
                    MailAddress('bea@site.test', displayName: 'Bea Smith'),
                    MailAddress('becca@site.test'),
                    MailAddress('bob@site.test'),
                  ];
                },
              ),
            ),
          ),
        ),
      ),
    );

    const input = 'bob@site.test, be; later@site.test';
    await tester.tap(find.byType(TextField));
    controller.value = const TextEditingValue(
      text: input,
      selection: TextSelection.collapsed(offset: 17),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bea Smith · bea@site.test'), findsOneWidget);
    expect(find.text('bob@site.test'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(controller.text, 'bob@site.test, becca@site.test; later@site.test');
    expect(controller.selection.extentOffset, 30);
    expect(find.text('Bea Smith · bea@site.test'), findsNothing);

    controller.value = const TextEditingValue(
      text: input,
      selection: TextSelection.collapsed(offset: 17),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bea Smith · bea@site.test'));
    await tester.pumpAndSettle();
    expect(controller.text, 'bob@site.test, bea@site.test; later@site.test');
    expect(controller.selection.extentOffset, 28);
    expect(loads, 1);
  });
}
