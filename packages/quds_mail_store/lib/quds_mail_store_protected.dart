/// Host opt-in for native Mail stores backed by a durable key.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:quds_mail_core/quds_mail_core.dart';

import 'quds_mail_store_cipher_migration.dart';
import 'quds_mail_store_native.dart';
import 'src/native_cipher.dart';
import 'src/platform_configuration.dart';

/// Return a private copy of the account's existing key. It is wiped by the
/// caller after opening. When creation is allowed, persist the new key and
/// read it back before returning it. Implement atomic create-if-absent.
typedef NativeMailStoreKeyProvider =
    Future<MailResult<Uint8List?>> Function({required bool createIfMissing});

/// Open a native macOS profile using a verified key from the host's vault.
/// For plaintext profiles, promote a fresh encrypted copy using the normal
/// owner lock before opening. If the canonical file has no SQLite header, an
/// existing key is required. Any failure propagates without a plaintext open.
Future<MailResult<SqliteMailRepository>> openProtectedNativeMailStore({
  required Directory appDirectory,
  required MailProfileId profile,
  required NativeMailStoreKeyProvider keyProvider,
  bool existingOnly = false,
  MailStoreLimits limits = const MailStoreLimits(),
  DateTime Function()? clock,
  MailStoreFaultInjector? faultInjector,
}) async {
  if (!Platform.isMacOS) {
    return const MailFailure(MailProblem(MailProblemCode.unsupported));
  }
  if (!appDirectory.isAbsolute || !limits.isValid) {
    return const MailFailure(MailProblem(MailProblemCode.invalidInput));
  }

  Uint8List? key;
  try {
    // Refuse to create credentials on a build that cannot encrypt the store.
    requireNativeMailCipherCapability();
    final file = File(
      p.join(
        nativeMailProfileDirectory(appDirectory.path, profile),
        nativeMailDatabaseName,
      ),
    );
    final type = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (type != FileSystemEntityType.file &&
        type != FileSystemEntityType.notFound) {
      return const MailFailure(MailProblem(MailProblemCode.permissionDenied));
    }
    final exists = type == FileSystemEntityType.file;
    final plaintext = exists && nativeMailDatabaseHasPlaintextHeader(file);
    if (existingOnly && (!exists || plaintext)) {
      return const MailFailure(MailProblem(MailProblemCode.unavailable));
    }
    final saved = await keyProvider(createIfMissing: !exists || plaintext);
    if (saved case MailFailure(:final problem)) return MailFailure(problem);
    key = (saved as MailSuccess<Uint8List?>).value;
    if (key == null || key.length != nativeMailCipherKeyBytes) {
      return const MailFailure(MailProblem(MailProblemCode.permissionDenied));
    }
    if (plaintext) {
      final migrated = await cutoverNativeMailStoreEncryption(
        appDirectory: appDirectory,
        profile: profile,
        encryptionKey: key,
      );
      if (migrated case MailFailure(:final problem)) {
        return MailFailure(problem);
      }
    }
    return await openNativeMailStore(
      appDirectory: appDirectory,
      profile: profile,
      encryptionKey: key,
      existingOnly: existingOnly,
      limits: limits,
      clock: clock,
      faultInjector: faultInjector,
    );
  } on Object catch (error) {
    return MailFailure(mailStoreProblem(error));
  } finally {
    key?.fillRange(0, key.length, 0);
  }
}
