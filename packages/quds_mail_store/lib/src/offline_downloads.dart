part of 'repository.dart';

extension MailOfflineDownloads on SqliteMailRepository {
  Future<MailResult<MailOfflineDownloadRequest?>> readOfflineDownload(
    MailAccountId account,
  ) => _run(() async {
    await _account(account);
    return _offlineDownload(account);
  });

  Future<MailOfflineDownloadRequest?> _offlineDownload(
    MailAccountId account,
  ) async {
    final rows = await _rows(
      'SELECT id,substr(mailbox,1,1025) AS mailbox,'
      'substr(messages,1,160001) AS messages '
      'FROM offline_download_request WHERE account=?',
      [account.value],
    );
    final row = rows.singleOrNull;
    if (row == null) return null;
    final id = row.read<int>('id');
    final mailbox = row.read<String>('mailbox');
    final encoded = row.read<String>('messages');
    _id(mailbox);
    if (id < 1 || encoded.length > 160000) {
      SqliteMailRepository._fail(MailProblemCode.storageFailure);
    }
    final raw = jsonDecode(encoded);
    if (raw is! List || raw.isEmpty || raw.length > 100) {
      SqliteMailRepository._fail(MailProblemCode.storageFailure);
    }
    final messages = [for (final value in raw) MailMessageId(value as String)];
    _validateOfflineDownloadMessages(messages);
    return MailOfflineDownloadRequest(
      id: id,
      mailbox: MailMailboxId(mailbox, account: account),
      messages: messages,
    );
  }

  /// Atomically accepts one outstanding request for this account.
  Future<MailResult<MailOfflineDownloadRequest>> enqueueOfflineDownload(
    MailMailboxId mailbox,
    List<MailMessageId> messages, {
    required MailOperationLease lease,
  }) {
    final frozen = List<MailMessageId>.of(messages);
    return _write(() async {
      final account = mailbox.account;
      await _account(account, active: true);
      _id(mailbox.value);
      _validateOfflineDownloadMessages(frozen);
      _scopeOfflineDownload(mailbox, lease);
      if (await _offlineDownload(account) != null) {
        SqliteMailRepository._fail(MailProblemCode.conflict);
      }
      await _offlineDownloadHeaders(mailbox, frozen);
      final encoded = jsonEncode(
        frozen.map((message) => message.value).toList(),
      );
      if (encoded.length > 160000) {
        SqliteMailRepository._fail(MailProblemCode.quotaExceeded);
      }
      await _db.customStatement(
        'INSERT INTO offline_download_request(account,mailbox,messages) '
        'VALUES(?,?,?)',
        [account.value, mailbox.value, encoded],
      );
      final request = (await _offlineDownload(account))!;
      lease.checkCurrent();
      return request;
    });
  }

  void _scopeOfflineDownload(MailMailboxId mailbox, MailOperationLease lease) {
    if (mailbox.account != lease.account) {
      SqliteMailRepository._fail(MailProblemCode.permissionDenied);
    }
    lease.checkCurrent();
  }

  void _validateOfflineDownloadMessages(List<MailMessageId> messages) {
    if (messages.isEmpty ||
        messages.length > 100 ||
        messages.toSet().length != messages.length) {
      SqliteMailRepository._fail(MailProblemCode.invalidInput);
    }
    for (final message in messages) {
      _id(message.value);
    }
  }

  Future<MailResult<List<MailHeaderRecord>>> resolveOfflineDownload(
    MailOfflineDownloadRequest request, {
    required MailOperationLease lease,
  }) => _run(
    () => _db.transaction(() async {
      _scopeOfflineDownload(request.mailbox, lease);
      final persisted = await _offlineDownload(request.mailbox.account);
      if (persisted == null ||
          persisted.id != request.id ||
          persisted.mailbox != request.mailbox) {
        SqliteMailRepository._fail(MailProblemCode.staleOperation);
      }
      final headers = await _offlineDownloadHeaders(
        persisted.mailbox,
        persisted.messages,
      );
      lease.checkCurrent();
      return headers;
    }),
  );

  Future<List<MailHeaderRecord>> _offlineDownloadHeaders(
    MailMailboxId mailbox,
    List<MailMessageId> messages,
  ) async {
    final account = mailbox.account;
    final arguments = <Object?>[
      account.value,
      mailbox.value,
      ...messages.map((message) => message.value),
    ];
    final scope =
        'FROM memberships s JOIN messages m '
        'ON m.account=s.account AND m.id=s.message '
        'JOIN mailbox_sync_state b ON b.account=s.account AND b.mailbox=s.mailbox '
        'WHERE s.account=? AND s.mailbox=? AND s.message IN '
        '(${List.filled(messages.length, '?').join(',')})';
    final sizes = (await _rows(
      'SELECT count(*) AS n,coalesce(sum(length(CAST(m.envelope AS BLOB)) + '
      'length(CAST(m.remote AS BLOB))),0) AS bytes $scope',
      arguments,
    )).single;
    if (sizes.read<int>('n') != messages.length) {
      SqliteMailRepository._fail(MailProblemCode.conflict);
    }
    if (sizes.read<int>('bytes') > _syncMetadataLimit * 4) {
      SqliteMailRepository._fail(MailProblemCode.quotaExceeded);
    }
    final rows = await _rows('SELECT m.* $scope', arguments);
    final headers = {
      for (final row in rows) row.read<String>('id'): _header(row, account),
    };
    return List.unmodifiable(messages.map((id) => headers[id.value]!));
  }

  /// A later request cannot be removed by a delayed completion of this one.
  Future<MailResult<MailUnit>> removeOfflineDownload(
    MailOfflineDownloadRequest request, {
    required MailOperationLease lease,
  }) => _write(() async {
    final mailbox = request.mailbox;
    _scopeOfflineDownload(mailbox, lease);
    await _account(mailbox.account);
    await _db.customStatement(
      'DELETE FROM offline_download_request WHERE account=? AND mailbox=? AND id=?',
      [mailbox.account.value, mailbox.value, request.id],
    );
    lease.checkCurrent();
    return MailUnit.value;
  });
}
