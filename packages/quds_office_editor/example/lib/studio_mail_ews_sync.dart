part of 'studio_mail_ews.dart';

extension _MailboxSync on _StudioMailEwsDialogState {
  void _registerBackgroundSync(
    MailProvider provider,
    MailMailboxId inboxId,
    String label,
  ) {
    _unregisterBackgroundSync();
    final id = provider.account;
    _bgSyncAccount = id;
    StudioBackgroundSyncService.instance.registerAccount(id, (
      bgLease, {
      folderId,
    }) async {
      if (!mounted || !identical(_provider, provider)) return 0;
      final target = folderId != null
          ? MailMailboxId(folderId, account: inboxId.account)
          : (_mailbox?.id ?? inboxId);
      final priorHeaders = _headers;
      final generation = _mailboxGeneration;
      if (_blocked ||
          _needsRefresh ||
          bgLease.cancellation?.isCancelled == true) {
        return 0;
      }
      final res = await provider.fetchHeaders(
        target,
        limit: _StudioMailEwsDialogState._pageSize,
        lease: bgLease,
      );
      if (res case MailSuccess(:final value)) {
        if (!mounted ||
            !identical(_provider, provider) ||
            bgLease.cancellation?.isCancelled == true ||
            _blocked ||
            _needsRefresh ||
            generation != _mailboxGeneration ||
            !identical(priorHeaders, _headers) ||
            _mailbox?.id != target) {
          return 0;
        }
        _validateHeaderPage(
          value,
          target,
          limit: _StudioMailEwsDialogState._pageSize,
          continuing: false,
        );
        if (_sameInboxHead(priorHeaders, value, _next)) return 0;
        final retained = _mergeRefreshedHeaders(priorHeaders, value);
        final previousIds = {for (final h in priorHeaders) h.id};
        final delta = value.messages
            .where((h) => !previousIds.contains(h.id))
            .length;
        _updateMail(() {
          _headers = retained;
          _usedHeaderCursors.clear();
          _next = value.next;
        });
        return delta;
      }
      return 0;
    });
    StudioBackgroundSyncService.instance.coordinator.addAccount(
      account: id,
      label: label.isNotEmpty ? label : _title,
      provider: provider,
    );
  }

  void _unregisterBackgroundSync() {
    final id = _bgSyncAccount;
    if (id == null) return;
    _bgSyncAccount = null;
    StudioBackgroundSyncService.instance.unregisterAccount(id);
    StudioBackgroundSyncService.instance.coordinator.removeAccount(id);
  }

  void _cancelMailPolling() {
    widget.unifiedInboxSource?.detach();
    _mailPollTimer?.cancel();
    _mailPollTimer = null;
    _pushGeneration++;
    _pushCancellation?.cancel(MailCancellationReason.accountChanged);
    _pushCancellation = null;
    _pollInboxMailbox = null;
    _pollAttempt = null;
    _pollRetryAfter = null;
    _smartComposeSource = null;
    _meetingResponseBusy = false;
  }

  Future<void> _startMailPolling(
    MailProvider provider,
    MailOperationLease lease,
    MailMailbox inbox,
  ) async {
    if (!_current(provider, lease)) return;
    _updateMail(() {
      _pollInboxMailbox = inbox;
      _pollLog.value = const [];
    });
    var interval = StudioMailPollPreferences.defaultMinutes;
    try {
      interval = await StudioMailPollPreferences.load(provider.account.value);
    } on Object {
      // The default continues to apply if the preferences cannot be read.
    }
    if (!_current(provider, lease)) return;
    _updateMail(() {
      _scheduleMailPolling(interval);
    });
  }

  void _scheduleMailPolling(int minutes) {
    _mailPollTimer?.cancel();
    _pushGeneration++;
    _pushCancellation?.cancel(MailCancellationReason.accountChanged);
    _pushCancellation = null;
    _pollMinutes = minutes;
    _mailPollTimer = minutes == 0
        ? null
        : Timer.periodic(Duration(minutes: minutes), (_) {
            final source = widget.unifiedInboxSource;
            if (source == null ||
                widget.unifiedInboxScheduler?.schedule(source) != true) {
              unawaited(_pollInbox());
            }
          });
    if (minutes > 0 &&
        _provider is MailFolderPushProvider &&
        _pollInboxMailbox != null) {
      unawaited(_runMailPushLoop(++_pushGeneration));
    }
  }

