import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_store/quds_mail_store.dart';

import 'credentials/utils/async_lock.dart';
import 'studio_mail_draft_store.dart';
import 'studio_mail_local_accounts.dart';
import 'studio_mail_mailbox_store.dart';

/// Offline Inbox reads use the existing account cache under a short lease.
final class StudioMailOfflineInboxCache {
  final _operations = AsyncLock();
  StudioMailDraftStore? _owner;

  Future<void> release() => _operations.synchronized(_release);

  Future<void> _release() async {
    await _owner?.close();
    _owner = null;
  }

  Future<T> read<T>(
    MailLocalAccountRecord expected, {
    required StudioMailLocalAccountStore directory,
    required StudioMailDraftStoreFactory openStore,
    required Future<T> Function(StudioMailMailboxStore) action,
  }) => _operations.synchronized(() async {
    await _release();
    Future<StudioMailDraftAccount> verify() async {
      final rows = (await directory.load()).where(
        (row) => row.id == expected.id,
      );
      final current = rows.singleOrNull;
      if (current == null ||
          current.revision != expected.revision ||
          !current.hasSameIdentity(expected)) {
        throw const StudioMailDraftStoreException(MailProblemCode.conflict);
      }
      return studioMailLocalAccountIdentity(current);
    }

    final identity = await verify();
    final owner = await openStore(identity);
    _owner = owner;
    final T result;
    try {
      if (owner is! StudioMailMailboxStoreOwner) {
        throw const StudioMailDraftStoreException(MailProblemCode.unsupported);
      }
      final store = (owner as StudioMailMailboxStoreOwner).mailboxStore;
      if (store.account != identity.account) {
        throw const StudioMailDraftStoreException(MailProblemCode.conflict);
      }
      result = await action(store);
    } finally {
      await _release();
    }
    await verify();
    return result;
  });
}
