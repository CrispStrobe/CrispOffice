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
import 'src/native_cipher_cutover.dart';
import 'src/platform_configuration.dart';

const _currentName = 'mail.sqlite3';
const _candidateName = 'mail.sqlite3.cipher-next';
const _sidecarSuffixes = ['-wal', '-shm', '-journal'];

enum NativeMailCipherCutoverResult { promoted, alreadyEncrypted }

/// Fault injection around the single atomic replacement.
enum NativeMailCipherCutoverCheckpoint { beforeRename, afterRename }

/// Create and verify an encrypted snapshot of an existing native Mail profile.
///
/// The original files remain available. The destination is a unique directory
/// on the same filesystem and contains a closed, self-contained database.
/// The normal profile owner lock is held for the export; the returned snapshot
/// can go stale after the lock is released. Use [cutoverNativeMailStoreEncryption]
/// to make a fresh snapshot and promote it within the same owner lease.
Future<MailResult<File>> stageNativeMailStoreEncryption({
  required Directory appDirectory,
  required MailProfileId profile,
  required Uint8List encryptionKey,
}) => _runLocked(appDirectory, profile, encryptionKey, _stage);

/// Replace the closed native macOS profile with a freshly verified encrypted
/// copy. Persist [encryptionKey] in the host's vault before calling. The same
/// key can resume after an interruption on either side of the atomic rename.
/// All cooperating readers and writers use the same exclusive owner lock.
Future<MailResult<NativeMailCipherCutoverResult>>
cutoverNativeMailStoreEncryption({
  required Directory appDirectory,
  required MailProfileId profile,
  required Uint8List encryptionKey,
  void Function(NativeMailCipherCutoverCheckpoint)? faultInjector,
}) async {
  if (!Platform.isMacOS) {
    return const MailFailure(MailProblem(MailProblemCode.unsupported));
  }
  return _runLocked(
    appDirectory,
    profile,
    encryptionKey,
    (directory, source, profile, key) =>
        _cutover(directory, source, profile, key, faultInjector),
  );
}

typedef _MigrationOperation<T> =
    T Function(
      String directory,
      File source,
      MailProfileId profile,
      Uint8List key,
    );

Future<MailResult<T>> _runLocked<T>(
  Directory appDirectory,
  MailProfileId profile,
  Uint8List encryptionKey,
  _MigrationOperation<T> operation,
) async {
  if (!appDirectory.isAbsolute ||
      encryptionKey.length != nativeMailCipherKeyBytes) {
    return const MailFailure(MailProblem(MailProblemCode.invalidInput));
  }
  final key = Uint8List.fromList(encryptionKey);
  final path = appDirectory.absolute.path;
  try {
    return await Isolate.run(
      () => _withProfileOwner(path, profile, key, operation),
    );
  } on Object catch (error) {
    return MailFailure(mailStoreProblem(error));
  } finally {
    key.fillRange(0, key.length, 0);
  }
}

