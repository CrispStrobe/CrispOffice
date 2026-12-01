/// Native staging for moving a retained Mail profile to SQLCipher.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'src/errors.dart';
import 'src/native_cipher.dart';
import 'src/platform_configuration.dart';

/// Create and verify an encrypted snapshot of an existing native Mail profile.
///
/// The original files remain available. The destination is a unique directory
/// on the same filesystem and contains a closed, self-contained database.
/// The normal profile owner lock is held for the export; the returned snapshot
/// can go stale after the lock is released. A host must coordinate cutover
/// separately before it can retire the plaintext source.
Future<MailResult<File>> stageNativeMailStoreEncryption({
  required Directory appDirectory,
  required MailProfileId profile,
  required Uint8List encryptionKey,
}) async {
  if (!appDirectory.isAbsolute ||
      encryptionKey.length != nativeMailCipherKeyBytes) {
    return const MailFailure(MailProblem(MailProblemCode.invalidInput));
  }
  final key = Uint8List.fromList(encryptionKey);
  final path = appDirectory.absolute.path;
  try {
    return await Isolate.run(() => _stage(path, profile, key));
  } on Object catch (error) {
    return MailFailure(mailStoreProblem(error));
  } finally {
    key.fillRange(0, key.length, 0);
  }
}

MailResult<File> _stage(String path, MailProfileId profile, Uint8List key) {
  sqlite.Database? owner;
  Directory? staging;
  var complete = false;
  try {
    final probe = sqlite.sqlite3.openInMemory();
    try {
      requireNativeMailCipher(probe);
    } finally {
      probe.close();
    }

    final profilePath = p.join(path, 'quds_mail', mailStoreNamespace(profile));
    final legacy = p.join(profilePath, 'mail.sqlite3');
    if (FileSystemEntity.typeSync(legacy, followLinks: false) !=
        FileSystemEntityType.file) {
      throw const MailStoreStorageException(MailProblemCode.unavailable);
    }
    owner = sqlite.sqlite3.open(p.join(profilePath, 'owner.sqlite3'));
    owner.execute('PRAGMA busy_timeout = 0');
    try {
      owner.execute('BEGIN EXCLUSIVE');
    } on sqlite.SqliteException catch (error) {
      if (error.resultCode == 5 || error.resultCode == 6) {
        throw const MailStoreStorageException(MailProblemCode.conflict);
      }
      rethrow;
    }

    staging = Directory(profilePath).createTempSync('mail-cipher-stage-');
    final file = File(p.join(staging.path, 'mail.sqlite3'));
    final database = sqlite.sqlite3.open(file.path, uri: true);
    try {
      keyNativeMailDatabase(database, key);
      _exportProfile(database, legacy, profile);
    } finally {
      database.close();
    }

    final check = sqlite.sqlite3.open(
      file.path,
      mode: sqlite.OpenMode.readOnly,
    );
    try {
      keyNativeMailDatabase(check, key);
      final integrity = check.select('PRAGMA integrity_check');
      if (integrity.length != 1 ||
          integrity.single.values.single != 'ok' ||
          check.select('PRAGMA cipher_integrity_check').isNotEmpty ||
          check.select('PRAGMA foreign_key_check').isNotEmpty) {
        throw const MailStoreStorageException(MailProblemCode.storageFailure);
      }
      _requireProfile(check, 'main', profile);
      check.select('SELECT rowid FROM mail_fts LIMIT 1');
    } finally {
      check.close();
    }
    complete = true;
    return MailSuccess(file);
  } on FileSystemException catch (error) {
    return MailFailure(
      MailProblem(switch (error.osError?.errorCode) {
        28 || 112 => MailProblemCode.quotaExceeded,
        13 || 5 => MailProblemCode.permissionDenied,
        _ => MailProblemCode.unavailable,
      }),
    );
  } on Object catch (error) {
    return MailFailure(mailStoreProblem(error));
  } finally {
    key.fillRange(0, key.length, 0);
    try {
      owner?.close();
    } finally {
      if (staging != null && !complete) {
        try {
          staging.deleteSync(recursive: true);
        } on FileSystemException {
          // A failed cleanup can leave an encrypted candidate only.
        }
      }
    }
  }
}

void _exportProfile(
  sqlite.Database database,
  String legacy,
  MailProfileId profile,
) {
  final readOnly = Uri.file(legacy).replace(queryParameters: {'mode': 'ro'});
  database.execute("ATTACH DATABASE ? AS legacy KEY ''", [readOnly.toString()]);
  database.execute('BEGIN');
  try {
    _requireProfile(database, 'legacy', profile);
    final version =
        database.select('PRAGMA legacy.user_version').single.values.single
            as int;
    database.select("SELECT sqlcipher_export('main', 'legacy')");
    database.execute('PRAGMA main.user_version = $version');
    _requireProfile(database, 'main', profile);
    database.execute('COMMIT');
  } on Object {
    database.execute('ROLLBACK');
    rethrow;
  }
  database.execute('DETACH DATABASE legacy');
}

void _requireProfile(
  sqlite.Database database,
  String schema,
  MailProfileId profile,
) {
  final rows = database.select(
    'SELECT host_id, profile_id FROM $schema.store_profile WHERE singleton = 1',
  );
  if (rows.length != 1 ||
      rows.single['host_id'] != profile.hostId ||
      rows.single['profile_id'] != profile.value) {
    throw const MailStoreStorageException(MailProblemCode.permissionDenied);
  }
}
