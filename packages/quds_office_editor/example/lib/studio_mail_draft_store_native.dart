import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_store/quds_mail_store_native.dart';
import 'package:quds_mail_store/quds_mail_store_protected.dart';

import 'studio_mail_cache_keychain.dart';
import 'studio_mail_draft_store.dart';

const _mailCacheEncryption = bool.fromEnvironment(
  'CRISPOFFICE_MAIL_ENCRYPTION',
);

/// Opens the shared SQLite mail store in the host application-support container.
/// Each stable account uses its own profile ownership lease, permitting multiple
/// independent accounts while rejecting two concurrent owners of one draft.
/// On a signed SQLCipher build, an explicit build option selects a protected
/// macOS store. Provider credentials remain separate.
Future<StudioMailDraftStore> openStudioMailDraftStore(
  StudioMailDraftAccount identity, {
  Directory? appDirectory,
  bool existingOnly = false,
  MailStoreLimits limits = const MailStoreLimits(),
  MailStoreFaultInjector? faultInjector,
}) async {
  SqliteMailRepository? repository;
  try {
    final directory = appDirectory ?? await getApplicationSupportDirectory();
    final opened = _mailCacheEncryption
        ? await openProtectedNativeMailStore(
            appDirectory: directory,
            profile: identity.profile,
            existingOnly: existingOnly,
            keyProvider: ({required createIfMissing}) =>
                const StudioMailCacheKeychain().load(
                  identity.account.value,
                  createIfMissing: createIfMissing,
                ),
            limits: limits,
            faultInjector: faultInjector,
          )
        : await openNativeMailStore(
            appDirectory: directory,
            profile: identity.profile,
            existingOnly: existingOnly,
            limits: limits,
            faultInjector: faultInjector,
          );
    repository = switch (opened) {
      MailSuccess<SqliteMailRepository>(:final value) => value,
      MailFailure<SqliteMailRepository>(:final problem) =>
        throw StudioMailDraftStoreException(problem.code),
    };
    final accounts = switch (await repository.listAccounts()) {
      MailSuccess<List<MailStoreAccount>>(:final value) => value,
      MailFailure<List<MailStoreAccount>>(:final problem) =>
        throw StudioMailDraftStoreException(problem.code),
    };
    if (accounts.isEmpty && existingOnly) {
      throw const StudioMailDraftStoreException(MailProblemCode.unavailable);
    }
    if (accounts.isEmpty) {
      final created = await repository.createAccount(
        MailStoreAccount(
          id: identity.account,
          provider: identity.provider,
          displayName: 'Local mail draft',
        ),
      );
      if (created case MailFailure<MailUnit>(:final problem)) {
        throw StudioMailDraftStoreException(problem.code);
      }
    } else if (accounts.length != 1 ||
        accounts.single.id != identity.account ||
        accounts.single.provider != identity.provider) {
      throw const StudioMailDraftStoreException(MailProblemCode.conflict);
    }
    return SqliteStudioMailDraftStore(
      repository: repository,
      account: identity.account,
      ownsRepository: true,
    );
  } on Object catch (error) {
    try {
      await repository?.close();
    } on Object {
      // Cleanup never replaces the original content-redacted storage failure.
    }
    if (error is StudioMailDraftStoreException) rethrow;
    throw const StudioMailDraftStoreException(MailProblemCode.storageFailure);
  }
}
