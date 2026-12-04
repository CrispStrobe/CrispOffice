import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_store/quds_mail_store.dart';

import 'studio_mail_body_download.dart';
import 'studio_mail_mailbox_store.dart';

/// The connected account owns an explicit page request. Dialogs can observe
/// or stop it. Losing the connection leaves the durable request intact.
final class StudioMailOfflineDownloads extends ChangeNotifier {
  _DownloadConnection? _connection;
  MailOfflineDownloadRequest? _request;
  MailCancellationSource? _active;
  bool _updating = false;
  bool _ready = false;
  MailBodyDownloadProgress? _progress;
  MailBodyDownloadReport? _report;
  MailProblemCode? _problem;
  DateTime? _retryAt;
  Timer? _retryTimer;

  bool get available => _connection != null;
  bool get busy => _updating || running;
  bool get running => _active != null;
  bool get canEnqueue => _ready && !busy && _request == null;
  bool get hasPendingRequest => _request != null;
  bool get canResume =>
      !busy &&
      hasPendingRequest &&
      (_retryAt == null || !DateTime.now().isBefore(_retryAt!));
  DateTime? get retryAt => _retryAt;
  MailBodyDownloadProgress? get progress => _progress;
  MailBodyDownloadReport? get report => _report;
  MailProblemCode? get problem => _problem;

  void attach(
    StudioMailOfflineDownloadStore store, {
    required MailProvider Function() openProvider,
    required void Function(MailProvider) closeProvider,
    required bool Function() isCurrent,
  }) {
    detach();
    final connection = _DownloadConnection(
      store,
      openProvider,
      closeProvider,
      isCurrent,
    );
    _connection = connection;
    unawaited(_restore(connection));
  }

  bool _current(_DownloadConnection connection) =>
      identical(_connection, connection) && connection.isCurrent();

  Future<void> _restore(_DownloadConnection connection) async {
    _updating = true;
    notifyListeners();
    try {
      final request = await connection.store.readOfflineDownload();
      if (!_current(connection)) return;
      _request = request;
      _ready = true;
    } catch (error) {
      if (_current(connection)) _problem = _code(error);
    } finally {
      if (_current(connection)) {
        _updating = false;
        notifyListeners();
      }
    }
    if (_current(connection)) unawaited(resume());
  }

  Future<void> enqueue(
    MailMailboxId mailbox,
    List<MailHeaderRecord> headers,
  ) async {
    final connection = _connection;
    if (connection == null ||
        !canEnqueue ||
        !_current(connection) ||
        mailbox.account != connection.store.account ||
        headers.any(
          (header) =>
              header.remote.account != mailbox.account ||
              header.id != studioMailCachedMessageId(header.remote),
        )) {
      throw const StudioMailMailboxStoreException(MailProblemCode.conflict);
    }
    _updating = true;
    _problem = null;
    _report = null;
    _progress = null;
    notifyListeners();
    try {
      final request = await connection.store.enqueueOfflineDownload(mailbox, [
        for (final header in headers) header.id,
      ], lease: connection.session.begin());
      if (_current(connection)) _request = request;
    } finally {
      if (_current(connection)) {
        _updating = false;
        notifyListeners();
      }
    }
    if (_current(connection)) unawaited(resume());
  }

  Future<void> resume() async {
    final connection = _connection;
    final request = _request;
    if (connection == null ||
        request == null ||
        !canResume ||
        !_current(connection)) {
      return;
    }
    _clearRetry();
    final active = MailCancellationSource();
    _active = active;
    _problem = null;
    _report = null;
    _progress = _initialProgress(request);
    notifyListeners();

    bool current() =>
        _current(connection) &&
        identical(_active, active) &&
        !active.token.isCancelled;
    MailProvider? provider;
    try {
      final headers = await connection.store.resolveOfflineDownload(
        request,
        lease: connection.session.begin(cancellation: active.token),
      );
      if (!current()) return;
      provider = connection.openProvider();
      final report =
          await MailBodyDownloadRunner(
            provider: provider,
            cache: StudioMailBodyDownloadCache(
              connection.store,
              request: request,
            ),
            session: connection.session,
          ).run(
            mailbox: request.mailbox,
            headers: headers,
            cancellation: active.token,
            isCurrent: current,
            onProgress: (progress) {
              if (!current()) return;
              _progress = progress;
              notifyListeners();
            },
          );
      if (!current()) return;
      if (report.status == MailBodyDownloadStatus.completed) {
        await connection.store.removeOfflineDownload(
          request,
          lease: connection.session.begin(cancellation: active.token),
        );
        if (!current()) return;
        _request = null;
      }
      _report = report;
      _progress = report.progress;
      if (report.problem?.retryAfter case final delay?
          when delay > Duration.zero) {
        _retryAt = DateTime.now().add(delay);
        _retryTimer = Timer(delay, () {
          _clearRetry();
          if (_current(connection)) notifyListeners();
        });
      }
    } catch (error) {
      if (current()) _problem = _code(error);
    } finally {
      if (provider != null) {
        try {
          connection.closeProvider(provider);
        } on Object {
          // A transport closing cannot change a committed body.
        }
      }
      if (current()) {
        _active = null;
        notifyListeners();
      }
    }
  }

  Future<void> stop() async {
    final connection = _connection;
    final request = _request;
    if (connection == null ||
        request == null ||
        _updating ||
        !_current(connection)) {
      return;
    }
    _updating = true;
    _clearRetry();
    _active?.cancel();
    _active = null;
    _problem = null;
    notifyListeners();
    try {
      await connection.store.removeOfflineDownload(
        request,
        lease: connection.session.begin(),
      );
      if (!_current(connection)) return;
      _request = null;
      _report = MailBodyDownloadReport(
        status: MailBodyDownloadStatus.cancelled,
        progress: _progress ?? _initialProgress(request),
      );
    } catch (error) {
      if (_current(connection)) _problem = _code(error);
    } finally {
      if (_current(connection)) {
        _updating = false;
        notifyListeners();
      }
    }
  }

  void _clearRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryAt = null;
  }

  void detach() => _detach();

  void _detach({bool notify = true}) {
    final connection = _connection;
    if (connection == null) return;
    _connection = null;
    _clearRetry();
    _active?.cancel(MailCancellationReason.accountChanged);
    connection.session.dispose();
    _active = null;
    _request = null;
    _ready = false;
    _updating = false;
    _progress = null;
    _report = null;
    _problem = null;
    if (notify) notifyListeners();
  }

  @override
  void dispose() {
    _detach(notify: false);
    super.dispose();
  }

  static MailProblemCode _code(Object error) => switch (error) {
    StudioMailMailboxStoreException(:final code) => code,
    MailCancelled() => MailProblemCode.staleOperation,
    _ => MailProblemCode.storageFailure,
  };

  static MailBodyDownloadProgress _initialProgress(
    MailOfflineDownloadRequest request,
  ) => MailBodyDownloadProgress(
    mailbox: request.mailbox,
    total: request.messages.length,
    downloaded: 0,
    alreadyCached: 0,
    retainedBytes: 0,
  );
}

final class _DownloadConnection {
  _DownloadConnection(
    this.store,
    this.openProvider,
    this.closeProvider,
    this.isCurrent,
  ) : session = MailAccountSession(store.account);

  final StudioMailOfflineDownloadStore store;
  final MailProvider Function() openProvider;
  final void Function(MailProvider) closeProvider;
  final bool Function() isCurrent;
  final MailAccountSession session;
}
