import 'dart:async';

import 'package:flutter/material.dart';
import 'package:quds_mail_core/quds_mail_core.dart';

import 'credentials/secure_storage_macos_keychain.dart';

import 'studio_credential_storage.dart';
import 'studio_credential_vault_unlock.dart';
import 'studio_mail_account_navigation.dart';
import 'studio_mail_local_accounts.dart';
import 'studio_organizer_exchange.dart';
import 'studio_productivity_accounts.dart';
import 'studio_strings.dart';

Future<void> showStudioConnections(
  BuildContext context, {
  StudioLanguage language = StudioLanguage.en,
}) => showDialog<void>(
  context: context,
  builder: (_) => _ConnectionsDialog(language),
);

class _ConnectionsDialog extends StatefulWidget {
  const _ConnectionsDialog(this.language);
  final StudioLanguage language;

  @override
  State<_ConnectionsDialog> createState() => _ConnectionsDialogState();
}

class _ConnectionsDialogState extends State<_ConnectionsDialog> {
  final _storage = StudioCredentialStorage.instance;
  late var _accounts = _load();
  bool _saving = false;
  String? _error;

  final _defaults = <StudioProductivityService, String?>{};
  bool _savedAccountsUnavailable = false;

  Future<List<StudioProductivityAccount>> _load() async {
    final revision = _storage.revision;
    final directory = <StudioMailAccountNavigationTarget>[];
    try {
      final native = await NativeStudioMailLocalAccountStore.instance.load();
      directory.addAll(
        StudioMailAccountNavigationTarget.targetsFromRecords(native),
      );
    } on Object {
      // The vault-backed account catalog can still be available.
    }
    final local = {for (final target in directory) target.record.id: target};
    var saved = <StudioProductivityAccount>[];
    _savedAccountsUnavailable = false;
    try {
      saved = await withoutStudioKeychainPrompt(() async {
        final vault = await _storage.storage;
        final groups = await loadStudioProductivityAccounts(vault);
        return [for (final group in groups) ...group.connections];
      });
    } on Object {
      _savedAccountsUnavailable = true;
    }
    final defaults = {
      for (final service in StudioProductivityService.values)
        service: await studioOrganizerDefault(service),
    };
    if (_storage.revision != revision) {
      throw StateError('Credential storage changed.');
    }
    _defaults
      ..clear()
      ..addAll(defaults);
    final represented = {
      for (final account in saved)
        if (account.mailId != null) account.mailId,
    };
    return [
      for (final row in local.values)
        if (!represented.contains(row.record.id))
          (
            label: row.choiceLabel,
            id: row.provider == MailProviderKind.ews
                ? StudioOrganizerExchangeRoute.taskIdFor(row.identity)
                : null,
            mailId: row.record.id,
            protocol: row.providerLabel(StudioStrings(widget.language)),
            services: {
              StudioProductivityService.mail,
              if (row.provider == MailProviderKind.ews) ...[
                StudioProductivityService.calendar,
                StudioProductivityService.tasks,
              ],
            },
            available: const <StudioProductivityService>{},
          ),
      for (final account in saved)
        if (account.id != null ||
            !local.values.any(
              (row) =>
                  row.provider == MailProviderKind.imap &&
                  row.identity.sender == account.label,
            ))
          account,
    ];
  }

  String? _preferenceId(
    StudioProductivityAccount row,
    StudioProductivityService service,
  ) => service == StudioProductivityService.mail
      ? row.mailId
      : row.id == null
      ? null
      : studioOrganizerTaskPreference(row.id!);

