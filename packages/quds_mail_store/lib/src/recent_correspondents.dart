part of 'repository.dart';

/// A correspondence observation from an account's retained mail metadata.
final class MailRecentCorrespondent {
  const MailRecentCorrespondent(this.mailbox, this.observedAt);

  final MailAddress mailbox;
  final DateTime? observedAt;
}

/// Reads a bounded sample of recent correspondence without materializing
/// message bodies, draft data, or frozen transport bytes.
extension MailRecentCorrespondents on SqliteMailRepository {
  Future<MailResult<List<MailRecentCorrespondent>>> recentCorrespondents(
    MailAccountId account, {
    List<MailMailboxId> sentMailboxes = const [],
    List<MailMailboxId> excludedMailboxes = const [],
    List<MailMailboxId> prioritizedMailboxes = const [],
  }) {
    final sent = List<MailMailboxId>.of(sentMailboxes);
    final excluded = List<MailMailboxId>.of(excludedMailboxes);
    final prioritized = List<MailMailboxId>.of(prioritizedMailboxes);
    return _run(() async {
      if (sent.length > 8 || excluded.length > 32 || prioritized.length > 4) {
        SqliteMailRepository._fail(MailProblemCode.invalidInput);
      }
      for (final folder in [...sent, ...excluded, ...prioritized]) {
        if (folder.account != account) {
          SqliteMailRepository._fail(MailProblemCode.permissionDenied);
        }
        _id(folder.value);
      }
      return _db.transaction(() async {
        await _account(account);
        final contacts = <MailRecentCorrespondent>[];
        // Position is the provider's observed newest-first order for
        // browsed views. Only inspect the leading indexed members of a few
        // views, and use a bounded membership sample for sync-only folders.
        final observed = await _rows(
          'SELECT mailbox FROM mailbox_views WHERE account=? '
          'ORDER BY captured_at DESC,mailbox LIMIT 8',
          [account.value],
        );
        final outgoing = sent.map((folder) => folder.value).toSet();
        final ignored = excluded.map((folder) => folder.value).toSet();
        final incoming = {
          ...prioritized.map((folder) => folder.value),
          for (final row in observed) row.read<String>('mailbox'),
        }..removeAll({...outgoing, ...ignored});
        final seenHeaders = <String>{};

        Future<void> readHeaders(
          String folder, {
          required bool outgoing,
        }) async {
          final otherScope = _recentMembership(
            outgoing ? excluded.length : excluded.length + sent.length,
          );
          Future<List<QueryRow>> readMembers(bool browsed) => _rows(
            'SELECT m.id,m.envelope FROM ('
            'SELECT message FROM ${browsed ? 'mailbox_view_members' : 'memberships'} '
            'WHERE account=? AND mailbox=? '
            'ORDER BY ${browsed ? 'position' : 'message DESC'} LIMIT ?'
            ') candidate JOIN messages m ON m.account=? AND m.id=candidate.message '
            'WHERE (COALESCE(m.flags,0) & 24)=0 AND NOT $otherScope '
            'AND length(CAST(m.envelope AS BLOB))<=24576',
            [
              account.value,
              folder,
              outgoing ? 96 : 48,
              account.value,
              for (var copy = 0; copy < 2; copy++) ...[
                for (final omitted in excluded) omitted.value,
                if (!outgoing)
                  for (final sentFolder in sent) sentFolder.value,
              ],
            ],
          );
          final view = await readMembers(true);
          final rows = view.isEmpty ? await readMembers(false) : view;
          for (final row in rows) {
            if (!seenHeaders.add(row.read<String>('id'))) continue;
            try {
              final envelope = MailStoreCodec.decodeEnvelope(
                row.read<String>('envelope'),
              );
              final addresses = outgoing
                  ? [...envelope.to, ...envelope.cc, ...envelope.bcc]
                  : envelope.from;
              for (final address in addresses.take(outgoing ? 100 : 8)) {
                contacts.add(MailRecentCorrespondent(address, envelope.sentAt));
              }
            } on FormatException {
              // A malformed cached header never becomes a suggestion.
            }
          }
        }

        for (final folder in outgoing.difference(ignored)) {
          await readHeaders(folder, outgoing: true);
        }
        for (final folder in incoming.take(8)) {
          await readHeaders(folder, outgoing: false);
        }

        final submitted = await _rows(
          "SELECT data FROM outbox WHERE account=? AND state='submitted' "
          'AND length(CAST(data AS BLOB))<=65536 AND json_valid(data) '
          "ORDER BY julianday(json_extract(data,'\$.updatedAt.instant')) "
          'DESC,id LIMIT 64',
          [account.value],
        );
        for (final row in submitted) {
          final data = jsonDecode(row.read<String>('data'));
          if (data case {
            'state': 'submitted',
            'updatedAt': {'instant': final String instant},
            'envelope': {'recipients': final List<Object?> recipients},
            'result': {
              'outcome': 'accepted',
              'recipients': final List<Object?> responses,
            },
          }) {
            final at = DateTime.tryParse(instant);
            final accepted = {
              for (final response in responses)
                if (response case {
                  'recipient': final String email,
                  'acceptance': 'accepted',
                })
                  email,
            };
            for (final email in recipients.take(100).whereType<String>()) {
              if (responses.isEmpty || accepted.contains(email)) {
                contacts.add(MailRecentCorrespondent(MailAddress(email), at));
              }
            }
          }
        }
        contacts.sort(
          (a, b) => (b.observedAt?.microsecondsSinceEpoch ?? 0).compareTo(
            a.observedAt?.microsecondsSinceEpoch ?? 0,
          ),
        );
        return List.unmodifiable(contacts);
      });
    });
  }

  static String _recentMembership(int size) {
    if (size == 0) return '0';
    final ids = List.filled(size, '?').join(',');
    return '(EXISTS (SELECT 1 FROM memberships s '
        'WHERE s.account=m.account AND s.message=m.id AND s.mailbox IN ($ids)) '
        'OR EXISTS (SELECT 1 FROM mailbox_view_members v '
        'WHERE v.account=m.account AND v.message=m.id AND v.mailbox IN ($ids)))';
  }
}
