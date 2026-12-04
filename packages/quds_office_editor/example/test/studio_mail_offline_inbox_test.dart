import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_ui/quds_mail_ui.dart';
import 'package:quds_office_studio/studio_mail_draft_store.dart';
import 'package:quds_office_studio/studio_mail_draft_store_native.dart';
import 'package:quds_office_studio/studio_mail_mailbox_store.dart';
import 'package:quds_office_studio/studio_mail_native.dart';
import 'package:quds_office_studio/studio_mail_offline_inbox.dart';
import 'package:quds_office_studio/studio_strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/mail_credential_store.dart';
import 'support/mail_local_accounts.dart';

final class _OfflineMailbox extends Fake implements StudioMailMailboxStore {
  _OfflineMailbox(this.account);
  @override
  final MailAccountId account;
}

final class _OfflineOwner extends Fake
    implements StudioMailDraftStore, StudioMailMailboxStoreOwner {
  _OfflineOwner(this.mailboxStore);
  @override
  final StudioMailMailboxStore mailboxStore;
  int closes = 0;
  @override
  Future<void> close() async => closes++;
}

void main() {
  test(
    'an offline read is discarded if its local account was forgotten',
    () async {
      final account = StudioMailDraftAccount(
        provider: 'imap',
        endpoint: 'imaps://mail.example.test:993',
        login: 'offline@example.test',
        sender: 'offline@example.test',
      );
      final directory = MemoryMailLocalAccounts()..seed(account);
      final record = (await directory.load()).single;
      final cache = StudioMailOfflineInboxCache();
      final owner = _OfflineOwner(_OfflineMailbox(account.account));
      final reading = Completer<void>();
      final allowResult = Completer<void>();
      final result = cache.read(
        record,
        directory: directory,
        openStore: (_) async => owner,
        action: (_) async {
          reading.complete();
          await allowResult.future;
          return 'stale result';
        },
      );
      final rejected = expectLater(
        result,
        throwsA(
          isA<StudioMailDraftStoreException>().having(
            (error) => error.code,
            'code',
            MailProblemCode.conflict,
          ),
        ),
      );
      await reading.future;
      await directory.forget(record);
      allowResult.complete();
      await rejected;
      expect(owner.closes, 1);
    },
  );

  testWidgets('reads a disconnected Exchange Inbox and releases its cache', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final account = StudioMailDraftAccount(
      provider: 'ews',
      endpoint: 'https://exchange.example.test/EWS/Exchange.asmx',
      login: jsonEncode(['DOMAIN', 'offline']),
      sender: 'offline@example.test',
    );
    final directory = MemoryMailLocalAccounts()..seed(account);
    final inbox = MailMailboxId('opaque-inbox', account: account.account);
    final archive = MailMailboxId('opaque-archive', account: account.account);
    MailHeaderRecord header(String id, String subject) =>
        studioMailCachedHeader(
          MailHeaderRecord(
            id: MailMessageId(id),
            remote: MailOpaqueIdentity(
              account: account.account,
              provider: MailProviderKind.ews,
              value: id,
            ),
            envelope: MailEnvelope(subject: subject),
          ),
        );
    final saved = header('saved', 'A saved Inbox message');
    final archived = header('archive', 'An archived message');
    final temporary = await tester.runAsync(() async {
      final path = await Directory.systemTemp.createTemp(
        'crisp-offline-inbox-',
      );
      addTearDown(() => path.delete(recursive: true));
      final owner = await openStudioMailDraftStore(account, appDirectory: path);
      try {
        final store = (owner as StudioMailMailboxStoreOwner).mailboxStore;
        final session = MailAccountSession(account.account);
        try {
          await store.saveView(
            MailMailbox(id: inbox, displayName: 'Localized', isInbox: true),
            [saved],
            hasMore: false,
            lease: session.begin(),
          );
          await store.saveView(
            MailMailbox(id: archive, displayName: 'Inbox'),
            [archived],
            hasMore: false,
            lease: session.begin(),
          );
          await store.cacheMessage(
            saved,
            MailMessage(
              raw: MailBytes(
                Uint8List.fromList(
                  utf8.encode('Subject: saved\r\n\r\nSaved mail body'),
                ),
              ),
              envelope: saved.envelope,
              body: const MailBody(plainText: 'Saved mail body'),
              localId: saved.id,
              remoteIdentity: saved.remote,
            ),
            lease: session.begin(),
          );
        } finally {
          session.dispose();
        }
      } finally {
        await owner.close();
      }
      return path;
    });
    final credentialStore = memoryStudioMailCredentialStore();
    var providerAttempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: StudioMailDialog(
          strings: const StudioStrings(StudioLanguage.en),
          enableInboxTabs: true,
          autoConnectSavedAccount: false,
          localAccountStore: directory,
          credentialStore: credentialStore,
          draftStoreFactory: (identity) => openStudioMailDraftStore(
            identity,
            appDirectory: temporary!,
            existingOnly: true,
          ),
          clientFactory: (_) {
            providerAttempts++;
            throw StateError('Unexpected provider construction');
          },
          ewsProviderFactory: (_, _) {
            providerAttempts++;
            throw StateError('Unexpected provider construction');
          },
        ),
      ),
    );
    Future<void> waitFor(Finder target) async {
      final wait = Stopwatch()..start();
      while (target.evaluate().isEmpty &&
          wait.elapsed < const Duration(seconds: 45)) {
        await tester.pump(const Duration(milliseconds: 25));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      expect(target, findsOneWidget);
    }

    final accountMenu = find.byKey(const ValueKey('studio-mail-account-menu'));
    await waitFor(accountMenu);
    await tester.tap(accountMenu);
    final unified = find.byKey(
      const ValueKey('studio-mail-unified-inbox-menu'),
    );
    await waitFor(unified);
    await tester.tap(unified);
    final include = find.byTooltip('Include offline accounts');
    await waitFor(include);
    final message = find.text('A saved Inbox message');
    expect(message, findsNothing);
    await tester.tap(include);
    final load = find.widgetWithIcon(IconButton, Icons.history);
    final wait = Stopwatch()..start();
    await tester.pump();
    while ((load.evaluate().isEmpty ||
            tester.widget<IconButton>(load).onPressed == null) &&
        wait.elapsed < const Duration(seconds: 45)) {
      await tester.pump(const Duration(milliseconds: 25));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    await tester.tap(load);
    await waitFor(message);
    expect(find.text('An archived message'), findsNothing);
    await tester.tap(message);
    await waitFor(find.byType(MailMessageView));
    final reader = tester.widget<MailMessageView>(find.byType(MailMessageView));
    expect(reader.controller.decodedText, contains('Saved mail body'));
    expect(providerAttempts, 0);
    await tester.runAsync(() async {
      final reopened = await openStudioMailDraftStore(
        account,
        appDirectory: temporary!,
        existingOnly: true,
      );
      await reopened.close();
    });
    await tester.tap(include);
    await tester.pump();
    expect(find.byType(MailMessageView), findsNothing);
    expect(message, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
