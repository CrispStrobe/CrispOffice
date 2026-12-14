part of 'cli.dart';

/// Reads KEY=VALUE lines. Values may be quoted; "export" is accepted.
Map<String, String> parseEnvironmentFile(String source) {
  final pattern = RegExp(r'^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$');
  final values = <String, String>{};
  for (final line in const LineSplitter().convert(source)) {
    final match = pattern.firstMatch(line);
    if (match == null) continue;
    final value = match[2]!.trim();
    final quoted =
        value.length >= 2 &&
        (value[0] == '"' || value[0] == "'") &&
        value.endsWith(value[0]);
    values[match[1]!] = quoted ? value.substring(1, value.length - 1) : value;
  }
  return values;
}

const _environmentHelp =
    'File with EWS_SERVER, EWS_LOGIN, EWS_PW and optionally EWS_DOMAIN and '
    'EWS_MAIL, or with CALDAV_URL, CALDAV_LOGIN and CALDAV_PW.';

Future<Account> _accountFromFile(
  String path, {
  String? provider,
  String? label,
}) async {
  final values = parseEnvironmentFile(await File(path).readAsString());
  String need(String key) {
    final value = values[key];
    if (value == null || value.isEmpty) {
      throw CliException('$key is missing in the environment file.');
    }
    return value;
  }

  final kind =
      provider ?? (values.containsKey('EWS_SERVER') ? 'ews' : 'caldav');
  return kind == 'ews'
      ? Account.ews(
          server: need('EWS_SERVER'),
          login: need('EWS_LOGIN'),
          password: need('EWS_PW'),
          domain: values['EWS_DOMAIN'] ?? '',
          mailbox: values['EWS_MAIL'],
          label: label ?? values['EWS_MAIL'],
        )
      : Account.caldav(
          url: need('CALDAV_URL'),
          login: need('CALDAV_LOGIN'),
          password: need('CALDAV_PW'),
          label: label,
        );
}

Map<String, Object?> _accountJson(Account account, Set<String> services) => {
  'id': account.id,
  'provider': account.provider,
  'label': account.label,
  'url': account.url,
  'login': account.login,
  if (account.domain.isNotEmpty) 'domain': account.domain,
  'mailbox': ?account.mailbox,
  'services': services.toList(),
};

final class _AccountsList extends _Command {
  _AccountsList(super.context);
  @override
  final name = 'list';
  @override
  final description = 'List saved accounts. Passwords are never shown.';

  @override
  Future<void> run() async {
    final rows = [
      for (final account in (await (await context.catalog).load()).accounts)
        (account, await (await context.catalog).services(account)),
    ];
    if (asJson) {
      return context.json([
        for (final (account, services) in rows) _accountJson(account, services),
      ]);
    }
    if (rows.isEmpty) context.out.writeln('No accounts are saved.');
    for (final (account, services) in rows) {
      context.out.writeln(
        '${account.shortId}  ${account.provider}  ${account.label}  '
        '[${services.join(', ')}]',
      );
    }
  }
}

final class _AccountsAdd extends _Command {
  _AccountsAdd(super.context) {
    argParser
      ..addOption(
        'provider',
        allowed: ['ews', 'caldav', 'google', 'microsoft'],
        allowedHelp: {
          'ews': 'Exchange Server: mail, calendar and tasks',
          'caldav': 'CalDAV server: calendar and tasks',
          'google': 'Google Tasks, with a browser sign-in',
          'microsoft': 'Microsoft To Do, with a browser sign-in',
        },
      )
      ..addOption('env-file', help: _environmentHelp)
      ..addOption('url', help: 'CalDAV address, or Exchange host or EWS URL.')
      ..addOption('login')
      ..addOption('domain', help: 'Windows domain (Exchange).')
      ..addOption('mailbox', help: 'Mailbox email address (Exchange).')
      ..addOption(
        'dav-profile',
        defaultsTo: CalDavServerProfile.generic.id,
        allowed: [for (final profile in davProfiles) profile.id],
      )
      ..addOption(
        'client-id',
        help: 'OAuth client ID of a desktop app (Google, Microsoft).',
      )
      ..addOption(
        'client-secret-file',
        help: 'File with the client secret that Google issued for it.',
      )
      ..addFlag(
        'write-tasks',
        negatable: false,
        help: 'Let CrispOffice change Google or Microsoft tasks.',
      )
      ..addOption('label', help: 'Name shown in CrispOffice.')
      ..addFlag(
        'password-stdin',
        negatable: false,
        help: 'Read the password from standard input instead of a prompt.',
      )
      ..addFlag(
        'check',
        defaultsTo: true,
        help: 'Sign in before saving the account.',
      );
  }
  @override
  final name = 'add';
  @override
  final description = 'Add an account, or update its password or sign-in.';

