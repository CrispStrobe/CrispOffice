import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_store/quds_mail_store.dart';

import 'studio_mail_body_download.dart';
import 'studio_mail_mailbox_store.dart';

/// One account-owned pass over an explicitly configured folder. The existing
/// sync cursor and complete cached bodies survive process restarts. The local
/// scan position is a durable hint, since folder membership can move underneath it.
final class StudioMailOfflineHistory {
  static const _pageSize = 24;
  static const _bodyLimit = 4;
  MailCancellationSource? _active;
  MailMailboxId? _folder;
  DateTime? _retryAt;

  void cancel() => _active?.cancel(MailCancellationReason.accountChanged);

  /// Returns false when this folder uses the ordinary Inbox policy instead.
  Future<bool> advance({
    required MailMailbox mailbox,
    required MailAccountSession session,
    required StudioMailMailboxStore store,
    required MailProvider Function() openProvider,
    required bool Function() isCurrent,
    DateTime Function()? clock,
  }) async {
    if (store is! StudioMailSyncStore ||
        store is! StudioMailFolderOfflineStore ||
        store is! StudioMailCacheManagerStore ||
        store is! StudioMailOfflineScanStore) {
      return false;
    }
    if (_active != null || !isCurrent()) return true;
    final folders = store as StudioMailFolderOfflineStore;
    final manager = store as StudioMailCacheManagerStore;
    final sync = store as StudioMailSyncStore;
    final scan = store as StudioMailOfflineScanStore;
    final cancellation = MailCancellationSource();
    _active = cancellation;
    final now = clock ?? DateTime.now;
    try {
      final lease = session.begin(cancellation: cancellation.token);
      void check() {
        lease.checkCurrent();
        if (!isCurrent()) {
          throw const MailCancelled(MailCancellationReason.accountChanged);
        }
      }

      check();
      if (mailbox.id.account != sync.account || lease.account != sync.account) {
        return true;
      }
      final rule = await folders.loadFolderOfflinePolicy(mailbox.id);
      check();
      if (rule == MailFolderOfflinePolicy.accountDefault) return false;
      if (rule == MailFolderOfflinePolicy.manual) return true;
      if (_folder != mailbox.id) {
        _folder = mailbox.id;
        _retryAt = null;
      }
      final today = now();
      if (_retryAt case final retryAt? when today.isBefore(retryAt)) {
        return true;
      }

      final policy = await manager.loadCachePolicy();
      check();
      if (!policy.retainBodies || !policy.automaticDownload) return true;
      final usage = await manager.loadCacheUsage();
      check();
      if (usage.messages >= policy.maxMessages ||
          usage.bytes >= policy.maxBytes) {
        return true;
      }
      final provider = openProvider();
      check();
      final registration = await sync.saveSyncMailbox(mailbox);
      check();
      if (registration is MailFailure<MailUnit>) return true;
      final report = await const MailSyncRunner().run(
        provider: provider,
        repository: sync,
        session: session,
        mailbox: mailbox.id,
        pageSize: _pageSize,
        maxPages: 1,
        cancellation: cancellation.token,
      );
      check();
      if (report.problem case final problem?) {
        if (problem.code == MailProblemCode.unsupported ||
            problem.code == MailProblemCode.permissionDenied) {
          return false;
        }
        _delay(problem, now());
        return true;
      }

      final offset = await scan.loadOfflineScanOffset(mailbox.id);
      check();
      final result = await sync.loadSyncMailbox(
        mailbox.id,
        limit: _pageSize,
        offset: offset,
      );
      check();
      if (result case MailSuccess<MailMailboxSyncSnapshot?>(
        value: final window?,
      )) {
        final maxAge = rule.maxAgeDays;
        final oldest = maxAge == null
            ? null
            : today.subtract(Duration(days: maxAge));
        final downloads = MailBodyDownloadRunner(
          provider: provider,
          cache: StudioMailBodyDownloadCache(store),
          session: session,
          budget: studioMailBackgroundBodyBudget,
          maxMessages: 1,
          maxRetainedBytes: 1024 * 1024,
        );
        var examined = 0;
        var requests = 0;
        final presence = store is StudioMailCachedBodyPresence
            ? store as StudioMailCachedBodyPresence
            : null;
        for (final header in window.headers) {
          if (requests >= _bodyLimit) break;
          check();
          examined++;
          final sent = header.envelope.sentAt;
          if (header.flags?.isDraft == true ||
              (oldest != null && (sent == null || sent.isBefore(oldest)))) {
            continue;
          }
          final cached = presence == null
              ? await store.loadMessage(header) != null
              : await presence.hasCachedBody(header);
          check();
          if (cached) continue;
          requests++;
          final download = await downloads.run(
            mailbox: mailbox.id,
            headers: [header],
            cancellation: cancellation.token,
            isCurrent: isCurrent,
          );
          check();
          if (download.problem case final problem?
              when problem.code != MailProblemCode.quotaExceeded ||
                  problem.retryAfter != null) {
            _delay(problem, now());
            examined--; // Retry a transient failure at the next eligible pass.
            break;
          }
        }
        // Wrap after the end so future sync pages inserted before our offset
        // still get a turn. Already saved bodies are skipped on subsequent scans.
        final next = window.offset + examined;
        final resumeAt = next < window.headerCount ? next : 0;
        if (resumeAt != offset) {
          await scan.saveOfflineScanOffset(
            mailbox.id,
            resumeAt,
            expectedRule: rule,
            lease: lease,
          );
        }
      }
      return true;
    } on MailCancelled {
      return true;
    } on Object {
      _retryAt = now().add(const Duration(minutes: 1));
      return true;
    } finally {
      cancellation.cancel(MailCancellationReason.disposed);
      _active = null;
    }
  }

  void _delay(MailProblem problem, DateTime now) {
    final delay = problem.retryAfter;
    _retryAt = now.add(
      delay != null && delay > Duration.zero
          ? delay
          : const Duration(minutes: 1),
    );
  }
}
