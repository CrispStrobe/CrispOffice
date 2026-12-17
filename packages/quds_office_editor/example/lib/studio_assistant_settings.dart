import 'dart:convert';

import 'package:crispoffice_credentials/crispoffice_credentials.dart';
import 'package:crypto/crypto.dart';

import 'studio_assistant_credentials_web.dart'
    if (dart.library.io) 'studio_assistant_credentials_io.dart'
    as credentials_platform;
import 'studio_assistant_providers.dart';
import 'studio_settings.dart';

export 'studio_assistant_providers.dart';

/// Assistant preferences and API keys have separate storage paths.
///
/// Preferences use the existing Studio settings backend. Keys use the user's
/// selected credential store on native platforms and memory on the web. The
/// complete normalized API root is part of each key's identity; changing a
/// provider, host, port, or project path never reuses a saved credential.
class StudioAssistantSettingsStore {
  StudioAssistantSettingsStore({
    StudioSettingsBackend? settingsBackend,
    Future<SecureStorage> Function()? credentials,
  }) : _settingsBackend =
           settingsBackend ??
           createDefaultStudioSettingsBackend(name: 'assistant-settings'),
       _credentialBackend = credentials;

  final StudioSettingsBackend _settingsBackend;
  final Future<SecureStorage> Function()? _credentialBackend;

  // Serialize writes across dialog instances. A later Forget must not be
  // undone by an earlier asynchronous keychain write finishing afterwards.
  static final _credentialOperations = AsyncLock();
  static final _settingsOperations = AsyncLock();
  static const _maxSettingsLength = 16 * 1024;

  Future<AssistantSettings>
  load() => _settingsOperations.synchronized(() async {
    try {
      final raw = await _settingsBackend.read();
      if (raw == null) return const AssistantSettings();
      if (raw.length > _maxSettingsLength) throw const FormatException();
      final Object? value = jsonDecode(raw);
      if (value is! Map<String, Object?>) throw const FormatException();
      return AssistantSettings.fromJson(value);
    } on Object {
      // Do not quarantine a malformed record: unknown fields might contain
      // secrets. Leave it untouched until the user explicitly saves settings.
      throw const AssistantException(
        AssistantErrorCode.storage,
        'The saved assistant settings could not be read. Open Settings to configure them again.',
      );
    }
  });

  /// Save only the known, non-secret fields. Blank models are permitted while
  /// configuring a connection; generation validates that a model was chosen.
  Future<void> save(AssistantSettings settings) {
    settings.validate(requireModel: false);
    final snapshot = jsonEncode(settings.toJson());
    return _settingsOperations.synchronized(() async {
      try {
        await _settingsBackend.write(snapshot);
      } on Object {
        throw const AssistantException(
          AssistantErrorCode.storage,
          'The assistant settings could not be saved. Check access to application storage and try again.',
        );
      }
    });
  }

  Future<String?> loadApiKey(AssistantSettings settings) {
    final key = _credentialKey(settings);
    return _withCredentials((storage) => storage.read(key));
  }

  static const _searchKey = 'crispoffice.assistant.search.tavily.v1';

  Future<String?> loadSearchKey() =>
      _withCredentials((storage) => storage.read(_searchKey));

  /// A disabled search setting never opens the credential store. Surface a
  /// missing key instead of quietly advertising fewer tools than the user
  /// enabled in settings.
  Future<String?> loadEnabledSearchKey(AssistantSettings settings) async {
    if (!settings.webSearch) return null;
    final key = await loadSearchKey();
    if (key == null || key.isEmpty) {
      throw const AssistantException(
        AssistantErrorCode.configuration,
        'Web search is enabled. Add a Tavily API key in Assistant settings.',
      );
    }
    return key;
  }

  Future<void> saveSearchKey(String apiKey) {
    final value = validateAssistantApiKey(
      const AssistantSettings(useApiKey: true),
      apiKey,
    );
    return _withCredentials((storage) async {
      await storage.write(_searchKey, value);
      if (await storage.read(_searchKey) != value) {
        throw const AssistantException(
          AssistantErrorCode.storage,
          'The credential store did not confirm the search key.',
        );
      }
    });
  }

  /// A blank key explicitly forgets the key for this endpoint only. Other
  /// provider credentials and mail/calendar credentials remain untouched.
  Future<void> saveApiKey(AssistantSettings settings, String apiKey) {
    final key = _credentialKey(settings);
    if (apiKey.trim().isEmpty) return forgetApiKey(settings);
    // Saving a key is an explicit credential operation even if the caller
    // currently uses the endpoint without authentication. Network requests
    // still require the separate usesApiKey preference before attaching it.
    final value = validateAssistantApiKey(
      settings.copyWith(useApiKey: true),
      apiKey,
    );
    return _withCredentials((storage) async {
      await storage.write(key, value);
      if (await storage.read(key) != value) {
        throw const AssistantException(
          AssistantErrorCode.storage,
          'The credential store did not confirm the saved API key. Try again after checking Credential storage.',
        );
      }
    });
  }

  Future<void> forgetApiKey(AssistantSettings settings) {
    final key = _credentialKey(settings);
    return _withCredentials((storage) async {
      await storage.delete(key);
      if (await storage.containsKey(key)) {
        throw const AssistantException(
          AssistantErrorCode.storage,
          'The credential store did not confirm removal of the API key. Check Credential storage and try again.',
        );
      }
    });
  }

  /// Whether this operation's selected store actually persists credentials.
  /// Never infer durability merely because a write to memory succeeded.
  Future<bool> credentialsArePersistent() =>
      _withCredentials((storage) async => storage.isPersistent);

  Future<T> _withCredentials<T>(
    Future<T> Function(SecureStorage storage) operation,
  ) => _credentialOperations.synchronized(() async {
    try {
      final credentials = _credentialBackend;
      if (credentials != null) return await operation(await credentials());
      return await credentials_platform.withAssistantCredentialStorage(
        operation,
      );
    } on AssistantException {
      rethrow;
    } on Object {
      throw const AssistantException(
        AssistantErrorCode.storage,
        'The selected credential store is locked or unavailable. Open Credential storage to unlock or select it, then try again.',
      );
    }
  });
}

String _credentialKey(AssistantSettings settings) {
  settings.validate(requireModel: false);
  final identity = jsonEncode([
    settings.provider.id,
    settings.effectiveBaseUri.toString(),
  ]);
  return 'crispoffice.assistant.key.v1.${sha256.convert(utf8.encode(identity))}';
}
