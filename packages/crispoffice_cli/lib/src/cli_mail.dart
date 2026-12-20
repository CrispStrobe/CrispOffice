part of 'cli.dart';

T _mailValue<T>(MailResult<T> result, {bool write = false}) {
  switch (result) {
    case MailSuccess(:final value):
      return value;
    case MailFailure(:final problem):
      final message = switch (problem.code) {
        MailProblemCode.authenticationRequired =>
          'The server rejected the sign-in.',
        MailProblemCode.permissionDenied => 'The server denied access.',
        MailProblemCode.unavailable => 'The server could not be reached.',
        MailProblemCode.conflict => 'The item changed or conflicted.',
        MailProblemCode.invalidInput => 'The request is invalid.',
        MailProblemCode.unsupported =>
          'This account does not support that operation.',
        MailProblemCode.cancelled => 'The operation was cancelled.',
        MailProblemCode.quotaExceeded => 'The request exceeded a server limit.',
        final code => 'The mail operation failed (${code.name}).',
      };
      throw CliException(
        write && problem.mutationMayHaveOccurred != false
            ? '$message The change may still have been applied.'
            : message,
      );
  }
}

Future<T> _withMail<T>(
  _Context context,
  String? accountQuery,
  Future<T> Function(MailProvider provider, MailAccountSession session) action,
) async {
  final catalog = await context.catalog;
  final account = await catalog.findForService(accountQuery, 'mail');
  final refresh = await catalog.refreshToken(account);
  final conn = context.connectMail(
    account,
    refreshToken: refresh,
    saveRefreshToken: (tok) => catalog.setRefreshToken(account, tok),
  );
  try {
    return await action(conn.provider, conn.session);
  } finally {
    conn.close();
  }
}

Future<MailMailbox> _resolveMailFolder(
  MailProvider provider,
  MailAccountSession session,
  String query,
) async {
  final boxes = _mailValue(await provider.listMailboxes(session.begin()));
  final wanted = query.trim().toLowerCase();
  if (wanted == 'inbox') {
    final inbox = boxes
        .where((b) => b.isInbox || b.displayName.toLowerCase() == 'inbox')
        .firstOrNull;
    if (inbox != null) return inbox;
  }
  final exact = boxes
      .where(
        (b) =>
            b.id.value == query ||
            b.id.value.toLowerCase() == wanted ||
            b.displayName.toLowerCase() == wanted,
      )
      .firstOrNull;
  if (exact != null) return exact;
  throw CliException('No mail folder matches "$query".');
}

Map<String, Object?> _headerJson(MailHeaderRecord record) => {
  'id': record.id.value,
  'remoteId': switch (record.remote) {
    MailOpaqueIdentity(:final value) => value,
    MailImapIdentity(:final uid, :final uidValidity) => '$uidValidity:$uid',
  },
  'subject': record.envelope.subject,
  'from': [
    for (final a in record.envelope.from)
      {'address': a.address, 'displayName': ?a.displayName},
  ],
  'to': [
    for (final a in record.envelope.to)
      {'address': a.address, 'displayName': ?a.displayName},
  ],
  'sentAt': ?record.envelope.sentAt?.toUtc().toIso8601String(),
  if (record.flags case final f?)
    'flags': {
      'read': f.isRead,
      'flagged': f.isFlagged,
      'answered': f.isAnswered,
      'draft': f.isDraft,
    },
};

final class _MailFolders extends _Command {
  _MailFolders(super.context) {
    argParser.addOption('account', help: 'Account ID, label, or login.');
  }
  @override
  final name = 'folders';
  @override
  final description = 'List mail folders for an account.';

  @override
  Future<void> run() =>
      _withMail(context, option('account'), (provider, session) async {
        final boxes = _mailValue(await provider.listMailboxes(session.begin()));
        if (asJson) {
          return context.json([
            for (final b in boxes)
              {
                'id': b.id.value,
                'name': b.displayName,
                'isInbox': b.isInbox,
                'totalCount': ?b.totalCount,
              },
          ]);
        }
        for (final b in boxes) {
          final count = b.totalCount == null ? '' : ' (${b.totalCount})';
          context.out.writeln('${b.displayName}$count  [${b.id.value}]');
        }
      });
}

final class _MailList extends _Command {
  _MailList(super.context) {
    argParser
      ..addOption('account', help: 'Account ID, label, or login.')
      ..addOption('folder', defaultsTo: 'INBOX', help: 'Folder name or ID.')
      ..addOption('limit', defaultsTo: '20', help: 'Maximum messages to list.');
  }
  @override
  final name = 'list';
  @override
  final description = 'List message headers in a mail folder.';

