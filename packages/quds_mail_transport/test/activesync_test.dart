@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_transport/src/activesync/client.dart';
import 'package:quds_mail_transport/src/activesync/organizer.dart';
import 'package:quds_mail_transport/src/activesync/wbxml.dart';
import 'package:quds_mail_transport/src/ews/configuration.dart';
import 'package:quds_tasks_core/quds_tasks_core.dart';
import 'package:test/test.dart';

import 'support/tls_server.dart';

final _account = MailAccountId(
  'exchange',
  profile: MailProfileId('activesync-test', hostId: 'office.test'),
);

final class _Vault implements MailCredentialStore {
  @override
  Future<MailResult<MailCredentialRecord?>> load(
    MailCredentialReference reference,
  ) async => MailSuccess(
    MailCredentialRecord(
      reference: reference,
      opaqueData: MailBytes(
        Uint8List.fromList(utf8.encode('fixture-password')),
      ),
    ),
  );

  @override
  Future<MailResult<MailUnit>> store(MailCredentialRecord record) =>
      throw UnsupportedError('Fixture is read-only');

  @override
  Future<MailResult<MailUnit>> delete(MailCredentialReference reference) =>
      throw UnsupportedError('Fixture is read-only');

  @override
  Future<MailResult<MailUnit>> deleteAccount(MailAccountId account) =>
      throw UnsupportedError('Fixture is read-only');
}

void main() {
  for (final compliance in <bool?>[null, false, true]) {
    final requiresDeviceLock = compliance != null;
    final canEnroll = compliance != false;
    test(
      switch (compliance) {
        false => 'stops before acknowledgement if Windows cannot verify lock',
        true =>
          'enrolls and rechecks the verified device lock on each operation',
        null => 'acknowledges a permissive policy and uses the permanent key',
      },
      () async {
        final server = await HttpServer.bindSecure(
          InternetAddress.loopbackIPv4,
          0,
          localTlsServerContext(),
        );
        addTearDown(() => server.close(force: true));
        final calls = <(String?, String?, String?)>[];
        server.listen((request) async {
          final bytes = await request.fold(
            BytesBuilder(),
            (buffer, chunk) => buffer..add(chunk),
          );
          final body = decodeEas(bytes.takeBytes(), maxDepth: 16, maxNodes: 64);
          final command = request.uri.queryParameters['Cmd'];
          final key = request.headers.value('X-MS-PolicyKey');
          final policy = body.child(0xe06)?.child(0xe07);
          final proposedKey = policy?.text(0xe09);
          calls.add((command, key, policy?.text(0xe0b)));
          final EasElement response;
          if (command == 'FolderSync' && key == '0') {
            response = EasElement(0x716, [EasElement.value(0x70c, '142')]);
          } else if (command == 'Provision') {
            response = EasElement(0xe05, [
              EasElement.value(0xe0b, '1'),
              EasElement(0xe06, [
                EasElement(0xe07, [
                  EasElement.value(0xe08, EasSession.policyType),
                  EasElement.value(0xe0b, '1'),
                  EasElement.value(0xe09, proposedKey == '17' ? '42' : '17'),
                  if (proposedKey == null)
                    EasElement(0xe0a, [
                      EasElement(0xe0d, [
                        EasElement.value(0xe0e, '0'),
                        if (requiresDeviceLock) EasElement.value(0xe15, '900'),
                      ]),
                    ]),
                ]),
              ]),
            ]);
          } else if (command == 'Sync') {
            final collection = body.child(0x1c)?.child(0x0f);
            final initial = collection?.text(0x0b) == '0';
            response = EasElement(0x05, [
              EasElement(0x1c, [
                EasElement(0x0f, [
                  EasElement.value(0x0e, '1'),
                  EasElement.value(0x0b, initial ? 'first' : 'next'),
                  EasElement.value(0x12, 'cal-1'),
                  if (!initial)
                    EasElement(0x16, [
                      EasElement(0x07, [
                        EasElement.value(0x0d, 'event-1'),
                        EasElement(0x1d, [
                          EasElement.value(0x406, '1'),
                          EasElement.value(0x427, '20261219'),
                          EasElement.value(0x412, '20261220'),
                          EasElement.value(0x426, 'All-day event'),
                        ]),
                      ]),
                    ]),
                ]),
              ]),
            ]);
          } else {
            response = EasElement(0x716, [
              EasElement.value(0x70c, '1'),
              EasElement(0x70e, [
                EasElement(0x70f, [
                  EasElement.value(0x707, 'Inbox'),
                  EasElement.value(0x708, 'mail-1'),
                  EasElement.value(0x70a, '2'),
                ]),
              ]),
            ]);
          }
          request.response.headers.contentType = ContentType(
            'application',
            'vnd.ms-sync.wbxml',
          );
          request.response.add(encodeEas(response));
          await request.response.close();
        });
        final verifiedTimeouts = <Duration>[];
        final transport = EasTransport(
          MailEwsConfiguration(
            account: _account,
            endpoint: Uri.parse(
              'https://127.0.0.1:${server.port}/Microsoft-Server-ActiveSync',
            ),
            username: 'fixture-user',
            credential: MailCredentialReference(account: _account, key: 'test'),
            verifyActiveSyncInactivityLock: (timeout) async {
              verifiedTimeouts.add(timeout);
              return compliance == true;
            },
          ),
          _Vault(),
          const MailEwsLimits(operationTimeout: Duration(seconds: 5)),
        );
        final clients = [
          for (var index = 0; index < (canEnroll ? 2 : 1); index++)
            HttpClient(context: localTlsTrustContext()),
        ].iterator;
        final session = MailAccountSession(_account);
        final organizerAccount = TaskAccountId('exchange', provider: 'ews');
        final request = HttpOverrides.runZoned(
          () async {
            final folders = await transport.run(
              session.begin(),
              (connection) => connection.folders(),
            );
            expect(folders, [(id: 'mail-1', name: 'Inbox', type: 2)]);
            final reader = ActiveSyncCalendarReader(
              organizerAccount,
              transport,
            );
            final result = await reader.agenda(
              TaskListId('cal-1', account: organizerAccount),
              start: DateTime(2026, 12, 19),
              end: DateTime(2026, 12, 20),
              lease: session.begin(),
            );
            expect(result, isA<TaskSuccess<Object>>());
            if (result case TaskSuccess(:final value)) {
              expect(value.single.allDayStart, DateTime.utc(2026, 12, 19));
              expect(value.single.allDayEnd, DateTime.utc(2026, 12, 20));
            }
          },
          createHttpClient: (_) {
            expect(clients.moveNext(), isTrue);
            return clients.current;
          },
        );
        if (!canEnroll) {
          await expectLater(
            request,
            throwsA(
              isA<EasException>()
                  .having(
                    (error) => error.code,
                    'code',
                    MailProblemCode.permissionDenied,
                  )
                  .having(
                    (error) => error.requiredDeviceInactivityLock,
                    'requiredDeviceInactivityLock',
                    const Duration(seconds: 900),
                  ),
            ),
          );
        } else {
          await request;
        }
        expect(calls, [
          ('FolderSync', '0', null),
          ('Provision', '0', null),
          if (canEnroll) ...[
            ('Provision', '0', '1'),
            ('FolderSync', '42', null),
            ('Sync', '42', null),
            ('Sync', '42', null),
          ],
        ]);
        expect(verifiedTimeouts, [
          if (requiresDeviceLock) const Duration(seconds: 900),
          if (compliance == true) const Duration(seconds: 900),
        ]);
      },
    );
  }
}
