import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'secret_store.dart';

/// A saved connection in the format of the desktop app's account catalog.
/// Unknown fields are kept, so the app's own settings survive an edit.
final class Account {
  Account(this.record);

  factory Account.ews({
    required String server,
    required String login,
    required String password,
    String domain = '',
    String? mailbox,
    String? label,
    bool allowDeletes = false,
  }) {
    final url = server.contains('://')
        ? server
        : 'https://$server/EWS/Exchange.asmx';
    final address = mailbox == null || mailbox.isEmpty ? null : mailbox;
    return Account({
      'provider': 'ews',
      'services': [
        'tasks',
        'calendar',
        if ((address ?? login).contains('@')) 'mail',
      ],
      'label': ?label,
      'url': url,
      'login': login,
      'secret': password,
      'domain': domain,
      'ewsDeletes': false,
      'ewsCalendarDeletes': allowDeletes,
      'mailbox': ?address,
      'id': _id([url, login, domain, address]),
    });
  }

  factory Account.caldav({
    required String url,
    required String login,
    required String password,
    String profile = 'caldav',
    String? label,
  }) => Account({
    'provider': 'caldav',
    'services': ['tasks', 'calendar'],
    'label': ?label,
    'url': url,
    'login': login,
    'secret': password,
    'davProfile': profile,
    'id': _id([url, login]),
  });

  // The desktop app derives the same ID, so adding an account twice updates it.
  static String _id(List<String?> route) =>
      sha256.convert(utf8.encode(jsonEncode(route))).toString();

  final Map<String, Object?> record;

  String get id => record['id']! as String;
  String get shortId => id.length > 8 ? id.substring(0, 8) : id;
  String get provider => record['provider']! as String;
  String get url => record['url'] as String? ?? '';
  String get login => record['login'] as String? ?? '';
  String get domain => record['domain'] as String? ?? '';
  String? get mailbox => record['mailbox'] as String?;
  String? get secret => record['secret'] as String?;
  String get label =>
      record['label'] as String? ?? mailbox ?? (login.isEmpty ? id : login);
  bool get hasCalendar => provider == 'ews' || provider == 'caldav';

  Set<String> get availableServices => {
    'tasks',
    if (hasCalendar) 'calendar',
    if (provider == 'ews' && (mailbox ?? login).contains('@')) 'mail',
  };

  bool matches(String query) {
    final wanted = query.toLowerCase();
    return (wanted.length >= 6 && id.startsWith(wanted)) ||
        id == wanted ||
        label.toLowerCase() == wanted ||
        login.toLowerCase() == wanted ||
        mailbox?.toLowerCase() == wanted;
  }

  String get _servicesKey =>
      'crispoffice.account.services.${base64Url.encode(utf8.encode(jsonEncode([provider, id])))}';
}

/// Reads and edits the catalog shared with the desktop app.
final class AccountCatalog {
  AccountCatalog(this.store);

  static const key = 'crispoffice.tasks.accounts.v2';
  static const _legacyKey = 'crispoffice.tasks.account.v1';
  final SecretStore store;

  Future<({List<Account> accounts, Object? active})> load() async {
    final raw = await store.read(key);
    try {
      if (raw == null) {
        final legacy = await store.read(_legacyKey);
        if (legacy == null) return (accounts: <Account>[], active: null);
        final account = Account(jsonDecode(legacy) as Map<String, Object?>);
        return (
          accounts: [account],
          active: [account.provider, account.id] as Object?,
        );
      }
      final values = jsonDecode(raw) as Map<String, Object?>;
      final accounts = [
        for (final row in values['accounts']! as List<Object?>)
          Account(row! as Map<String, Object?>),
      ];
      for (final account in accounts) {
        (account.id, account.provider);
      }
      return (accounts: accounts, active: values['active']);
    } on Object {
      throw const CliException('The saved account catalog is damaged.');
    }
  }

  Future<Account> find(String? query) async {
    final accounts = (await load()).accounts;
    if (query == null) {
      final calendars = accounts.where((row) => row.hasCalendar).toList();
      if (calendars.length == 1) return calendars.single;
      throw CliException(
        calendars.isEmpty
            ? 'No calendar account is saved. Run "accounts add" first.'
            : 'Several accounts are saved. Choose one with --account.',
      );
    }
    final found = accounts.where((row) => row.matches(query)).toList();
    if (found.length == 1) return found.single;
    throw CliException(
      found.isEmpty
          ? 'No saved account matches "$query".'
          : 'Several accounts match "$query". Use the account ID.',
    );
  }

  /// Adds the account, or updates a saved one with the same route.
  Future<bool> save(Account account) async {
    final (:accounts, :active) = await load();
    final index = accounts.indexWhere(
      (row) => row.id == account.id && row.provider == account.provider,
    );
    if (index < 0) {
      accounts.add(account);
    } else {
      accounts[index] = Account({...accounts[index].record, ...account.record});
    }
    await _write(accounts, active ?? [account.provider, account.id], {
      account._servicesKey: null,
    });
    return index < 0;
  }

  Future<void> remove(Account account) async {
    final (:accounts, :active) = await load();
    accounts.removeWhere(
      (row) => row.id == account.id && row.provider == account.provider,
    );
    final wasActive = active is List && active.contains(account.id);
    await _write(
      accounts,
      wasActive
          ? accounts.isEmpty
                ? null
                : [accounts.first.provider, accounts.first.id]
          : active,
      {
        account._servicesKey: null,
        if (!account.hasCalendar)
          'crispoffice.tasks.refresh.${account.id}': null,
      },
    );
  }

  Future<Set<String>> services(Account account) async {
    final raw = await store.read(account._servicesKey);
    final List<Object?>? chosen = raw == null
        ? account.record['services'] as List<Object?>?
        : jsonDecode(raw) as List<Object?>;
    return {
      for (final service in account.availableServices)
        if (chosen?.contains(service) ?? service != 'mail') service,
    };
  }

  Future<void> setServices(Account account, Set<String> services) async {
    final unavailable = services.difference(account.availableServices);
    if (services.isEmpty || unavailable.isNotEmpty) {
      throw CliException(
        'Choose from: ${account.availableServices.join(', ')}.',
      );
    }
    await store.update({account._servicesKey: jsonEncode(services.toList())});
  }

  Future<void> _write(
    List<Account> accounts,
    Object? active,
    Map<String, String?> extra,
  ) => store.update({
    ...extra,
    key: jsonEncode({
      'active': active,
      'accounts': [for (final account in accounts) account.record],
    }),
  });
}