  @override
  Future<void> run() => _withMail(context, option('account'), (
    provider,
    session,
  ) async {
    final limit = int.tryParse(option('limit') ?? '20');
    if (limit == null || limit < 1 || limit > 100) {
      usageException('--limit must be between 1 and 100.');
    }
    final folder = await _resolveMailFolder(
      provider,
      session,
      option('folder')!,
    );
    final page = _mailValue(
      await provider.fetchHeaders(
        folder.id,
        limit: limit,
        lease: session.begin(),
      ),
    );
    if (asJson) {
      return context.json([for (final m in page.messages) _headerJson(m)]);
    }
    if (page.messages.isEmpty) {
      context.out.writeln('No messages in ${folder.displayName}.');
      return;
    }
    for (final m in page.messages) {
      final read = m.flags?.isRead == false ? '*' : ' ';
      final from = m.envelope.from.firstOrNull?.address ?? '';
      final date =
          m.envelope.sentAt?.toUtc().toIso8601String().substring(0, 16) ?? '';
      final rid = switch (m.remote) {
        MailOpaqueIdentity(:final value) => value,
        MailImapIdentity(:final uid, :final uidValidity) => '$uidValidity:$uid',
      };
      context.out.writeln('$read $date  $from  ${m.envelope.subject}  [$rid]');
    }
  });
}

final class _MailRead extends _Command {
  _MailRead(super.context) {
    argParser
      ..addOption('account', help: 'Account ID, label, or login.')
      ..addOption('folder', defaultsTo: 'INBOX', help: 'Folder name or ID.');
  }
  @override
  final name = 'read';
  @override
  final description = 'Read a message body, attachments, and crypto status.';

  @override
  Future<void> run() => _withMail(context, option('account'), (
    provider,
    session,
  ) async {
    final wantedId = onlyArgument;
    final folder = await _resolveMailFolder(
      provider,
      session,
      option('folder')!,
    );
    final page = _mailValue(
      await provider.fetchHeaders(folder.id, limit: 50, lease: session.begin()),
    );
    final match = page.messages.where((m) {
      if (m.id.value == wantedId) return true;
      return switch (m.remote) {
        MailOpaqueIdentity(:final value) => value == wantedId,
        MailImapIdentity(:final uid, :final uidValidity) =>
          '$uidValidity:$uid' == wantedId || '$uid' == wantedId,
      };
    }).firstOrNull;
    if (match == null) {
      throw CliException(
        'No message matching "$wantedId" in ${folder.displayName}.',
      );
    }
    final msg = _mailValue(
      await provider.fetchMessage(
        match.remote,
        budget: const MailReadBudget(),
        lease: session.begin(),
      ),
    );
    final crypto = msg.cryptoStatus;
    if (asJson) {
      return context.json({
        'subject': msg.envelope.subject,
        'from': [for (final a in msg.envelope.from) a.address],
        'to': [for (final a in msg.envelope.to) a.address],
        'sentAt': ?msg.envelope.sentAt?.toUtc().toIso8601String(),
        'crypto': {
          'kind': crypto.kind.name,
          'verified': crypto.verified,
          'protocol': ?crypto.protocol,
          'micalg': ?crypto.micalg,
          'signerIdentity': ?crypto.signerIdentity,
          'keyId': ?crypto.keyId,
          'algorithm': ?crypto.algorithm,
        },
        'attachments': [
          for (final a in msg.attachments)
            {
              'name': a.displayName,
              'mediaType': a.mediaType,
              'size': a.observedSize,
            },
        ],
        'plainText': ?msg.body.plainText,
      });
    }
    context.out.writeln('Subject: ${msg.envelope.subject}');
    context.out.writeln(
      'From: ${msg.envelope.from.map((a) => a.address).join(', ')}',
    );
    if (crypto.kind != MailCryptoKind.none) {
      final state = crypto.verified ? 'verified' : 'unverified';
      context.out.writeln('Security: ${crypto.kind.name} ($state)');
    }
    if (msg.attachments.isNotEmpty) {
      context.out.writeln(
        'Attachments: ${msg.attachments.map((a) => a.displayName).join(', ')}',
      );
    }
    context.out.writeln();
    context.out.writeln(msg.body.plainText ?? '(no plain text body)');
  });
}

final class _MailSearch extends _Command {
  _MailSearch(super.context) {
    argParser
      ..addOption('account', help: 'Account ID, label, or login.')
      ..addOption('folder', defaultsTo: 'INBOX', help: 'Folder name or ID.')
      ..addOption(
        'field',
        defaultsTo: 'subject',
        allowed: [for (final f in MailProviderSearchField.values) f.name],
      )
      ..addOption('limit', defaultsTo: '20');
  }
  @override
  final name = 'search';
  @override
  final description = 'Search messages on the server.';

