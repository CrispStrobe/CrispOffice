import 'dart:convert';

import 'package:quds_mail_core/quds_mail_core.dart';

import '../ews/configuration.dart';
import 'client.dart';
import 'wbxml.dart';

final class ActiveSyncMailProvider implements MailEwsProvider {
  ActiveSyncMailProvider(this.transport, this.codec);

  final EasTransport transport;
  final MailCodec codec;

  @override
  MailAccountId get account => transport.configuration.account;

  @override
  Future<MailResult<MailCapabilities>> capabilities(MailOperationLease lease) =>
      easMailResult(() async {
        lease.checkCurrent();
        if (lease.account != account) {
          throw const EasException(MailProblemCode.invalidInput);
        }
        return MailCapabilities([
          MailCapability.mail,
          MailCapability.folders,
          MailCapability.calendar,
          MailCapability.contacts,
        ]);
      });

  @override
  Future<MailResult<List<MailMailbox>>> listMailboxes(
    MailOperationLease lease,
  ) => easMailResult(
    () => transport.run(
      lease,
      (session) async => [
        for (final folder in await session.folders())
          if (const {1, 2, 3, 4, 5, 6, 12}.contains(folder.type))
            MailMailbox(
              id: MailMailboxId(folder.id, account: account),
              displayName: folder.name,
              isInbox: folder.type == 2,
            ),
      ],
    ),
  );

  @override
  Future<MailResult<MailHeaderPage>> fetchHeaders(
    MailMailboxId mailbox, {
    MailCursor? cursor,
    required int limit,
    required MailOperationLease lease,
  }) => easMailResult(() async {
    if (mailbox.account != account ||
        (cursor != null && cursor.mailbox != mailbox) ||
        limit < 1 ||
        limit > transport.limits.maxPageSize) {
      throw const EasException(MailProblemCode.invalidInput);
    }
    return transport.run(lease, (session) async {
      final page = await session.sync(
        mailbox.value,
        cursor?.value,
        limit.clamp(1, 100),
        headersOnly: true,
      );
      final messages = <MailHeaderRecord>[];
      for (final item in page.changes) {
        if (item.data case final node?) {
          final remote = MailOpaqueIdentity(
            account: account,
            provider: MailProviderKind.ews,
            value: jsonEncode([mailbox.value, item.id]),
          );
          messages.add(
            MailHeaderRecord(
              id: MailMessageId(remote.value),
              remote: remote,
              envelope: MailEnvelope(
                subject: node.text(0x214) ?? '',
                from: _addresses(node.text(0x218)),
                to: _addresses(node.text(0x216)),
                cc: _addresses(node.text(0x217)),
                sentAt: DateTime.tryParse(node.text(0x20f) ?? ''),
              ),
              flags: node.text(0x215) == null
                  ? null
                  : MailMessageFlags(
                      isRead: node.text(0x215) == '1',
                      isFlagged: node.child(0x23a)?.text(0x23b) == '2',
                    ),
            ),
          );
        }
      }
      return MailHeaderPage(
        messages: messages,
        next: page.more ? MailCursor(mailbox: mailbox, value: page.key) : null,
      );
    });
  });

  @override
  Future<MailResult<MailMessage>> fetchMessage(
    MailRemoteIdentity identity, {
    required MailReadBudget budget,
    required MailOperationLease lease,
  }) => easMailResult(() async {
    if (identity is! MailOpaqueIdentity ||
        identity.account != account ||
        identity.provider != MailProviderKind.ews) {
      throw const EasException(MailProblemCode.invalidInput);
    }
    final decoded = jsonDecode(identity.value);
    if (decoded is! List ||
        decoded.length != 2 ||
        decoded[0] is! String ||
        decoded[1] is! String) {
      throw const EasException(MailProblemCode.invalidInput);
    }
    final folder = requiredValue(decoded[0] as String);
    final serverId = requiredValue(decoded[1] as String);
    budget.validate();
    return transport.run(lease, (session) async {
      final root = await session.command(
        'ItemOperations',
        EasElement(0x1405, [
          EasElement(0x1406, [
            EasElement.value(0x1407, 'Mailbox'),
            EasElement.value(0x12, folder),
            EasElement.value(0x0d, serverId),
            EasElement(0x1408, [
              EasElement.value(0x22, '2'),
              EasElement(0x1105, [
                EasElement.value(0x1106, '4'),
                EasElement.value(0x1107, budget.maxRawBytes.toString()),
                EasElement.value(0x1108, '1'),
              ]),
            ]),
          ]),
        ]),
      );
      EasSession.checkStatus(root?.text(0x140d));
      final result = root?.child(0x140e)?.child(0x1406);
      EasSession.checkStatus(result?.text(0x140d));
      if (result?.text(0x12) != folder || result?.text(0x0d) != serverId) {
        throw const EasException(MailProblemCode.providerFailure);
      }
      final content = result?.child(0x140b)?.child(0x110a);
      if (content?.text(0x110d) == '1') {
        throw const EasException(MailProblemCode.quotaExceeded);
      }
      final mime = content?.child(0x110b)?.content;
      if (content?.text(0x1106) != '4' || mime == null) {
        throw const EasException(MailProblemCode.unsupported);
      }
      final parsed = codec.parse(
        mime,
        budget: budget,
        cancellation: lease.cancellation,
      );
      lease.checkCurrent();
      final message = parsed.message;
      if (parsed.status != MailParseStatus.complete || message == null) {
        throw const EasException(MailProblemCode.providerFailure);
      }
      return MailMessage(
        raw: message.raw,
        envelope: message.envelope,
        body: message.body,
        attachments: message.attachments,
        localId: MailMessageId(identity.value),
        remoteIdentity: identity,
      );
    });
  });

  @override
  Future<MailResult<MailSyncPage>> pullChanges(
    MailMailboxId mailbox, {
    MailCursor? cursor,
    required int limit,
    required MailOperationLease lease,
  }) async => easUnsupported();

  @override
  Future<MailResult<MailUnit>> apply(
    MailOperation operation,
    MailOperationLease lease,
  ) async => easUnsupported();

  @override
  Future<MailSubmissionResult> submit(
    MailPreparedMessage message, {
    required String attemptId,
    required MailOperationLease lease,
  }) async => MailSubmissionResult(
    attemptId: attemptId,
    outcome: MailSubmissionOutcome.rejected,
    problem: const MailProblem(MailProblemCode.unsupported),
  );
}

List<MailAddress> _addresses(String? value) => [
  for (final match in RegExp(
    r'[^\s<>,;"]+@[^\s<>,;"]+',
  ).allMatches(value ?? ''))
    MailAddress(match[0]!),
];

MailResult<T> easUnsupported<T>() => const MailFailure(
  MailProblem(MailProblemCode.unsupported, mutationMayHaveOccurred: false),
);

Future<MailResult<T>> easMailResult<T>(Future<T> Function() action) async {
  try {
    return MailSuccess(await action());
  } on EasException catch (error) {
    return MailFailure(
      MailProblem(
        error.code,
        mutationMayHaveOccurred: false,
        requiredDeviceInactivityLock: error.requiredDeviceInactivityLock,
      ),
    );
  } on FormatException {
    return const MailFailure(MailProblem(MailProblemCode.providerFailure));
  } on ArgumentError {
    return const MailFailure(MailProblem(MailProblemCode.invalidInput));
  } on MailCancelled catch (error) {
    return MailFailure(
      MailProblem(
        error.reason == MailCancellationReason.user
            ? MailProblemCode.cancelled
            : MailProblemCode.staleOperation,
      ),
    );
  }
}
