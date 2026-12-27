part of 'studio_mail_native.dart';

extension _MailboxSync on _StudioMailDialogState {
  void _registerImapBackgroundSync(
    mail.MailClient client,
    mail.MailAccount account,
    int generation,
  ) {
    _unregisterImapBackgroundSync();
    final host = account.incoming.serverConfig.hostname;
    final id = MailAccountId(
      'imap-bg:${account.email}',
      profile: MailProfileId('imap', hostId: host.isNotEmpty ? host : 'imap'),
    );
    _bgSyncAccount = id;
    StudioBackgroundSyncService.instance.registerAccount(id, (
      lease, {
      folderId,
    }) async {
      bool current() =>
          mounted &&
          _currentSession(client, generation) &&
          lease.cancellation?.isCancelled != true;
      if (!current() || _busy) return 0;
      final before = _messages.length;
      await _refreshMailbox();
      if (!current()) return 0;
      return _messages.length >= before ? (_messages.length - before) : 0;
    });
  }

  void _unregisterImapBackgroundSync() {
    final id = _bgSyncAccount;
    if (id == null) return;
    _bgSyncAccount = null;
    StudioBackgroundSyncService.instance.unregisterAccount(id);
  }

  void _cancelMailPolling() {
    _unifiedSource?.detach();
    _offlineHistory.cancel();
    _mailPollTimer?.cancel();
    _mailPollTimer = null;
    _pollProbe?.dispose();
    _pollProbe = null;
    _pollInboxMailbox = null;
    _snapshotRetention = 0;
  }

  Future<void> _startMailPolling(
    mail.MailClient client,
    mail.MailAccount account,
    mail.Mailbox inbox,
    int generation,
  ) async {
    if (!_currentSession(client, generation)) return;
    _updateMail(() => _pollInboxMailbox = inbox);
    final key = _imapLocalIdentity(account).account.value;
    var interval = StudioMailPollPreferences.defaultMinutes;
    var retention = 0;
    var settingsFailed = false;
    try {
      interval = await StudioMailPollPreferences.load(key);
      retention = await StudioMailPollPreferences.loadSnapshotDays(key);
    } on Object {
      settingsFailed = true;
    }
    if (!_currentSession(client, generation)) return;
    _updateMail(() {
      _snapshotRetention = retention;
    });
    _scheduleMailPolling(key, interval);
    if (settingsFailed) _logMailActivity(account, 'settings load failed');
    _logMailActivity(
      account,
      'connected, Inbox headers=${_messages.length}, polling interval=$interval min',
    );

    unawaited(_expireMailSnapshots(client, account, generation));
  }

  Future<void> _expireMailSnapshots(
    mail.MailClient client,
    mail.MailAccount account,
    int generation,
  ) async {
    final store = _draftStore;
    if (_snapshotRetention == 0 || store is! StudioMailMailboxStoreOwner) {
      return;
    }
    final mailboxStore = (store as StudioMailMailboxStoreOwner).mailboxStore;
    if (mailboxStore is! SqliteStudioMailMailboxStore ||
        mailboxStore.account != _imapLocalIdentity(account).account) {
      return;
    }
    try {
      final removed = await mailboxStore.expireMailboxViews(
        DateTime.now().toUtc().subtract(Duration(days: _snapshotRetention)),
      );
      if (removed != 0 && _currentSession(client, generation)) {
        _logMailActivity(account, 'expired offline folder snapshots=$removed');
      }
    } on Object catch (error) {
      if (_currentSession(client, generation)) {
        _logMailActivity(
          account,
          'snapshot expiry failed (${error.runtimeType})',
        );
      }
    }
  }

  void _scheduleMailPolling(String account, int minutes) {
    _mailPollTimer?.cancel();
    if (_pollAccount != account) _mailPollActivity.value = [];
    _pollAccount = account;
    _pollMinutes = minutes;
    _mailPollTimer = minutes == 0
        ? null
        : Timer.periodic(Duration(minutes: minutes), (_) {
            final source = _unifiedSource;
            final scheduler = _inboxTabs
                ? _unifiedScheduler
                : widget.unifiedInboxScheduler;
            if (source == null || scheduler?.schedule(source) != true) {
              unawaited(_pollInbox());
            }
          });
  }

  void _logMailActivity(mail.MailAccount account, String event) {
    final server = account.incoming.serverConfig;
    final entries = _mailPollActivity.value;
    _mailPollActivity.value = [
      ...entries.skip(entries.length >= 80 ? entries.length - 79 : 0),
      '${DateTime.now().toUtc().toIso8601String()} ${server.socketType.name} ${server.hostname}:${server.port} $event',
    ];
  }