  String _password() {
    if (argResults!.flag('password-stdin')) {
      return stdin.readLineSync(encoding: utf8) ?? '';
    }
    if (!stdin.hasTerminal) {
      usageException('Use --password-stdin or --env-file without a terminal.');
    }
    return _readHidden('Password: ');
  }

  Future<Account> _account() async {
    if (option('env-file') case final path?) {
      return _accountFromFile(
        path,
        provider: option('provider'),
        label: option('label'),
      );
    }
    final provider = required('provider');
    final url = required('url');
    final login = required('login');
    final password = _password();
    if (password.isEmpty) throw const CliException('A password is required.');
    return provider == 'ews'
        ? Account.ews(
            server: url,
            login: login,
            password: password,
            domain: option('domain') ?? '',
            mailbox: option('mailbox'),
            label: option('label'),
          )
        : Account.caldav(
            url: url,
            login: login,
            password: password,
            profile: option('dav-profile')!,
            label: option('label'),
          );
  }

  @override
  Future<void> run() async {
    final provider = option('provider');
    if (provider == 'google' || provider == 'microsoft') {
      return _addCloud(provider == 'google' ? 'google' : 'graph');
    }
    final account = await _account();
    if (argResults!.flag('check')) {
      final client = context.connect(account);
      try {
        await client.calendars();
      } finally {
        client.close();
      }
    }
    await _save(account);
  }

  Future<void> _addCloud(String provider) async {
    final secretFile = option('client-secret-file');
    final account = await (await context.catalog).cloudAccount(
      provider: provider,
      clientId: option('client-id') ?? _defaultClientId(provider),
      clientSecret: secretFile == null
          ? null
          : (await File(secretFile).readAsString()).trim(),
      writes: argResults!.flag('write-tasks'),
      label: option('label'),
    );
    final grant = await context.signIn(
      account,
      show: (uri) => context.errors.writeln(
        'Sign in with your browser. If it does not open, visit:\n$uri',
      ),
    );
    await _save(account, refreshToken: grant.refreshToken);
  }

  // Builds can contain the same registrations as the app.
  String _defaultClientId(String provider) {
    final id = provider == 'google'
        ? const String.fromEnvironment('CRISPOFFICE_GOOGLE_CLIENT_ID')
        : const String.fromEnvironment('CRISPOFFICE_MICROSOFT_CLIENT_ID');
    return id.isEmpty ? usageException('--client-id is required.') : id;
  }

  Future<void> _save(Account account, {String? refreshToken}) async {
    final catalog = await context.catalog;
    final added = await catalog.save(account, refreshToken: refreshToken);
    if (asJson) {
      return context.json({
        'added': added,
        ..._accountJson(
          account,
          await (await context.catalog).services(account),
        ),
      });
    }
    context.out.writeln(
      '${added ? 'Added' : 'Updated'} ${account.label} (${account.shortId}).',
    );
  }
}

final class _AccountsTest extends _Command {
  _AccountsTest(super.context) {
    argParser.addOption('env-file', help: _environmentHelp);
  }
  @override
  final name = 'test';
  @override
  final description =
      'Sign in and count calendars or task lists without changing anything.';
  @override
  String get invocation => 'crispoffice accounts test [account]';

  @override
  Future<void> run() async {
    final path = option('env-file');
    final account = path != null
        ? await _accountFromFile(path)
        : await (await context.catalog).find(argResults!.rest.firstOrNull);
    if (!account.hasCalendar) return _testCloud(account);
    final client = context.connect(account);
    try {
      final count = (await client.calendars()).length;
      if (asJson) return context.json({'ok': true, 'calendars': count});
      context.out.writeln('Signed in. $count calendars found.');
    } finally {
      client.close();
    }
  }
}

