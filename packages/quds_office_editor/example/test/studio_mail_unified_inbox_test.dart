import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_ui/quds_mail_ui.dart';
import 'package:quds_office_studio/studio_mail_mailbox_store.dart';
import 'package:quds_office_studio/studio_mail_unified_inbox.dart';
import 'package:quds_office_studio/studio_strings.dart';

class _Cache extends Fake implements StudioMailMailboxStore {
  final reads = <MailHeaderRecord>[];
  final reply = Completer<MailMessage?>();

  @override
  Future<MailMessage?> loadMessage(MailHeaderRecord header) {
    reads.add(header);
    return reply.future;
  }
}

MailMailboxId _inbox(String name) => MailMailboxId(
  'INBOX',
  account: MailAccountId(
    name,
    profile: MailProfileId('local', hostId: 'unified-fixture'),
  ),
);

MailHeaderRecord _header(MailMailboxId mailbox, String subject, int day) =>
    MailHeaderRecord(
      id: MailMessageId('provider-reuses-id'),
      remote: MailImapIdentity(mailbox: mailbox, uidValidity: 2, uid: 3),
      envelope: MailEnvelope(
        subject: subject,
        sentAt: DateTime.utc(2026, 12, day),
      ),
    );

void main() {
  testWidgets('merges scoped Inbox rows and reads from their own caches', (
    tester,
  ) async {
    final workInbox = _inbox('work');
    final homeInbox = _inbox('home');
    final workCache = _Cache();
    final homeCache = _Cache();
    final work = StudioMailUnifiedInboxSource();
    final home = StudioMailUnifiedInboxSource();
    addTearDown(work.dispose);
    addTearDown(home.dispose);
    work.attach(
      workInbox,
      label: 'Work account',
      refresh: () async {},
      store: workCache,
    );
    home.attach(
      homeInbox,
      label: 'Home account',
      refresh: () async {},
      store: homeCache,
    );
    final homeHeader = _header(homeInbox, 'Newer home message', 3);
    final workHeader = _header(workInbox, 'Older work message', 2);
    work.update(workInbox, [
      homeHeader,
      _header(
        MailMailboxId('Archive', account: workInbox.account),
        'Archived message',
        4,
      ),
      workHeader,
    ], hasOlder: true);
    home.update(homeInbox, [homeHeader], hasOlder: false);
    final rows = StudioMailUnifiedInboxSource.merge([work, home]);
    expect(rows.map((row) => row.account), ['Home account', 'Work account']);
    expect(rows.first.header.id, rows.last.header.id);
    expect(rows.first.header.remote, isNot(rows.last.header.remote));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudioMailUnifiedInbox(
            strings: const StudioStrings(StudioLanguage.en),
            active: true,
            accounts: [
              (source: work, fallback: 'Work', openAccount: () {}),
              (source: home, fallback: 'Home', openAccount: () {}),
            ],
            accountMenu: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    final homeRow = find.text(homeHeader.envelope.subject);
    final workRow = find.text(workHeader.envelope.subject);
    expect(
      tester.getTopLeft(homeRow).dy,
      lessThan(tester.getTopLeft(workRow).dy),
    );
    expect(find.text('Archived message'), findsNothing);

    await tester.tap(homeRow);
    await tester.pump();
    expect(homeCache.reads.single.remote, homeHeader.remote);
    expect(workCache.reads, isEmpty);
    home.detach();
    homeCache.reply.complete(
      MailMessage(
        raw: MailBytes(Uint8List(0)),
        envelope: homeHeader.envelope,
        localId: rows.first.header.id,
        remoteIdentity: homeHeader.remote,
        body: const MailBody(plainText: 'Retired home body'),
      ),
    );
    await tester.pumpAndSettle();
    expect(homeRow, findsNothing);
    expect(find.byType(MailMessageView), findsNothing);

    await tester.tap(workRow);
    await tester.pump();
    expect(workCache.reads.single.remote, workHeader.remote);
    workCache.reply.complete(
      MailMessage(
        raw: MailBytes(Uint8List(0)),
        envelope: workHeader.envelope,
        localId: rows.last.header.id,
        remoteIdentity: workHeader.remote,
        body: const MailBody(plainText: 'Saved work body'),
      ),
    );
    await tester.pumpAndSettle();
    final view = tester.widget<MailMessageView>(find.byType(MailMessageView));
    expect(view.controller.decodedText, contains('Saved work body'));
    expect(view.controller.result.message?.remoteIdentity, workHeader.remote);
    expect(tester.takeException(), isNull);
  });
}
