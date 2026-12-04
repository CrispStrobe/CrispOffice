/// Native app-container storage. Import this entry only on Dart VM targets.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'src/errors.dart';
import 'src/models.dart';
import 'src/native_cipher.dart';
import 'src/owner_locked_executor.dart';
import 'src/platform_configuration.dart';
import 'src/repository.dart';

export 'quds_mail_store.dart';
export 'src/native_cipher.dart' show nativeMailCipherKeyBytes;

/// Open one profile in the host's explicitly supplied application container.
///
/// The host resolves [appDirectory] using its platform application-support API.
/// This function never chooses a global path, stores credentials, or logs SQL.
/// A sibling SQLite transaction enforces a single live owner across connections,
/// isolates and processes. The operating system releases it after a crash.
///
/// A 32-byte [encryptionKey] requires SQLCipher 4 with FTS5. This opens a
/// keyed database or creates one in a new profile. A legacy plaintext
/// database requires a separate migration.
Future<MailResult<SqliteMailRepository>> openNativeMailStore({
  required Directory appDirectory,
  required MailProfileId profile,
  MailStoreLimits limits = const MailStoreLimits(),
  Uint8List? encryptionKey,
  bool existingOnly = false,
  DateTime Function()? clock,
  MailStoreFaultInjector? faultInjector,
}) async {
  sqlite.Database? owner;
  OwnerLockedMailExecutor? executor;
  Uint8List? key;
  try {
    if (!appDirectory.isAbsolute ||
        !limits.isValid ||
        (encryptionKey != null &&
            encryptionKey.length != nativeMailCipherKeyBytes)) {
      throw const MailStoreStorageException(MailProblemCode.invalidInput);
    }
    if (encryptionKey != null) {
      requireNativeMailCipherCapability();
      key = Uint8List.fromList(encryptionKey);
    }
    final directory = Directory(
      nativeMailProfileDirectory(appDirectory.path, profile),
    );
    if (!existingOnly) await directory.create(recursive: true);
    final database = File(p.join(directory.path, nativeMailDatabaseName));
    // Opening cached mail can run on the UI isolate.
    // ignore: avoid_slow_async_io
    if (existingOnly && !await database.exists()) {
      return const MailFailure(MailProblem(MailProblemCode.unavailable));
    }
    owner = sqlite.sqlite3.open(p.join(directory.path, 'owner.sqlite3'));
    owner.execute('PRAGMA busy_timeout = 0');
    owner.execute('BEGIN EXCLUSIVE');
    // Recheck asynchronously after acquiring the owner lock.
    // ignore: avoid_slow_async_io
    if (existingOnly && !await database.exists()) {
      throw const MailStoreStorageException(MailProblemCode.unavailable);
    }
    final heldOwner = owner;
    executor = OwnerLockedMailExecutor(
      NativeDatabase.createInBackground(
        database,
        setup: _configureMailDatabase(key),
        readPool: 0,
      ),
      () async => heldOwner.close(),
    );
    final result = await SqliteMailRepository.open(
      executor: executor,
      profile: profile,
      limits: limits,
      clock: clock,
      faultInjector: faultInjector,
    );
    if (result is MailFailure<SqliteMailRepository>) await executor.close();
    return result;
  } catch (error) {
    try {
      if (executor != null) {
        await executor.close();
      } else {
        owner?.close();
      }
    } catch (_) {
      // Preserve the sanitized failure that prevented opening.
    }
    if (error is sqlite.SqliteException &&
        (error.resultCode == 5 || error.resultCode == 6)) {
      return const MailFailure(MailProblem(MailProblemCode.conflict));
    }
    if (error is FileSystemException) {
      return MailFailure(
        MailProblem(switch (error.osError?.errorCode) {
          28 || 112 => MailProblemCode.quotaExceeded,
          13 || 5 => MailProblemCode.permissionDenied,
          _ => MailProblemCode.unavailable,
        }),
      );
    }
    return MailFailure(mailStoreProblem(error));
  } finally {
    key?.fillRange(0, key.length, 0);
  }
}

DatabaseSetup _configureMailDatabase(Uint8List? key) => (database) {
  if (key != null) {
    try {
      keyNativeMailDatabase(database, key);
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }
  database.execute('PRAGMA journal_mode = WAL');
  database.execute('PRAGMA synchronous = FULL');
  database.execute('PRAGMA busy_timeout = 5000');
  database.execute('PRAGMA foreign_keys = ON');
};
