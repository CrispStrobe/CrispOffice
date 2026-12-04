part of 'repository.dart';

/// One page of retained browse or sync headers for an exact local folder.
final class MailSavedFolderHeaderPage {
  const MailSavedFolderHeaderPage(this.headers, this.next);

  final List<MailHeaderRecord> headers;
  final MailSavedFolderHeaderCursor? next;
}

/// A position scoped to one exact account profile and mailbox. It can be
/// resumed after reopening that profile without keeping a cache owner alive.
final class MailSavedFolderHeaderCursor {
  const MailSavedFolderHeaderCursor._(
    this._mailbox,
    this._year,
    this._suffix,
    this._id,
  );

  final MailMailboxId _mailbox;
  final int _year;
  final String _suffix;
  final String _id;
}

extension MailSavedFolderHeaders on SqliteMailRepository {
  /// Uses the last verified Inbox role. Legacy IMAP and Gmail caches can
  /// resolve their protocol-defined Inbox ID without a new connection.
  Future<MailResult<MailMailboxId?>> savedInbox(MailAccountId account) => _run(
    () => _db.transaction(() async {
      final owner = await _account(account);
      final recorded = await _rows(
        'SELECT mailbox FROM saved_inbox WHERE account=?',
        [account.value],
      );
      final id =
          recorded.singleOrNull?.read<String>('mailbox') ??
          switch (owner.read<String>('provider')) {
            'imap' || 'gmail' => 'INBOX',
            _ => null,
          };
      if (id == null) return null;
      final local = await _rows(
        'SELECT id FROM mailboxes WHERE account=? AND id=?',
        [account.value, id],
      );
      return local.isEmpty ? null : MailMailboxId(id, account: account);
    }),
  );

  /// Combines the observed browsed window and durable sync membership. Paging
  /// uses absolute message dates and stable IDs, including for undated rows.
  /// Only the selected folder's headers are read, without body/blob queries.
  Future<MailResult<MailSavedFolderHeaderPage>> listSavedFolderHeaders(
    MailMailboxId mailbox, {
    MailSavedFolderHeaderCursor? cursor,
    int limit = 50,
  }) => _run(() async {
    if (limit < 1 || limit > 100 || limit > limits.maxPageSize) {
      SqliteMailRepository._fail(MailProblemCode.invalidInput);
    }
    _id(mailbox.value);
    if (cursor != null && cursor._mailbox != mailbox) {
      SqliteMailRepository._fail(MailProblemCode.conflict);
    }
    return _db.transaction(() async {
      final account = mailbox.account;
      final owner = await _account(account);
      // The codec stores canonical ISO UTC, including signed extended years
      // and optional trailing microseconds. SQLite's date functions can round
      // close timestamps and reject extended years, so order the components.
      const undatedYear = -300000;
      const candidates =
          '''
        WITH members AS (
          SELECT message FROM memberships WHERE account=? AND mailbox=?
          UNION
          SELECT message FROM mailbox_view_members WHERE account=? AND mailbox=?
        ), dated AS (
          SELECT m.id,
            CASE WHEN json_valid(m.envelope)
              THEN json_extract(m.envelope, '\$.sentAt.instant') END AS instant
          FROM members JOIN messages m ON m.account=? AND m.id=members.message
        ), split AS (
          SELECT id, instant, instr(substr(instant, 2), '-') AS year_length
          FROM dated
        ), dates AS (
          SELECT id,
            coalesce(CAST(substr(instant, 1, year_length) AS INTEGER),
              $undatedYear) AS year,
            coalesce(substr(replace(substr(instant, year_length + 1),
              'Z', '000'), 1, 22), '') AS suffix
          FROM split
        )
      ''';
      const order = 'year DESC,suffix DESC,id';
      final after = cursor == null
          ? ''
          : 'WHERE (year,suffix)<(?,?) OR (year,suffix)=(?,?) AND id>?';
      final positions = await _rows(
        '$candidates SELECT id,year,suffix FROM dates $after ORDER BY $order LIMIT ?',
        [
          account.value,
          mailbox.value,
          account.value,
          mailbox.value,
          account.value,
          if (cursor != null) ...[
            cursor._year,
            cursor._suffix,
            cursor._year,
            cursor._suffix,
            cursor._id,
          ],
          limit + 1,
        ],
      );
      if (positions.isEmpty) return const MailSavedFolderHeaderPage([], null);

      final page = positions.take(limit).toList();
      final ids = [for (final row in page) row.read<String>('id')];
      final details =
          'FROM messages WHERE account=? AND id IN (${List.filled(ids.length, '?').join(',')})';
      final arguments = [account.value, ...ids];
      final size = (await _rows(
        'SELECT sum(length(CAST(id AS BLOB))+length(CAST(remote AS BLOB))+'
        'length(CAST(envelope AS BLOB))) AS bytes $details',
        arguments,
      )).single.read<int>('bytes');
      if (size > _cachedSearchMetadataLimit) {
        SqliteMailRepository._fail(MailProblemCode.quotaExceeded);
      }
      final headers = <String, MailHeaderRecord>{};
      for (final row in await _rows(
        'SELECT id,remote,envelope,flags,conversation $details',
        arguments,
      )) {
        final header = _header(row, account);
        final remote = header.remote;
        if (remote.provider.name != owner.read<String>('provider') ||
            remote is MailImapIdentity && remote.mailbox != mailbox) {
          SqliteMailRepository._fail(MailProblemCode.storageFailure);
        }
        headers[header.id.value] = header;
      }
      final last = page.last;
      return MailSavedFolderHeaderPage(
        List.unmodifiable(ids.map((id) => headers[id]!)),
        positions.length <= limit
            ? null
            : MailSavedFolderHeaderCursor._(
                mailbox,
                last.read<int>('year'),
                last.read<String>('suffix'),
                last.read<String>('id'),
              ),
      );
    });
  });
}