  Future<void> _runMailPushLoop(int generation) async {
    var heartbeat = 480;
    while (mounted && generation == _pushGeneration && _pollMinutes > 0) {
      final provider = _provider;
      final MailFolderPushProvider? pushProvider =
          provider is MailFolderPushProvider
          ? provider as MailFolderPushProvider
          : null;
      final session = _session;
      final inbox = _pollInboxMailbox;
      if (pushProvider == null ||
          session == null ||
          session.isDisposed ||
          inbox == null ||
          _blocked) {
        return;
      }
      final cancellation = MailCancellationSource();
      _pushCancellation = cancellation;
      final MailOperationLease pushLease;
      try {
        pushLease = session.begin(cancellation: cancellation.token);
      } on MailCancelled {
        return;
      }
      final result = await pushProvider.waitForFolderChanges(
        inbox.id,
        heartbeatSeconds: heartbeat,
        lease: pushLease,
      );
      if (identical(_pushCancellation, cancellation)) {
        _pushCancellation = null;
      }
      if (!mounted || generation != _pushGeneration || !pushLease.isCurrent) {
        return;
      }
      switch (result) {
        case MailSuccess(:final value):
          if (value.recommendedHeartbeatSeconds case final next?
              when next >= 60 && next <= 3540) {
            heartbeat = next;
          }
          if (value.hasChanges) {
            _recordMailPoll('push-change');
            final source = widget.unifiedInboxSource;
            if (source == null ||
                widget.unifiedInboxScheduler?.schedule(source) != true) {
              unawaited(_pollInbox());
            }
          }
        case MailFailure(:final problem):
          if (problem.code == MailProblemCode.cancelled ||
              problem.code == MailProblemCode.staleOperation ||
              problem.code == MailProblemCode.authenticationRequired ||
              problem.code == MailProblemCode.permissionDenied ||
              problem.code == MailProblemCode.unsupported) {
            return;
          }
          await Future<void>.delayed(const Duration(seconds: 30));
      }
    }
  }

  void _recordMailPoll(String event) {
    final entries = _pollLog.value;
    _pollLog.value = [
      ...entries.skip(entries.length >= 80 ? entries.length - 79 : 0),
      '${DateTime.now().toUtc().toIso8601String()} $event',
    ];
  }

