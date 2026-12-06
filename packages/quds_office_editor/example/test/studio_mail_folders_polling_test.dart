import 'package:enough_mail/enough_mail.dart' as mail;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_studio/studio_mail_folders.dart';
import 'package:quds_office_studio/studio_mail_polling.dart';
import 'package:quds_office_studio/studio_strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

mail.Mailbox _folder(String path, [mail.MailboxFlag? role]) => mail.Mailbox(
  encodedName: path.split('.').last,
  encodedPath: path,
  pathSeparator: '.',
  flags: [?role],
);

void main() {
  testWidgets(
    'a failed check retains the last success and explains retry in German',
    (tester) async {
      final status = StudioMailInboxChecks();
      addTearDown(status.dispose);
      await status.succeeded();
      final last = status.value!.lastSuccess;
      final retry = DateTime.now().add(const Duration(minutes: 5));
      status.failed(retryAt: retry);
      expect(status.value, (lastSuccess: last, failed: true, retryAt: retry));
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Text(
              studioMailInboxCheckLabel(
                context,
                const StudioStrings(StudioLanguage.de),
                status.value!,
              ),
            ),
          ),
        ),
      );
      final label = tester
          .widget<Text>(find.textContaining('Abruf fehlgeschlagen'))
          .data;
      expect(label, contains('Zuletzt geprüft'));
      expect(label, contains('Erneuter Versuch ab'));

      await status.succeeded();
      expect(status.value!.failed, isFalse);
      expect(status.value!.retryAt, isNull);
    },
  );

  test(
    'a reconnect restores only that account’s last verified Inbox check',
    () async {
      SharedPreferences.setMockInitialValues({});
      final first = StudioMailInboxChecks();
      final reconnect = StudioMailInboxChecks();
      addTearDown(first.dispose);
      addTearDown(reconnect.dispose);
      final checked = DateTime.utc(2026, 12, 3, 10, 15);
      final other = DateTime.utc(2026, 12, 2, 17, 30);

      await first.attach('account-a');
      await first.succeeded(checkedAt: checked);
      first.failed();
      first.detach();
      await first.attach('account-b');
      await first.succeeded(checkedAt: other);

      final stale = reconnect.attach('account-b');
      final active = reconnect.attach('account-a');
      reconnect.failed();
      await stale;
      await active;
      expect(reconnect.value?.lastSuccess, checked);
      expect(reconnect.value?.failed, isTrue);
      expect(
        await StudioMailPollPreferences.loadLastInboxCheck('account-b'),
        other,
      );

      reconnect.detach();
      await reconnect.attach('never-checked');
      expect(reconnect.value, isNull);
    },
  );

  test('system folders lead the tree and IMAP descendants stay grouped', () {
    final folders = [
      _folder('inbox.Tech'),
      _folder('Archive.2024'),
      _folder('a normal folder'),
      _folder('Archive', mail.MailboxFlag.archive),
      _folder('Sent'),
      _folder('inbox'),
      _folder('inbox.Deals'),
      _folder('Provider.Sent items', mail.MailboxFlag.sent),
      _folder('Drafts', mail.MailboxFlag.drafts),
    ];
    expect(studioMailSentMailbox(folders)?.path, 'Provider.Sent items');
    final rows = studioMailFolderRows(folders, expandedPaths: {'inbox'});
    expect(rows.map((row) => (row.box.path, row.depth)), [
      ('inbox', 0),
      ('inbox.Deals', 1),
      ('inbox.Tech', 1),
      ('Provider.Sent items', 0),
      ('Drafts', 0),
      ('Archive', 0),
      ('a normal folder', 0),
      ('Sent', 0),
    ]);
    expect(
      studioMailFolderRows(
        folders,
      ).any((row) => row.box.path == 'Archive.2024' && row.depth == 1),
      isTrue,
    );
  });

  test('preferences are scoped to the connected account', () async {
    SharedPreferences.setMockInitialValues({});
    await StudioMailPollPreferences.save('account-a', 0);
    await StudioMailPollPreferences.save('account-b', 15);
    await StudioMailPollPreferences.saveSnapshotDays('account-a', 7);
    expect(await StudioMailPollPreferences.load('account-a'), 0);
    expect(await StudioMailPollPreferences.load('account-b'), 15);
    expect(await StudioMailPollPreferences.load('account-c'), 5);
    expect(await StudioMailPollPreferences.loadSnapshotDays('account-a'), 7);
    expect(await StudioMailPollPreferences.loadSnapshotDays('account-b'), 0);
  });
}
