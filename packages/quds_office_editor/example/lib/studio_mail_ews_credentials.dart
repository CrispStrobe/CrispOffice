import 'dart:convert';
import 'dart:math';

import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_transport/quds_mail_transport.dart';

import 'credentials/secure_storage_service.dart';
import 'credentials/utils/async_lock.dart';
import 'studio_credential_storage.dart';
import 'studio_mail_draft_store.dart';

/// Exact-route password access for Mail-created EWS accounts. The backend
/// owns both the secret and its revision. The local mailbox directory keeps
/// only its existing route and account identity.
final class StudioMailEwsCredentials {
  const StudioMailEwsCredentials(this.manager);

  final StudioCredentialStorage manager;
  static final _operations = AsyncLock();
  static final _random = Random.secure();

  Future<StudioMailEwsCredentialSnapshot> open(
    StudioMailDraftAccount identity,
    MailEwsAuthentication authentication, {
    bool forRemoval = false,
  }) async {
    if (identity.provider != MailProviderKind.ews ||
        Uri.parse(identity.endpoint).scheme != 'https' ||
        authentication == MailEwsAuthentication.bearer) {
      throw const FormatException('Invalid saved Exchange route.');
    }
    await manager.loadSelection();
    final revision = manager.revision;
    final storage = await manager.storage;
    final key =
        'crispoffice.mail.ews.v1.${identity.account.value}.${authentication.name}';
    return _operations.synchronized(() async {
      final raw = await storage.read(key);
      if (revision != manager.revision) {
        throw StateError('The selected credential store changed.');
      }
      return StudioMailEwsCredentialSnapshot._(
        manager,
        storage,
        revision,
        key,
        raw,
        forRemoval ? null : _decode(key, raw),
      );
    });
  }

  static bool validPassword(String value) =>
      value.isNotEmpty &&
      value.length <= const MailEwsLimits().maxCredentialBytes &&
      !value.contains(RegExp(r'[\x00-\x1f\x7f]')) &&
      utf8.encode(value).length <= const MailEwsLimits().maxCredentialBytes;

  static String? _decode(String key, String? raw) {
    if (raw == null) return null;
    if (raw.length <= 128 * 1024) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, Object?> &&
            decoded['v'] == 1 &&
            decoded['route'] == key &&
            decoded['revision'] is String &&
            decoded.containsKey('password')) {
          final password = decoded['password'];
          if (password == null ||
              password is String && validPassword(password)) {
            return password as String?;
          }
        }
      } on FormatException {
        // Report a fixed error without attaching the credential payload.
      }
    }
    throw const FormatException('Invalid saved Exchange credential.');
  }

  static String _record(String key, String? password) => jsonEncode({
    'v': 1,
    'route': key,
    'revision': base64Url.encode(
      List.generate(16, (_) => _random.nextInt(256)),
    ),
    'password': password,
  });
}

/// Binds a read and any later verified write to one backend, account and
/// authentication method. A later Forget or replacement invalidates it.
final class StudioMailEwsCredentialSnapshot {
  const StudioMailEwsCredentialSnapshot._(
    this._manager,
    this._storage,
    this._revision,
    this._key,
    this._raw,
    this.password,
  );

  final StudioCredentialStorage _manager;
  final SecureStorage _storage;
  final int _revision;
  final String _key;
  final String? _raw;
  final String? password;

  bool get isCurrent => _revision == _manager.revision;

  Future<void> checkCurrent() =>
      StudioMailEwsCredentials._operations.synchronized(() async {
        final current = await _storage.read(_key);
        if (!isCurrent || current != _raw) {
          throw StateError('The saved Exchange sign-in changed.');
        }
      });

  Future<void> save(String password, {required bool Function() isCurrent}) {
    if (!StudioMailEwsCredentials.validPassword(password)) {
      throw const FormatException('Invalid Exchange password.');
    }
    return _replace(password, isCurrent);
  }

  Future<void> forget({required bool Function() isCurrent}) =>
      _replace(null, isCurrent);

  Future<void> _replace(
    String? password,
    bool Function() active,
  ) => _manager.withSelectionRevision(
    _revision,
    () => StudioMailEwsCredentials._operations.synchronized(() async {
      final current = await _storage.read(_key);
      if (!active() || current != _raw) {
        throw StateError('The saved Exchange sign-in changed.');
      }
      // Keep only a non-secret revision when forgetting so an older pending
      // sign-in cannot restore the password, even if its first read was empty.
      final next = StudioMailEwsCredentials._record(_key, password);
      await _storage.write(_key, next);
      final observed = await _storage.read(_key);
      if (observed != next) {
        throw StateError('Could not confirm the Exchange credential change.');
      }
    }),
  );
}