  @override
  Future<void> run() => _withMail(context, option('account'), (
    provider,
    session,
  ) async {
    if (provider is! MailProviderSearch) {
      throw const CliException('This account does not support server search.');
    }
    final query = onlyArgument;
    final limit = int.tryParse(option('limit') ?? '20') ?? 20;
    final field = MailProviderSearchField.values.byName(option('field')!);
    final folder = await _resolveMailFolder(
      provider,
      session,
      option('folder')!,
    );
    final result = _mailValue(
      await (provider as MailProviderSearch).search(
        MailProviderSearchRequest(
          mailbox: folder.id,
          query: query,
          field: field,
          maxResults: limit.clamp(1, 100),
        ),
        lease: session.begin(),
      ),
    );
    if (asJson) {
      return context.json([for (final m in result.messages) _headerJson(m)]);
    }
    if (result.messages.isEmpty) {
      context.out.writeln('No matches for "$query".');
      return;
    }
    for (final m in result.messages) {
      context.out.writeln(
        '${m.envelope.from.firstOrNull?.address ?? ''}  ${m.envelope.subject}',
      );
    }
  });
}

final class _MailOof extends _Command {
  _MailOof(super.context) {
    argParser.addOption('account', help: 'Account ID, label, or login.');
  }
  @override
  final name = 'oof';
  @override
  final description = 'Show Out-of-Office (Automatic Replies) settings.';

  @override
  Future<void> run() => _withMail(context, option('account'), (
    provider,
    session,
  ) async {
    if (provider is! MailOofProvider) {
      throw const CliException('This account does not support Out-of-Office.');
    }
    final settings = _mailValue(
      await (provider as MailOofProvider).getOutOfOffice(
        lease: session.begin(),
      ),
    );
    if (asJson) {
      return context.json({
        'state': settings.state.name,
        'startTime': ?settings.startTime?.toUtc().toIso8601String(),
        'endTime': ?settings.endTime?.toUtc().toIso8601String(),
        'internal': ?settings.internal?.body,
        'externalKnown': ?settings.externalKnown?.body,
        'externalUnknown': ?settings.externalUnknown?.body,
      });
    }
    context.out.writeln('Out-of-Office: ${settings.state.name}');
    if (settings.startTime != null && settings.endTime != null) {
      context.out.writeln(
        'Window: ${settings.startTime!.toUtc().toIso8601String()} -> '
        '${settings.endTime!.toUtc().toIso8601String()}',
      );
    }
  });
}

final class _MailFolderCreate extends _Command {
  _MailFolderCreate(super.context) {
    argParser
      ..addOption('account', help: 'Account ID, label, or login.')
      ..addOption('parent', defaultsTo: '0', help: 'Parent folder ID.');
  }
  @override
  final name = 'folder-create';
  @override
  final description = 'Create a new mail folder.';

  @override
  Future<void> run() =>
      _withMail(context, option('account'), (provider, session) async {
        if (provider is! MailFolderManagementProvider) {
          throw const CliException(
            'This account does not support folder management.',
          );
        }
        final created = _mailValue(
          await (provider as MailFolderManagementProvider).createMailFolder(
            displayName: onlyArgument,
            parentId: option('parent') ?? '0',
            lease: session.begin(),
          ),
          write: true,
        );
        if (asJson) {
          return context.json({
            'id': created.id.value,
            'name': created.displayName,
          });
        }
        context.out.writeln(
          'Created ${created.displayName} [${created.id.value}].',
        );
      });
}

final class _MailFolderRename extends _Command {
  _MailFolderRename(super.context) {
    argParser.addOption('account', help: 'Account ID, label, or login.');
  }
  @override
  final name = 'folder-rename';
  @override
  final description =
      'Rename a mail folder: folder-rename <folder> <new-name>.';

  @override
  Future<void> run() =>
      _withMail(context, option('account'), (provider, session) async {
        if (provider is! MailFolderManagementProvider) {
          throw const CliException(
            'This account does not support folder management.',
          );
        }
        final rest = argResults!.rest;
        if (rest.length != 2) {
          usageException('Expected <folder> <new-name>.');
        }
        final folder = await _resolveMailFolder(provider, session, rest[0]);
        _mailValue(
          await (provider as MailFolderManagementProvider).renameMailFolder(
            mailbox: folder.id,
            displayName: rest[1],
            lease: session.begin(),
          ),
          write: true,
        );
        if (asJson) {
          return context.json({'renamed': folder.id.value, 'name': rest[1]});
        }
        context.out.writeln('Renamed ${folder.displayName} to ${rest[1]}.');
      });
}

