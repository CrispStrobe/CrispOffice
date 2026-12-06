import 'package:flutter/services.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_store/quds_mail_store_native.dart'
    show nativeMailCipherKeyBytes;

/// A separate, app-private key from the macOS Data Protection Keychain.
/// Account credential preferences do not change this backend.
final class StudioMailCacheKeychain {
  const StudioMailCacheKeychain();

  static const _channel = MethodChannel('com.crispoffice/mail_cache_keychain');

  Future<MailResult<Uint8List?>> load(
    String accountFingerprint, {
    required bool createIfMissing,
  }) async {
    try {
      final key = await _channel.invokeMethod<Uint8List>('load', {
        'profile': accountFingerprint,
        'createIfMissing': createIfMissing,
      });
      if (key != null && key.length != nativeMailCipherKeyBytes) {
        key.fillRange(0, key.length, 0);
        return const MailFailure(MailProblem(MailProblemCode.storageFailure));
      }
      return MailSuccess(key);
    } on MissingPluginException {
      return const MailFailure(MailProblem(MailProblemCode.unsupported));
    } on PlatformException {
      return const MailFailure(MailProblem(MailProblemCode.permissionDenied));
    } on Object {
      return const MailFailure(MailProblem(MailProblemCode.storageFailure));
    }
  }
}