  Future<void> _pollInbox({bool fromUnified = false}) async {
    final provider = _provider;
    final session = _session;
    final inbox = _pollInboxMailbox;
    final retryAfter = _pollRetryAfter;
    if ((!widget.inboxActive && !fromUnified) ||
        provider == null ||
        session == null ||
        inbox == null ||
        _blocked ||
        _pollAttempt != null ||
        retryAfter != null && DateTime.now().isBefore(retryAfter)) {
      return;
    }
    final lease = session.begin();
    final attempt = Object();
    final priorHeaders = _headers;
    final originatedInInbox = _mailbox?.id == inbox.id;
    final mailboxGeneration = _mailboxGeneration;
    _pollAttempt = attempt;
    bool current() =>
        _current(provider, lease) && identical(_pollAttempt, attempt);
    try {
      final result = await _fetchActivity.run(
        MailMessageFetchStage.checkingInbox,
        () => provider.fetchHeaders(
          inbox.id,
          limit: _StudioMailEwsDialogState._pageSize,
          lease: lease,
        ),
      );
      if (!current()) return;
      final page = _value(result);
      _validateHeaderPage(
        page,
        inbox.id,
        limit: _StudioMailEwsDialogState._pageSize,
        continuing: false,
      );
      _pollRetryAfter = null;
      final priorFailure = _pollFailure;
      _pollFailure = null;
      if (priorFailure != null && _error == priorFailure) {
        _updateMail(() => _error = null);
      }
      widget.unifiedInboxSource?.update(
        inbox.id,
        page.messages,
        hasOlder: page.next != null,
      );
      unawaited(_inboxChecks.succeeded());
      _recordMailPoll('Inbox check complete, headers=${page.messages.length}');
      if (fromUnified) return;
      final mailbox = _mailbox;
      if (!widget.inboxActive ||
          _blocked ||
          _needsRefresh ||
          mailbox == null ||
          mailboxGeneration != _mailboxGeneration ||
          !identical(priorHeaders, _headers)) {
        return;
      }
      if (!originatedInInbox || _sameInboxHead(priorHeaders, page, _next)) {
        if (_mailboxCapture case final capture?) {
          _scheduleOfflineBodies(
            capture,
            mailbox,
            priorHeaders,
            discoverHistory: true,
          );
        }
        return;
      }
      final retained = _mergeRefreshedHeaders(priorHeaders, page);
      _updateMail(() {
        _busy = true;
        _headers = retained;
        _next = page.next;
        _usedHeaderCursors.clear();
        for (final header in page.messages) {
          if (header.flags == null) continue;
          _confirmedRead.remove(header.remote);
          _confirmedFlagged.remove(header.remote);
        }
      });
      try {
        await _saveCachedView(provider, lease, discoverHistory: true);
      } finally {
        if (current()) _updateMail(() => _busy = false);
      }
    } on Object catch (error) {
      if (!current()) return;
      final String failure = error is _EwsUiFailure
          ? _problem(error.problem, widget.strings.mailConnectionFailed)
          : widget.strings.mailConnectionFailed;
      _pollFailure = failure;
      if (error case _EwsUiFailure(:final problem)) {
        if (problem.retryAfter case final delay?) {
          _pollRetryAfter = DateTime.now().add(delay);
        }
        _recordMailPoll('Inbox check failed (${problem.code.name})');
      } else {
        _recordMailPoll('Inbox check failed (${error.runtimeType})');
      }
      // A dropped or rejected session used to fail silently in the background;
      // the user only saw a mailbox that stopped updating. Show the reason in
      // the existing banner and clear it once a poll succeeds again.
      if (mounted && _error != failure) {
        _updateMail(() => _error = failure);
      }
      widget.unifiedInboxSource?.failed();
      _inboxChecks.failed(retryAt: _pollRetryAfter);
    } finally {
      if (identical(_pollAttempt, attempt)) _pollAttempt = null;
    }
  }

  List<MailHeaderRecord> _mergeRefreshedHeaders(
    List<MailHeaderRecord> priorHeaders,
    MailHeaderPage page,
  ) {
    final observed = {
      for (final header in page.messages) header.remote: header,
    };
    // Keep the loaded older rows and reader. Continue from the refreshed head
    // since server offsets/tokens may have shifted since the previous fetch.
    final priorPositions = {
      for (var index = 0; index < priorHeaders.length; index++)
        priorHeaders[index].remote: index,
    };
    var lastCommon = -1;
    for (final remote in observed.keys) {
      final index = priorPositions[remote];
      if (index != null && index > lastCommon) lastCommon = index;
    }
    final retained = [
      ...observed.values,
      if (page.next != null)
        for (final header in priorHeaders.skip(lastCommon + 1))
          if (!observed.containsKey(header.remote)) header,
    ].take(_StudioMailEwsDialogState._maxHeaders).toList();
    if (retained.map((header) => header.id).toSet().length != retained.length) {
      throw const _EwsUiFailure(MailProblem(MailProblemCode.conflict));
    }
    return retained;
  }

  bool _sameInboxHead(
    List<MailHeaderRecord> current,
    MailHeaderPage observed,
    MailCursor? cursor,
  ) {
    final count = observed.messages.length;
    if (current.length < count ||
        observed.next == null && current.length != count ||
        current.length == count &&
            (cursor == null) != (observed.next == null)) {
      return false;
    }
    for (var index = 0; index < count; index++) {
      final before = current[index];
      final after = observed.messages[index];
      if (before.remote != after.remote ||
          _isRead(before) != (after.flags?.isRead ?? _isRead(before)) ||
          _isFlagged(before) !=
              (after.flags?.isFlagged ?? _isFlagged(before))) {
        return false;
      }
    }
    return true;
  }
}
