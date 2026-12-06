import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'studio_strings.dart';

abstract final class StudioMailPollPreferences {
  static const minutes = [0, 1, 2, 5, 10, 15, 30, 60];
  static const defaultMinutes = 5;

  static String _key(String account) => 'crispoffice.mail.pollMinutes.$account';

  static const snapshotDays = [0, 7, 30, 90];

  static String _retentionKey(String account) =>
      'crispoffice.mail.snapshotDays.$account';

  static Future<int> loadSnapshotDays(String account) async {
    final days = (await SharedPreferences.getInstance()).getInt(
      _retentionKey(account),
    );
    return snapshotDays.contains(days) ? days! : 0;
  }

  static Future<void> saveSnapshotDays(String account, int days) async {
    if (!snapshotDays.contains(days)) throw ArgumentError.value(days);
    if (!await (await SharedPreferences.getInstance()).setInt(
      _retentionKey(account),
      days,
    )) {
      throw StateError('Could not save cache retention.');
    }
  }

  static String _lastCheckKey(String account) =>
      'crispoffice.mail.lastInboxCheck.$account';

  static Future<DateTime?> loadLastInboxCheck(String account) async {
    final millis = (await SharedPreferences.getInstance()).getInt(
      _lastCheckKey(account),
    );
    return millis == null || millis < 0 || millis > 8640000000000000
        ? null
        : DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
  }

  static Future<void> saveLastInboxCheck(String account, DateTime time) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setInt(
      _lastCheckKey(account),
      time.millisecondsSinceEpoch,
    );
  }

  static Future<int> load(String account) async {
    final value = (await SharedPreferences.getInstance()).getInt(_key(account));
    return minutes.contains(value) ? value! : defaultMinutes;
  }

  static Future<void> save(String account, int value) async {
    if (!minutes.contains(value)) throw ArgumentError.value(value);
    if (!await (await SharedPreferences.getInstance()).setInt(
      _key(account),
      value,
    )) {
      throw StateError('Could not save poll interval.');
    }
  }
}

typedef StudioMailInboxCheckStatus = ({
  DateTime? lastSuccess,
  bool failed,
  DateTime? retryAt,
});

class StudioMailInboxChecks extends ValueNotifier<StudioMailInboxCheckStatus?> {
  StudioMailInboxChecks() : super(null);

  String? _account;
  int _revision = 0;
  Future<void> _pendingSave = Future<void>.value();

  Future<void> attach(String account) async {
    _account = account;
    final revision = ++_revision;
    value = null;
    // A reconnect in the same workspace may follow a check whose preference
    // write has not completed yet.
    await _pendingSave;
    if (revision != _revision) return;
    try {
      final last = await StudioMailPollPreferences.loadLastInboxCheck(account);
      if (revision != _revision || last == null || value?.lastSuccess != null) {
        return;
      }
      value = (
        lastSuccess: last,
        failed: value?.failed ?? false,
        retryAt: value?.retryAt,
      );
    } on Object {
      // A preference failure must not hold up an account connection.
    }
  }

  Future<void> succeeded({DateTime? checkedAt}) {
    final last = checkedAt ?? DateTime.now();
    value = (lastSuccess: last, failed: false, retryAt: null);
    final account = _account;
    if (account == null) return Future<void>.value();
    _pendingSave = _pendingSave.then((_) async {
      try {
        await StudioMailPollPreferences.saveLastInboxCheck(account, last);
      } on Object {
        // Keep the verified check in memory if storage is unavailable.
      }
    });
    return _pendingSave;
  }

  void failed({DateTime? retryAt}) =>
      value = (lastSuccess: value?.lastSuccess, failed: true, retryAt: retryAt);

  void detach() {
    _account = null;
    _revision++;
    value = null;
  }

  @override
  void dispose() {
    _revision++;
    super.dispose();
  }
}

String studioMailInboxCheckLabel(
  BuildContext context,
  StudioStrings strings,
  StudioMailInboxCheckStatus status,
) {
  String text(String en, String de, String ar) => switch (strings.language) {
    StudioLanguage.en => en,
    StudioLanguage.de => de,
    StudioLanguage.ar => ar,
  };
  final format = MaterialLocalizations.of(context);
  String stamp(DateTime date) {
    final local = date.toLocal();
    final time = format.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '${format.formatCompactDate(local)} $time';
  }

  return [
    if (status.failed)
      text('Inbox check failed', 'Abruf fehlgeschlagen', 'تعذّر فحص الوارد'),
    if (status.lastSuccess case final date?)
      text(
        'Last checked ${stamp(date)}',
        'Zuletzt geprüft ${stamp(date)}',
        'آخر فحص ${stamp(date)}',
      ),
    if (status.retryAt case final date? when date.isAfter(DateTime.now()))
      text(
        'Retry after ${stamp(date)}',
        'Erneuter Versuch ab ${stamp(date)}',
        'إعادة المحاولة بعد ${stamp(date)}',
      ),
  ].join(' · ');
}

String studioMailPollFailure(Object error, {String? code}) =>
    code ?? error.runtimeType.toString();