final class _MailFolderDelete extends _Command {
  _MailFolderDelete(super.context) {
    argParser.addOption('account', help: 'Account ID, label, or login.');
  }
  @override
  final name = 'folder-delete';
  @override
  final description = 'Delete a mail folder.';

  @override
  Future<void> run() => _withMail(context, option('account'), (
    provider,
    session,
  ) async {
    if (provider is! MailFolderManagementProvider) {
      throw const CliException(
        'This account does not support folder management.',
      );
    }
    final folder = await _resolveMailFolder(provider, session, onlyArgument);
    _mailValue(
      await (provider as MailFolderManagementProvider).deleteMailFolder(
        mailbox: folder.id,
        lease: session.begin(),
      ),
      write: true,
    );
    if (asJson) {
      return context.json({'deleted': folder.id.value});
    }
    context.out.writeln('Deleted ${folder.displayName}.');
  });
}

final class _MailWatch extends _Command {
  _MailWatch(super.context) {
    argParser
      ..addOption('account', help: 'Account ID, label, or login.')
      ..addOption('folder', defaultsTo: 'INBOX', help: 'Folder name or ID.')
      ..addOption(
        'timeout',
        defaultsTo: '30',
        help: 'Heartbeat wait in seconds (1-240).',
      );
  }
  @override
  final name = 'watch';
  @override
  final description =
      'Wait for one push notification (IMAP IDLE, ActiveSync Ping, EWS Streaming, or JMAP).';

  @override
  Future<void> run() =>
      _withMail(context, option('account'), (provider, session) async {
        if (provider is! MailFolderPushProvider) {
          throw const CliException(
            'This account does not support push notifications.',
          );
        }
        final seconds = int.tryParse(option('timeout') ?? '30');
        if (seconds == null || seconds < 1 || seconds > 240) {
          usageException('--timeout must be between 1 and 240.');
        }
        final folder = await _resolveMailFolder(
          provider,
          session,
          option('folder')!,
        );
        final note = _mailValue(
          await (provider as MailFolderPushProvider).waitForFolderChanges(
            folder.id,
            heartbeatSeconds: seconds,
            lease: session.begin(),
          ),
        );
        if (asJson) {
          return context.json({
            'hasChanges': note.hasChanges,
            'changedFolderIds': note.changedFolderIds,
            'recommendedHeartbeatSeconds': ?note.recommendedHeartbeatSeconds,
          });
        }
        context.out.writeln(
          note.hasChanges
              ? 'Changes detected in: ${note.changedFolderIds.join(', ')}'
              : 'No changes within ${seconds}s.',
        );
      });
}

final class _MailRules extends _Command {
  _MailRules(super.context) {
    argParser
      ..addOption('account', help: 'Account ID, label, or login.')
      ..addOption('delete', help: 'Delete server inbox rule by ID.');
  }
  @override
  final name = 'rules';
  @override
  final description =
      'List or delete server-side inbox rules (Exchange EWS / Microsoft Graph).';

  @override
  Future<void> run() =>
      _withMail(context, option('account'), (provider, session) async {
        if (provider is! MailServerRulesProvider) {
          throw const CliException(
            'This account does not support server-side inbox rules.',
          );
        }
        final rulesProvider = provider as MailServerRulesProvider;
        if (option('delete') case final id?) {
          _mailValue(
            await rulesProvider.deleteInboxRule(id, lease: session.begin()),
            write: true,
          );
          if (asJson) return context.json({'deleted': id});
          context.out.writeln('Deleted inbox rule $id.');
          return;
        }
        final rules = _mailValue(
          await rulesProvider.listInboxRules(lease: session.begin()),
        );
        if (asJson) {
          return context.json([
            for (final r in rules)
              {
                'id': ?r.id,
                'displayName': r.displayName,
                'enabled': r.enabled,
                'sequence': r.sequence,
                'senderContains': r.senderContains,
                'subjectContains': r.subjectContains,
                'moveToFolderId': ?r.moveToFolderId,
                'markAsRead': r.markAsRead,
                'stopProcessingRules': r.stopProcessingRules,
              },
          ]);
        }
        if (rules.isEmpty) {
          context.out.writeln('No server-side inbox rules configured.');
          return;
        }
        for (final r in rules) {
          final state = r.enabled ? 'on ' : 'off';
          context.out.writeln(
            '${r.sequence}. [$state] ${r.displayName}  [${r.id ?? ''}]',
          );
        }
      });
}
