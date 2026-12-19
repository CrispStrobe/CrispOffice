import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_tasks_core/quds_tasks_core.dart';

import '../ews/calendar.dart';
import '../ews/contacts.dart';
import '../ews/tasks.dart';
import 'client.dart';
import 'mail.dart';
import 'wbxml.dart';

final class ActiveSyncCalendarReader implements EwsCalendarReader {
  const ActiveSyncCalendarReader(this.account, this.transport);
  final TaskAccountId account;
  final EasTransport transport;

  @override
  Future<TaskResult<List<EwsCalendar>>> calendars(MailOperationLease lease) =>
      _tasksResult(
        () => transport.run(
          lease,
          (session) async => [
            for (final folder in await session.folders())
              if (folder.type == 8 || folder.type == 13)
                EwsCalendar(
                  id: TaskListId(folder.id, account: account),
                  name: folder.name,
                ),
          ],
        ),
      );

  @override
  Future<TaskResult<List<EwsCalendarEvent>>> agenda(
    TaskListId calendar, {
    required DateTime start,
    required DateTime end,
    required MailOperationLease lease,
  }) => _tasksResult(() {
    if (calendar.account != account || !end.isAfter(start)) {
      throw const EasException(MailProblemCode.invalidInput);
    }
    return transport.run(lease, (session) async {
      // The server can bound the history sent to the client. A 28-day month
      // is conservative so the filter always covers the requested start date.
      final now = DateTime.now();
      final filter = switch (now.difference(start).inDays) {
        < 14 => 4,
        < 28 => 5,
        < 84 => 6,
        < 168 => 7,
        _ => null,
      };
      final items = await session.snapshot(calendar.value, filterType: filter);
      return [
        for (final item in items.entries)
          ?_event(item.key, item.value, start, end),
      ]..sort((first, second) => first.start.compareTo(second.start));
    });
  });

  EwsCalendarEvent? _event(
    String id,
    EasElement data,
    DateTime from,
    DateTime to,
  ) {
    final allDay = data.text(0x406) == '1';
    final start = _calendarDate(data.text(0x427), allDay: allDay);
    final end = _calendarDate(data.text(0x412), allDay: allDay);
    if (start == null || end == null || end.isBefore(start)) {
      throw const EasException(MailProblemCode.providerFailure);
    }
    // ActiveSync 16.1 all-day dates float in the viewer's time zone.
    final visibleStart = allDay ? _localMidnight(start) : start;
    final visibleEnd = allDay ? _localMidnight(end) : end;
    if (!visibleStart.isBefore(to) || !visibleEnd.isAfter(from)) return null;
    return EwsCalendarEvent(
      id: id,
      title: data.text(0x426) ?? '',
      start: start,
      end: end,
      location: data.child(0x1120)?.text(0x1110) ?? data.text(0x417),
      description: data.child(0x110a)?.text(0x110b),
      allDayStart: allDay ? start : null,
      allDayEnd: allDay ? end : null,
      isRecurring: data.child(0x41b) != null,
      isMeeting: (int.tryParse(data.text(0x418) ?? '') ?? 0) != 0,
    );
  }
}

final class ActiveSyncContacts implements EwsContactProvider {
  const ActiveSyncContacts(this.transport);
  final EasTransport transport;
  @override
  MailAccountId get account => transport.configuration.account;

  static const _fields = {
    EwsContactField.fileAs: 0x11e,
    EwsContactField.givenName: 0x11f,
    EwsContactField.surname: 0x129,
    EwsContactField.company: 0x119,
    EwsContactField.email1: 0x11b,
    EwsContactField.email2: 0x11c,
    EwsContactField.email3: 0x11d,
    EwsContactField.businessPhone: 0x113,
    EwsContactField.homePhone: 0x127,
    EwsContactField.mobilePhone: 0x12b,
    EwsContactField.jobTitle: 0x128,
  };

  @override
  Future<MailResult<List<EwsContact>>> contacts(MailOperationLease lease) =>
      easMailResult(
        () => transport.run(lease, (session) async {
          final folders = await session.folders();
          final directory = <EwsContact>[];
          for (final folder in folders.where(
            (f) => f.type == 9 || f.type == 14,
          )) {
            final items = await session.snapshot(folder.id);
            for (final item in items.entries) {
              directory.add(
                EwsContact(
                  id: item.key,
                  fields: {
                    for (final field in _fields.entries)
                      field.key: ?item.value.text(field.value),
                  },
                ),
              );
            }
          }
          return directory;
        }),
      );

  @override
  Future<MailResult<List<EwsContact>>> searchDirectory(
    String query,
    MailOperationLease lease,
  ) async => easUnsupported();

  @override
  Future<MailResult<EwsContact>> createContact(
    Map<EwsContactField, String> fields,
    MailOperationLease lease,
  ) async => easUnsupported();

  @override
  Future<MailResult<EwsContact>> updateContact(
    EwsContact observed,
    Map<EwsContactField, String> fields,
    MailOperationLease lease,
  ) async => easUnsupported();

  @override
  Future<MailResult<MailUnit>> deleteContact(
    EwsContact observed,
    MailOperationLease lease,
  ) async => easUnsupported();
}

final class ActiveSyncTasks implements EwsTaskProvider {
  const ActiveSyncTasks(this.account, this.transport);
  final TaskAccountId account;
  final EasTransport transport;