extension on _AccountsTest {
  Future<void> _testCloud(Account account) async {
    final catalog = await context.catalog;
    final token = await catalog.refreshToken(account);
    if (token == null) {
      throw const CliException(
        'The sign-in is missing. Add the account again.',
      );
    }
    final grant = await context.signIn(
      account,
      refreshToken: token,
      show: (_) {},
    );
    // A service may replace the token whenever it is used.
    if (grant.refreshToken != token) {
      await catalog.setRefreshToken(account, grant.refreshToken);
    }
    if (asJson) return context.json({'ok': true, 'taskLists': grant.lists});
    context.out.writeln('Signed in. ${grant.lists} task lists found.');
  }
}

final class _AccountsServices extends _Command {
  _AccountsServices(super.context) {
    argParser.addMultiOption('use', allowed: ['mail', 'tasks', 'calendar']);
  }
  @override
  final name = 'services';
  @override
  final description = 'Show or choose what an account is used for.';
  @override
  String get invocation =>
      'crispoffice accounts services <account> [--use calendar,tasks]';

  @override
  Future<void> run() async {
    final account = await (await context.catalog).find(onlyArgument);
    final wanted = argResults!.multiOption('use').toSet();
    if (wanted.isNotEmpty) {
      await (await context.catalog).setServices(account, wanted);
    }
    final services = await (await context.catalog).services(account);
    if (asJson) return context.json(services.toList());
    context.out.writeln(services.join(', '));
  }
}

final class _AccountsTags extends _Command {
  _AccountsTags(super.context) {
    argParser
      ..addMultiOption(
        'add',
        valueHelp: 'TAG=EXTRA',
        help: 'Give new events that have TAG the tag EXTRA as well.',
      )
      ..addMultiOption(
        'remove',
        valueHelp: 'TAG',
        help: 'Delete the rules for TAG.',
      );
  }
  @override
  final name = 'tags';
  @override
  final description =
      'Show or change which tags this account adds to new events. '
      'The rules stay on this computer.';
  @override
  String get invocation =>
      'crispoffice accounts tags <account> [--add TAG=EXTRA] [--remove TAG]';

  @override
  Future<void> run() async {
    final catalog = await context.catalog;
    final account = await catalog.find(onlyArgument);
    if (!account.hasCalendar) {
      throw const CliException('This account has no calendar.');
    }
    final rules = await catalog.tagRules(account);
    final added = argResults!.multiOption('add');
    final removed = argResults!.multiOption('remove');
    for (final tag in removed) {
      if (rules.remove(tag) == null) {
        throw CliException('There is no rule for "$tag".');
      }
    }
    for (final rule in added) {
      final parts = [for (final part in rule.split('=')) part.trim()];
      if (parts.length != 2 || parts.contains('')) {
        usageException('"$rule" is not a rule of the form TAG=EXTRA.');
      }
      (rules[parts.first] ??= {}).add(parts.last);
    }
    if (added.isNotEmpty || removed.isNotEmpty) {
      await catalog.setTagRules(account, rules);
    }
    if (asJson) {
      return context.json({
        for (final MapEntry(:key, :value) in rules.entries) key: value.toList(),
      });
    }
    for (final MapEntry(:key, :value) in rules.entries) {
      context.out.writeln('$key: ${value.join(', ')}');
    }
  }
}

final class _AccountsRemove extends _Command {
  _AccountsRemove(super.context) {
    argParser.addFlag('yes', abbr: 'y', negatable: false);
  }
  @override
  final name = 'remove';
  @override
  final description = 'Remove a saved account and its password.';
  @override
  String get invocation => 'crispoffice accounts remove <account> --yes';

  @override
  Future<void> run() async {
    final account = await (await context.catalog).find(onlyArgument);
    if (!argResults!.flag('yes')) {
      throw CliException('Add --yes to remove ${account.label}.');
    }
    await (await context.catalog).remove(account);
    if (asJson) return context.json({'removed': account.id});
    context.out.writeln('Removed ${account.label}.');
  }
}
