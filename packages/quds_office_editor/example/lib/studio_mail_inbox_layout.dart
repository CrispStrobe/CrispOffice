import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'credentials/utils/async_lock.dart';

/// The tab strip stores fingerprints from the local account directory. Each
/// fingerprint must be resolved against that directory before it can prefill
/// an account. There is no session or sign-in material in this preference.
final class StudioMailInboxLayout {
  StudioMailInboxLayout({
    required Iterable<String> primary,
    required Iterable<String> additional,
    this.active,
  }) : primary = List.unmodifiable(primary),
       additional = List.unmodifiable(additional);

  static const maxAccounts = 100;
  static final _fingerprint = RegExp(r'^[a-f0-9]{64}$');

  final List<String> primary;
  final List<String> additional;
  final String? active;

  factory StudioMailInboxLayout.decode(String encoded) {
    if (encoded.length > 7000) throw const FormatException('Inbox layout size');
    final decoded = jsonDecode(encoded);
    if (decoded case {
      'primary': final List primary,
      'additional': final List additional,
      'active': final String? active,
    }) {
      final ids = [...primary, ...additional];
      if (primary.length <= 4 &&
          ids.length <= maxAccounts &&
          ids.toSet().length == ids.length &&
          ids.every((id) => id is String && _fingerprint.hasMatch(id)) &&
          (active == null || ids.contains(active))) {
        return StudioMailInboxLayout(
          primary: primary.cast<String>(),
          additional: additional.cast<String>(),
          active: active,
        );
      }
    }
    throw const FormatException('Invalid inbox layout');
  }

  String encode() => jsonEncode({
    'primary': primary,
    'additional': additional,
    'active': active,
  });
}

final class StudioMailInboxLayoutStore {
  static const preferenceKey = 'studio.mail.inbox-layout.v1';
  static final instance = StudioMailInboxLayoutStore();
  final _operations = AsyncLock();

  Future<StudioMailInboxLayout?> load() => _operations.synchronized(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final value = prefs.getString(preferenceKey);
    return value == null ? null : StudioMailInboxLayout.decode(value);
  });

  Future<void> save(StudioMailInboxLayout layout) =>
      _operations.synchronized(() async {
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.setString(preferenceKey, layout.encode())) {
          throw StateError('Could not write inbox layout');
        }
      });
}