  TaskList _list(EasFolder folder) => TaskList(
    id: TaskListId(folder.id, account: account),
    name: folder.name,
    readOnly: true,
  );

  @override
  Future<TaskResult<List<TaskList>>> taskLists(MailOperationLease lease) =>
      _tasksResult(
        () => transport.run(
          lease,
          (session) async => [
            for (final folder in await session.folders())
              if (folder.type == 7 || folder.type == 15) _list(folder),
          ],
        ),
      );

  @override
  Future<TaskResult<TaskList>> defaultTaskList(MailOperationLease lease) =>
      _tasksResult(
        () => transport.run(lease, (session) async {
          final folder = (await session.folders())
              .where((f) => f.type == 7)
              .firstOrNull;
          if (folder == null) {
            throw const EasException(MailProblemCode.unavailable);
          }
          return _list(folder);
        }),
      );

  @override
  Future<TaskResult<TaskSyncPage>> pullTasks(
    TaskListId list, {
    String? cursor,
    required MailOperationLease lease,
  }) => _tasksResult(() {
    if (list.account != account) {
      throw const EasException(MailProblemCode.invalidInput);
    }
    return transport.run(lease, (session) async {
      EasPage page;
      var reset = false;
      try {
        page = await session.sync(list.value, cursor, 100);
      } on EasException catch (error) {
        if (cursor == null || error.code != MailProblemCode.conflict) rethrow;
        reset = true;
        page = await session.sync(list.value, null, 100);
      }
      final changes = {for (final entry in page.changes) entry.id: entry.data};
      return TaskSyncPage(
        list: list,
        upserts: [
          for (final entry in changes.entries)
            if (entry.value case final data?)
              _task(TaskId(entry.key, list: list), data),
        ],
        tombstones: [
          for (final entry in changes.entries)
            if (entry.value == null) TaskId(entry.key, list: list),
        ],
        nextCursor: page.more ? page.key : null,
        checkpoint: page.more ? null : page.key,
        resetRequired: reset,
      );
    });
  });

  RemoteTask _task(TaskId id, EasElement data) {
    final notes = data.child(0x110a)?.text(0x110b);
    return RemoteTask(
      id: id,
      fields: TaskFields(
        title: data.text(0x920) ?? '',
        notes: notes == null ? null : TaskText(notes),
        status: data.text(0x90a) == '1'
            ? TaskStatus.completed
            : TaskStatus.notStarted,
        priority: switch (data.text(0x90e)) {
          '0' => TaskPriority.low,
          '2' => TaskPriority.high,
          _ => TaskPriority.normal,
        },
        start: _taskDate(data.text(0x91f)),
        due: _taskDate(data.text(0x90d)),
        completedAt: _taskDate(data.text(0x90b)),
      ),
    );
  }

  @override
  Future<TaskResult<RemoteTask?>> readTask(
    TaskId id,
    MailOperationLease lease,
  ) async => _taskUnsupported();

  @override
  Future<TaskResult<RemoteTask>> createTask(
    TaskListId list,
    TaskFields fields, {
    required String operationId,
    required MailOperationLease lease,
  }) async => _taskUnsupported();

  @override
  Future<TaskResult<RemoteTask>> updateTask(
    TaskId id,
    TaskPatch patch, {
    required String revision,
    required MailOperationLease lease,
  }) async => _taskUnsupported();

  @override
  Future<TaskResult<TaskUnit>> deleteTask(
    TaskId id, {
    required String revision,
    required MailOperationLease lease,
  }) async => _taskUnsupported();
}

DateTime? _date(String? value) => DateTime.tryParse(value ?? '')?.toUtc();

DateTime? _calendarDate(String? value, {required bool allDay}) {
  if (!allDay || value == null) return _date(value);
  final day = RegExp(r'^\d{8}$').hasMatch(value)
      ? _date('${value}T000000Z')
      : _date(value);
  return day == null ? null : DateTime.utc(day.year, day.month, day.day);
}

DateTime _localMidnight(DateTime day) => DateTime(day.year, day.month, day.day);

TaskDateTime? _taskDate(String? value) {
  final time = _date(value);
  if (time == null) return null;
  final iso = time.toIso8601String();
  return TaskDateTime(iso.substring(0, iso.length - 1), timeZone: 'UTC');
}

TaskResult<T> _taskUnsupported<T>() => const TaskFailure(
  TaskProblem(TaskProblemCode.unsupported, mutationMayHaveOccurred: false),
);

Future<TaskResult<T>> _tasksResult<T>(Future<T> Function() action) async {
  final result = await easMailResult(action);
  return switch (result) {
    MailSuccess(:final value) => TaskSuccess(value),
    MailFailure(:final problem) => TaskFailure(
      TaskProblem(switch (problem.code) {
        MailProblemCode.authenticationRequired =>
          TaskProblemCode.authenticationRequired,
        MailProblemCode.permissionDenied => TaskProblemCode.permissionDenied,
        MailProblemCode.invalidInput => TaskProblemCode.invalidInput,
        MailProblemCode.cancelled => TaskProblemCode.cancelled,
        MailProblemCode.staleOperation => TaskProblemCode.staleOperation,
        MailProblemCode.conflict => TaskProblemCode.conflict,
        MailProblemCode.quotaExceeded => TaskProblemCode.quotaExceeded,
        _ => TaskProblemCode.providerFailure,
      }),
    ),
  };
}
