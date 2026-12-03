// lib/services/secure_storage_service.dart
//
// Abstraction over platform-specific secure storage.
//
// Persistent implementations encrypt at rest or delegate to OS credential
// storage. Session-only storage deliberately keeps no durable credentials.

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'log_service.dart';
import 'credential_storage_diagnostics.dart';
import 'keychain_interaction.dart';

const _secureLog = Log('SecureStorage');

/// Abstract interface for secure key-value storage of credentials.
///
/// Persistent implementations must encrypt data at rest (or delegate to a
/// platform mechanism that does). Ephemeral implementations must override
/// [isPersistent] so migration never treats an in-memory write as durable.
abstract class SecureStorage {
  bool get isPersistent => true;

  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<bool> containsKey(String key);
  Future<void> deleteAll();

  /// Convenience: store a JSON-serialisable map.
  Future<void> writeMap(String key, Map<String, String> data) async {
    await write(key, json.encode(data));
  }

  /// Convenience: read a stored JSON map.
  Future<Map<String, String>?> readMap(String key) async {
    final raw = await read(key);
    if (raw == null) return null;
    try {
      return Map<String, String>.from(
        json.decode(raw) as Map<Object?, Object?>,
      );
    } catch (e) {
      _secureLog.warn('Failed to decode map for key "$key"', e);
      return null;
    }
  }
}

/// Native implementation backed by flutter_secure_storage.
class PlatformSecureStorage extends SecureStorage
    implements CredentialStorageIdentity {
  // flutter_secure_storage handles Keychain (macOS/iOS), Keystore (Android),
  // libsecret (Linux), DPAPI (Windows).
  //
  // Browser startup uses WebEncryptedStorage instead of this implementation.
  PlatformSecureStorage({bool dataProtectionKeychain = true})
    : _dataProtectionKeychain = dataProtectionKeychain,
      _storage = FlutterSecureStorage(
        aOptions: const AndroidOptions(encryptedSharedPreferences: true),
        iOptions: const IOSOptions(
          accessibility: KeychainAccessibility.first_unlock,
        ),
        mOptions: MacOsOptions(
          useDataProtectionKeyChain: dataProtectionKeychain,
        ),
      );

  /// Keep an explicitly selected system store usable in an ad-hoc debug build.
  /// A locked store or a denied prompt is not a missing signing entitlement.
  static Future<PlatformSecureStorage> openMacKeychain() async {
    final protected = PlatformSecureStorage();
    try {
      await protected.verifyAvailable();
      return protected;
    } on PlatformException catch (error) {
      const missingEntitlement = -34018;
      if (!kDebugMode || error.details != missingEntitlement) rethrow;
      final login = PlatformSecureStorage(dataProtectionKeychain: false);
      await login.verifyAvailable();
      return login;
    }
  }

  final bool _dataProtectionKeychain;

  final FlutterSecureStorage _storage;

  @override
  String get credentialStoreName => switch (defaultTargetPlatform) {
    TargetPlatform.macOS =>
      _dataProtectionKeychain
          ? 'macOS Data Protection Keychain'
          : 'macOS login Keychain',
    TargetPlatform.iOS => 'iOS Keychain',
    TargetPlatform.android => 'Android Keystore / encrypted preferences',
    TargetPlatform.windows => 'Windows credential storage',
    TargetPlatform.linux => 'Linux Secret Service',
    _ => 'Platform credential storage',
  };

  @override
  String get credentialStoreLocation =>
      'OS-managed store; flutter_secure_storage service. '
      'This backend does not expose a selected file path.';

  /// A unique, non-secret sentinel avoids races between app instances.
  Future<void> verifyAvailable() async {
    final random = Random.secure();
    final nonce = List.generate(
      4,
      (_) => random.nextInt(1 << 30).toRadixString(16),
    ).join();
    final key =
        '__crispcloud_keychain_probe_${DateTime.now().microsecondsSinceEpoch}_$nonce';
    if (_useQuietMacKeychain) {
      await _quietMacKeychain.invokeMethod<void>(
        'verifySystemQuietly',
        _quietMacArguments(key),
      );
      return;
    }
    Object? failure;
    StackTrace? failureStack;
    try {
      await _storage.write(key: key, value: 'ok');
      if (await _storage.read(key: key) != 'ok') {
        throw StateError(
          'Credential store probe read-back did not match its write.',
        );
      }
    } catch (error, stack) {
      failure = error;
      failureStack = stack;
    }
    try {
      await _storage.delete(key: key);
    } catch (error, stack) {
      failure ??= error;
      failureStack ??= stack;
    }
    if (failure != null) Error.throwWithStackTrace(failure, failureStack!);
  }

  static const _quietMacKeychain = MethodChannel(
    'com.crispoffice/custom_keychain',
  );

  bool get _useQuietMacKeychain =>
      defaultTargetPlatform == TargetPlatform.macOS &&
      !studioKeychainPromptsAllowed;

  Map<String, Object> _quietMacArguments(String key) => {
    'key': key,
    'dataProtection': _dataProtectionKeychain,
  };

  /// Probe the OS keychain without exposing a secret. A locked or unavailable
  /// keychain throws/returns false instead of making every later read fail.
  Future<bool> isAvailable() async {
    try {
      await verifyAvailable();
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> read(String key) => _useQuietMacKeychain
      ? _quietMacKeychain.invokeMethod<String>(
          'readSystemQuietly',
          _quietMacArguments(key),
        )
      : _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<bool> containsKey(String key) => _storage.containsKey(key: key);

  @override
  Future<void> deleteAll() => _storage.deleteAll();
}

/// Ephemeral storage for session-only mode and tests. No legacy credentials
/// may be imported or deleted on the strength of writes to this store.
class InMemorySecureStorage extends SecureStorage {
  final Map<String, String> _store = {};

  @override
  bool get isPersistent => false;

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async {
    _store[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _store.remove(key);
  }

  @override
  Future<bool> containsKey(String key) async => _store.containsKey(key);

  @override
  Future<void> deleteAll() async {
    _store.clear();
  }
}