MailResult<T> _withProfileOwner<T>(
  String path,
  MailProfileId profile,
  Uint8List key,
  _MigrationOperation<T> operation,
) {
  sqlite.Database? owner;
  try {
    final probe = sqlite.sqlite3.openInMemory();
    try {
      requireNativeMailCipher(probe);
    } finally {
      probe.close();
    }

    final profilePath = p.join(path, 'quds_mail', mailStoreNamespace(profile));
    final legacy = File(p.join(profilePath, _currentName));
    if (FileSystemEntity.typeSync(legacy.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw const MailStoreStorageException(MailProblemCode.unavailable);
    }
    owner = sqlite.sqlite3.open(p.join(profilePath, 'owner.sqlite3'));
    owner.execute('PRAGMA busy_timeout = 0');
    try {
      owner.execute('BEGIN EXCLUSIVE');
    } on sqlite.SqliteException catch (error) {
      if (error.resultCode == 5 || error.resultCode == 6) _conflict();
      rethrow;
    }
    return MailSuccess(operation(profilePath, legacy, profile, key));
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
    owner?.close();
  }
}

File _stage(
  String directory,
  File legacy,
  MailProfileId profile,
  Uint8List key,
) {
  final staging = Directory(directory).createTempSync('mail-cipher-stage-');
  final file = File(p.join(staging.path, _currentName));
  try {
    _writeEncryptedSnapshot(file, legacy, profile, key);
    return file;
  } on Object {
    try {
      staging.deleteSync(recursive: true);
    } on FileSystemException {
      // A failed cleanup can leave an encrypted candidate only.
    }
    rethrow;
  }
}

NativeMailCipherCutoverResult _cutover(
  String directory,
  File source,
  MailProfileId profile,
  Uint8List key,
  void Function(NativeMailCipherCutoverCheckpoint)? faultInjector,
) {
  _checkSidecars(source);
  if (!_isPlaintext(source)) {
    final check = sqlite.sqlite3.open(
      source.path,
      mode: sqlite.OpenMode.readOnly,
    );
    try {
      keyNativeMailDatabase(check, key);
      _requireProfile(check, 'main', profile);
    } finally {
      check.close();
    }
    syncNativeMailProfileDirectory(directory);
    return NativeMailCipherCutoverResult.alreadyEncrypted;
  }

  _settleLegacy(source, profile);

  // A pre-rename interruption leaves the canonical source authoritative.
  // Discard the reserved candidate and export again to include later writes.
  final candidate = File(p.join(directory, _candidateName));
  _checkSidecars(candidate);
  final candidateType = FileSystemEntity.typeSync(
    candidate.path,
    followLinks: false,
  );
  if (candidateType != FileSystemEntityType.notFound &&
      (candidateType != FileSystemEntityType.file || _isPlaintext(candidate))) {
    _conflict();
  }
  for (final suffix in _sidecarSuffixes) {
    final sidecar = File('${candidate.path}$suffix');
    if (sidecar.existsSync()) sidecar.deleteSync();
  }
  if (candidateType == FileSystemEntityType.file) candidate.deleteSync();
  candidate.createSync(exclusive: true);
  _writeEncryptedSnapshot(candidate, source, profile, key);
  _checkSidecars(source, requireAbsent: true);
  _checkSidecars(candidate, requireAbsent: true);

  faultInjector?.call(NativeMailCipherCutoverCheckpoint.beforeRename);
  replaceNativeMailDatabase(
    directory,
    candidate: _candidateName,
    current: _currentName,
    afterRename: () =>
        faultInjector?.call(NativeMailCipherCutoverCheckpoint.afterRename),
  );
  return NativeMailCipherCutoverResult.promoted;
}

bool _isPlaintext(File file) {
  final input = file.openSync();
  try {
    return String.fromCharCodes(input.readSync(16)) == 'SQLite format 3\x00';
  } finally {
    input.closeSync();
  }
}

void _settleLegacy(File file, MailProfileId profile) {
  final database = sqlite.sqlite3.open(
    file.path,
    mode: sqlite.OpenMode.readWrite,
  );
  try {
    _requireProfile(database, 'main', profile);
    database.execute('PRAGMA synchronous = FULL');
    database.execute('PRAGMA fullfsync = ON');
    database.execute('PRAGMA checkpoint_fullfsync = ON');
    if (database.select('PRAGMA wal_checkpoint(TRUNCATE)').single['busy'] !=
            0 ||
        database.select('PRAGMA journal_mode = DELETE').single.values.single !=
            'delete') {
      _conflict();
    }
  } on sqlite.SqliteException catch (error) {
    if (error.resultCode == 5 || error.resultCode == 6) _conflict();
    rethrow;
  } finally {
    database.close();
  }
  _checkSidecars(file, requireAbsent: true);
}

void _checkSidecars(File file, {bool requireAbsent = false}) {
  for (final suffix in _sidecarSuffixes) {
    final type = FileSystemEntity.typeSync(
      '${file.path}$suffix',
      followLinks: false,
    );
    if (type != FileSystemEntityType.notFound &&
        (requireAbsent || type != FileSystemEntityType.file)) {
      _conflict();
    }
  }
}

Never _conflict() =>
    throw const MailStoreStorageException(MailProblemCode.conflict);

void _writeEncryptedSnapshot(
  File file,
  File legacy,
  MailProfileId profile,
  Uint8List key,
) {
  final database = sqlite.sqlite3.open(file.path, uri: true);
  try {
    keyNativeMailDatabase(database, key);
    database.execute('PRAGMA synchronous = FULL');
    if (Platform.isMacOS) database.execute('PRAGMA fullfsync = ON');
    _exportProfile(database, legacy.path, profile);
  } finally {
    database.close();
  }

  final check = sqlite.sqlite3.open(file.path, mode: sqlite.OpenMode.readOnly);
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