Future<void> showStudioMailPolling(
  BuildContext context, {
  required StudioStrings strings,
  required String label,
  required int interval,
  int snapshotDays = 0,
  required ValueNotifier<List<String>> activity,
  ValueListenable<StudioMailInboxCheckStatus?>? status,
  required Future<void> Function(int) save,
  Future<void> Function(int)? saveSnapshotDays,
  required Future<void> Function() poll,
}) async {
  String text(String en, String de, String ar) => switch (strings.language) {
    StudioLanguage.en => en,
    StudioLanguage.de => de,
    StudioLanguage.ar => ar,
  };
  var selected = interval;
  var retention = snapshotDays;
  var failed = false;
  var saving = false;
  final runNow = await showDialog<bool>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(
          text(
            'Mail account settings',
            'E-Mail-Kontoeinstellungen',
            'إعدادات حساب البريد',
          ),
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(label, textDirection: TextDirection.ltr),
                if (status != null)
                  ValueListenableBuilder<StudioMailInboxCheckStatus?>(
                    valueListenable: status,
                    builder: (context, value, _) => value == null
                        ? const SizedBox.shrink()
                        : Text(
                            studioMailInboxCheckLabel(context, strings, value),
                            key: const ValueKey('studio-mail-last-inbox-check'),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                  ),
                const SizedBox(height: 16),
                DropdownButtonFormField<int>(
                  key: ValueKey(('poll-interval', selected)),
                  initialValue: selected,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: text(
                      'Check Inbox for new mail',
                      'Posteingang abrufen',
                      'التحقق من الوارد',
                    ),
                  ),
                  items: [
                    for (final minutes in StudioMailPollPreferences.minutes)
                      DropdownMenuItem(
                        value: minutes,
                        child: Text(
                          minutes == 0
                              ? text('Manually', 'Manuell', 'يدويًا')
                              : text(
                                  'Every $minutes min',
                                  'Alle $minutes Min.',
                                  'كل $minutes دقيقة',
                                ),
                        ),
                      ),
                  ],
                  onChanged: saving
                      ? null
                      : (value) async {
                          if (value == null || value == selected) return;
                          final previous = selected;
                          setState(() {
                            selected = value;
                            saving = true;
                            failed = false;
                          });
                          try {
                            await save(value);
                          } on Object {
                            selected = previous;
                            failed = true;
                          } finally {
                            if (context.mounted) setState(() => saving = false);
                          }
                        },
                ),
                if (saveSnapshotDays != null) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    key: ValueKey(('snapshot-retention', retention)),
                    initialValue: retention,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: text(
                        'Keep offline folder snapshots',
                        'Offline-Ordneransichten behalten',
                        'الاحتفاظ بلقطات المجلدات دون اتصال',
                      ),
                    ),
                    items: [
                      for (final days in StudioMailPollPreferences.snapshotDays)
                        DropdownMenuItem(
                          value: days,
                          child: Text(
                            days == 0
                                ? text(
                                    'No expiry',
                                    'Ohne Ablaufdatum',
                                    'بدون انتهاء',
                                  )
                                : text(
                                    '$days days',
                                    '$days Tage',
                                    '$days يومًا',
                                  ),
                          ),
                        ),
                    ],
                    onChanged: saving
                        ? null
                        : (value) async {
                            if (value == null || value == retention) return;
                            final previous = retention;
                            setState(() {
                              retention = value;
                              saving = true;
                              failed = false;
                            });
                            try {
                              await saveSnapshotDays(value);
                            } on Object {
                              retention = previous;
                              failed = true;
                            } finally {
                              if (context.mounted) {
                                setState(() => saving = false);
                              }
                            }
                          },
                  ),
                ],
                if (failed)
                  Text(
                    text(
                      'Could not save the account setting.',
                      'Die Kontoeinstellung konnte nicht gespeichert werden.',
                      'تعذر حفظ الفاصل الزمني.',
                    ),
                  ),
                const SizedBox(height: 12),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(
                    text(
                      'Inbox activity',
                      'Posteingangsaktivität',
                      'نشاط الوارد',
                    ),
                  ),
                  children: [
                    ValueListenableBuilder(
                      valueListenable: activity,
                      builder: (context, entries, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (entries.isEmpty)
                            Text(
                              text(
                                'No activity for this account in this session.',
                                'Keine Aktivität für dieses Konto in dieser Sitzung.',
                                'لا يوجد نشاط لهذا الحساب في هذه الجلسة.',
                              ),
                            )
                          else ...[
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton.icon(
                                onPressed: () => Clipboard.setData(
                                  ClipboardData(text: entries.join('\n')),
                                ),
                                icon: const Icon(Icons.copy_outlined),
                                label: Text(
                                  text(
                                    'Copy log',
                                    'Protokoll kopieren',
                                    'نسخ السجل',
                                  ),
                                ),
                              ),
                            ),
                            SelectableText(
                              entries.reversed.join('\n'),
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.close),
          ),
          FilledButton(
            onPressed: saving ? null : () => Navigator.pop(context, true),
            child: Text(text('Check now', 'Jetzt abrufen', 'تحقق الآن')),
          ),
        ],
      ),
    ),
  );
  if (runNow == true) await poll();
}