  Future<void> _pollInbox({
    bool manual = false,
    bool fromUnified = false,
  }) async {
    if (!_imapPaneActive && !fromUnified) return;
    final client = _client;
    final account = _account;
    final inbox = _pollInboxMailbox;
    final loader = _messageLoader;
    if (client == null ||
        account == null ||
        inbox == null ||
        loader is! NativeStudioMailMessageLoader) {
      return;
    }
    if (_busy ||
        _dialogOpen ||
        _accountNavigationPending ||
        _navigationReleaseRequired ||
        _pollProbe != null) {
      _logMailActivity(
        account,
        'INBOX ${manual ? 'manual' : 'scheduled'} check deferred (busy)',
      );

      return;
    }
    final generation = _sessionGeneration;
    final timer = Stopwatch()..start();
    final source = manual ? 'manual' : 'scheduled';
    _logMailActivity(account, 'INBOX $source check started');
    NativeStudioMailMessageLoader? probe;
    try {
      final reader = loader.openInboxProbe(account);
      probe = reader;
      _pollProbe = probe;
      final observed = await _fetchActivity.run(
        MailMessageFetchStage.checkingInbox,
        () =>
            reader.fetchHeaders(inbox, limit: _StudioMailDialogState._pageSize),
      );
      if (!fromUnified && _currentSession(client, generation)) {
        unawaited(_expireMailSnapshots(client, account, generation));
      }
      if (!_currentSession(client, generation)) return;
      _validateHeaderPage(
        observed,
        inbox,
        limit: _StudioMailDialogState._pageSize,
      );
      _unifiedSource?.update(
        MailMailboxId(inbox.path, account: loader.account),
        observed.messages.map(
          (message) => reader.observedHeader(inbox, message),
        ),
        hasOlder: observed.next != null,
      );
      if (fromUnified) {
        unawaited(_inboxChecks.succeeded());
        return;
      }
      var newHeaders = 0;
      var refreshedView = false;
      final openInbox = _messageMailbox;
      if (openInbox != null &&
          openInbox.path == inbox.path &&
          _mailbox?.path == inbox.path &&
          !_busy &&
          !_dialogOpen &&
          !_accountNavigationPending &&
          !_navigationReleaseRequired) {
        final current = _messages.map(_messageKey).toSet();
        newHeaders = observed.messages
            .where(
              (message) =>
                  !current.contains(_messageKey(message, mailbox: inbox)),
            )
            .length;
        if (newHeaders != 0 || manual) {
          _updateMail(() => _busy = true);
          try {
            final page = await _fetchActivity.run(
              MailMessageFetchStage.checkingInbox,
              () => loader.fetchHeaders(
                openInbox,
                limit: _StudioMailDialogState._pageSize,
              ),
            );
            if (!_currentSession(client, generation)) return;
            _validateHeaderPage(
              page,
              openInbox,
              limit: _StudioMailDialogState._pageSize,
            );
            _adoptHeaderPage(
              openInbox,
              page,
              more: false,
              refreshing: true,
              membershipCapabilities: _membershipCapabilities,
            );
            refreshedView = true;
            await _saveCachedView(client, generation, discoverHistory: true);
          } finally {
            if (_currentSession(client, generation)) {
              _updateMail(() => _busy = false);
            }
          }
        }
      }
      if (!_currentSession(client, generation)) return;
      unawaited(_inboxChecks.succeeded());
      final selected = _messageMailbox;
      final capture = _mailboxCapture;
      if (!refreshedView &&
          !_busy &&
          _mailboxViewSession != null &&
          capture != null &&
          selected != null) {
        unawaited(
          _advanceOfflineBodies(
            capture,
            loader,
            MailMailbox(
              id: MailMailboxId(selected.path, account: loader.account),
              displayName: selected.name,
              isInbox: selected.isInbox,
            ),
          ),
        );
      }
      _logMailActivity(
        account,
        'INBOX $source check ok, ${timer.elapsedMilliseconds} ms, '
        'headers=${observed.messages.length}, new in open Inbox=$newHeaders',
      );
    } on Object catch (error) {
      if (_currentSession(client, generation)) {
        _unifiedSource?.failed();
        _inboxChecks.failed();
        final code = error is StudioMailMessageLoadException
            ? error.code.name
            : null;
        _logMailActivity(
          account,
          'INBOX $source check failed, ${timer.elapsedMilliseconds} ms, '
          'problem=${studioMailPollFailure(error, code: code)}',
        );
      }
    } finally {
      if (identical(_pollProbe, probe)) {
        _pollProbe = null;
        probe?.dispose();
      }
    }
  }
}