  Future<void> _toggleDefault(
    StudioProductivityAccount row,
    StudioProductivityService service,
  ) async {
    final id = _preferenceId(row, service);
    if (id == null) return;
    final next = _defaults[service] == id ? null : id;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await setStudioOrganizerDefault(service, next);
      if (mounted) setState(() => _defaults[service] = next);
    } on Object {
      if (mounted) {
        setState(() => _error = 'The default account could not be saved.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _name(StudioProductivityService service) {
    final strings = StudioStrings(widget.language);
    return switch (service) {
      StudioProductivityService.mail => strings.mail,
      StudioProductivityService.tasks => strings.productivity('Tasks'),
      StudioProductivityService.calendar => switch (widget.language) {
        StudioLanguage.en => 'Calendar',
        StudioLanguage.de => 'Kalender',
        StudioLanguage.ar => 'التقويم',
      },
    };
  }

  Future<void> _edit(StudioProductivityAccount row) async {
    final id = row.id;
    if (_saving || id == null) return;
    final revision = _storage.revision;
    final selected = {...row.services};
    final request = await showDialog<Set<StudioProductivityService>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(row.label),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final service in row.available)
                CheckboxListTile(
                  title: Text(_name(service)),
                  value: selected.contains(service),
                  onChanged: (use) => update(() {
                    if (use == true) {
                      selected.add(service);
                    } else {
                      selected.remove(service);
                    }
                  }),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                StudioStrings(widget.language).productivity('Cancel'),
              ),
            ),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(context, selected),
              child: Text(StudioStrings(widget.language).save),
            ),
          ],
        ),
      ),
    );
    if (request == null || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final vault = await _storage.storage;
      if (revision != _storage.revision) {
        throw StateError('Credential storage changed.');
      }
      await saveStudioAccountServices(vault, id, request);
      if (mounted) {
        final accounts = _load();
        setState(() {
          _accounts = accounts;
        });
      }
    } on Object {
      if (mounted) {
        setState(() => _error = 'The service settings could not be saved.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _unlockSavedAccounts() async {
    if (_saving || _storage.mode != StudioCredentialMode.encryptedVault) return;
    final strings = StudioStrings(widget.language);
    setState(() => _saving = true);
    try {
      final unlocked = await unlockStudioCredentialVault(
        context,
        manager: _storage,
        strings: strings,
      );
      if (!mounted || unlocked == StudioVaultUnlockOutcome.cancelled) return;
      final accounts = _load();
      setState(() => _accounts = accounts);
      studioProductivityAccountChanges.value++;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      StudioStrings(widget.language).productivity('Account settings'),
    ),
    content: SizedBox(
      width: 460,
      child: FutureBuilder<List<StudioProductivityAccount>>(
        future: _accounts,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Text('Saved connections could not be read.');
          }
          final rows = snapshot.data;
          if (rows == null) return const LinearProgressIndicator();

          return ListView(
            shrinkWrap: true,
            children: [
              if (_error case final error?) Text(error),
              if (_savedAccountsUnavailable)
                ListTile(
                  dense: true,
                  title: const Text(
                    'Saved sign-ins are locked or unavailable.',
                  ),
                  trailing:
                      _storage.mode == StudioCredentialMode.encryptedVault &&
                          !_storage.vaultUnlocked
                      ? IconButton(
                          key: const ValueKey('studio-account-settings-unlock'),
                          tooltip: StudioStrings(
                            widget.language,
                          ).productivity('Unlock saved accounts'),
                          onPressed: _saving ? null : _unlockSavedAccounts,
                          icon: const Icon(Icons.lock_open_outlined),
                        )
                      : null,
                ),
              if (rows.isEmpty && !_savedAccountsUnavailable)
                const ListTile(
                  dense: true,
                  title: Text('No accounts configured.'),
                ),
              for (final row in rows)
                ListTile(
                  dense: true,
                  title: Text(row.label),
                  subtitle: Text(
                    [
                      row.protocol,
                      ...StudioProductivityService.values
                          .where(row.services.contains)
                          .map(_name),
                    ].join(' · '),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (row.available.isNotEmpty)
                        IconButton(
                          tooltip: 'Edit services',
                          onPressed: _saving ? null : () => _edit(row),
                          icon: const Icon(Icons.settings_outlined),
                        ),
                      if (row.services.any(
                        (service) => _preferenceId(row, service) != null,
                      ))
                        PopupMenuButton<StudioProductivityService>(
                          tooltip: StudioStrings(
                            widget.language,
                          ).productivity('Default account'),
                          enabled: !_saving,
                          icon: Icon(
                            row.services.any(
                                  (service) =>
                                      _defaults[service] != null &&
                                      _defaults[service] ==
                                          _preferenceId(row, service),
                                )
                                ? Icons.star
                                : Icons.star_border,
                          ),
                          onSelected: (service) =>
                              unawaited(_toggleDefault(row, service)),
                          itemBuilder: (_) => [
                            for (final service in row.services)
                              if (_preferenceId(row, service) case final id?)
                                CheckedPopupMenuItem(
                                  value: service,
                                  checked: _defaults[service] == id,
                                  child: Text(_name(service)),
                                ),
                          ],
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: Text(StudioStrings(widget.language).close),
      ),
    ],
  );
}
