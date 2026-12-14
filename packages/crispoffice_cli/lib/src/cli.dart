import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:quds_tasks_caldav/quds_tasks_caldav.dart';

import 'accounts.dart';
import 'calendar_client.dart';
import 'holidays.dart';
import 'secret_store.dart';

part 'cli_accounts.dart';
part 'cli_calendar.dart';

/// Runs one command. Returns 0 on success, 1 on failure, 64 on wrong usage.
Future<int> runCrispOffice(
  List<String> arguments, {
  StringSink? output,
  StringSink? errors,
  SecretStore Function()? openStore,
  CalendarClient Function(Account) connect = openCalendarClient,
  DateTime Function() now = DateTime.now,
}) async {
  final context = _Context(
    output ?? stdout,
    openStore ?? _defaultStore,
    connect,
    now,
  );
  final runner =
      CommandRunner<void>(
          'crispoffice',
          'Manage CrispOffice accounts and calendars.',
        )
        ..addCommand(
          _Group('accounts', 'List, add, check, and remove accounts.', [
            _AccountsList(context),
            _AccountsAdd(context),
            _AccountsTest(context),
            _AccountsServices(context),
            _AccountsRemove(context),
          ]),
        )
        ..addCommand(
          _Group('calendar', 'Read and change calendar events.', [
            _Calendars(context),
            _EventsList(context),
            _EventsAdd(context),
            _EventsEdit(context),
            _EventsDelete(context),
            _EventsImport(context),
            _EventsExport(context),
            _Holidays(context),
          ]),
        );
  runner.argParser.addFlag(
    'json',
    negatable: false,
    help: 'Print machine-readable JSON.',
  );
  final sink = errors ?? stderr;
  try {
    await runner.run(arguments);
    return 0;
  } on UsageException catch (error) {
    sink.writeln(error);
    return 64;
  } on CliException catch (error) {
    sink.writeln('crispoffice: $error');
    return 1;
  } on FileSystemException catch (error) {
    sink.writeln('crispoffice: ${error.message}: ${error.path}');
    return 1;
  }
}

SecretStore _defaultStore() {
  if (Platform.isWindows) return WindowsSecretStore.forCurrentUser();
  throw const CliException(
    'Saved accounts are available on Windows only. '
    'Use --env-file to pass an account for one command.',
  );
}

final class _Context {
  _Context(this.out, this.openStore, this.connect, this.now);
  final StringSink out;
  final SecretStore Function() openStore;
  final CalendarClient Function(Account) connect;
  final DateTime Function() now;

  late final catalog = AccountCatalog(openStore());

  void json(Object? value) =>
      out.writeln(const JsonEncoder.withIndent('  ').convert(value));
}

final class _Group extends Command<void> {
  _Group(this.name, this.description, List<Command<void>> commands) {
    commands.forEach(addSubcommand);
  }
  @override
  final String name;
  @override
  final String description;
}

abstract class _Command extends Command<void> {
  _Command(this.context);
  final _Context context;

  bool get asJson => globalResults!.flag('json');

  String? option(String name) => argResults!.option(name);

  String required(String name) {
    final value = option(name);
    if (value == null || value.trim().isEmpty) {
      usageException('--$name is required.');
    }
    return value;
  }

  String get onlyArgument {
    final rest = argResults!.rest;
    if (rest.length != 1) usageException('Expected exactly one argument.');
    return rest.single;
  }
}
