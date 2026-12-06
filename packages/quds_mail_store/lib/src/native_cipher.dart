import 'dart:io';
import 'dart:typed_data';

import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'errors.dart';

const nativeMailCipherKeyBytes = 32;

void requireNativeMailCipher(sqlite.Database database) {
  final versions = database.select('PRAGMA cipher_version');
  if (versions.length != 1 ||
      !(versions.single.values.single as String).startsWith('4.')) {
    throw const MailStoreStorageException(MailProblemCode.unsupported);
  }
  final options = database.select('PRAGMA compile_options');
  if (!options.any((row) => row.values.single == 'ENABLE_FTS5')) {
    throw const MailStoreStorageException(MailProblemCode.unsupported);
  }
}

void requireNativeMailCipherCapability() {
  final probe = sqlite.sqlite3.openInMemory();
  try {
    requireNativeMailCipher(probe);
  } finally {
    probe.close();
  }
}

bool nativeMailDatabaseHasPlaintextHeader(File file) {
  final input = file.openSync();
  try {
    return String.fromCharCodes(input.readSync(16)) == 'SQLite format 3\x00';
  } finally {
    input.closeSync();
  }
}

/// Key a fresh connection before any schema read. SQLite PRAGMA syntax cannot
/// bind the key, so construct the statement only here and never relay its
/// exception or SQL to the host or across the Drift isolate boundary.
void keyNativeMailDatabase(sqlite.Database database, Uint8List key) {
  try {
    requireNativeMailCipher(database);
    final hex = key
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    database.execute('PRAGMA key = "x\'$hex\'"');
    database.execute('PRAGMA cipher_compatibility = 4');
    database.execute('PRAGMA cipher_plaintext_header_size = 0');
    database.execute('PRAGMA temp_store = MEMORY');
    if (database.select('PRAGMA temp_store').single.values.single != 2) {
      throw const MailStoreStorageException(MailProblemCode.unsupported);
    }
    database.select('SELECT count(*) FROM sqlite_schema');
  } on sqlite.SqliteException catch (error) {
    if (error.resultCode == 26) {
      throw const MailStoreStorageException(MailProblemCode.permissionDenied);
    }
    throw MailStoreStorageException(mailStoreProblem(error).code);
  }
}
