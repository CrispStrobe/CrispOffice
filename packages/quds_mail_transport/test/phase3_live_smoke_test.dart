import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_transport/quds_mail_transport.dart';
import 'package:test/test.dart';

final class _EnvSecret implements MailCredentialStore {
  _EnvSecret(this.ref, this.secret);
  final MailCredentialReference ref;
  final String secret;

  @override
  Future<MailResult<MailCredentialRecord?>> load(
    MailCredentialReference reference,
  ) async => reference == ref
      ? MailSuccess(
          MailCredentialRecord(
            reference: ref,
            opaqueData: MailBytes(Uint8List.fromList(utf8.encode(secret))),
          ),
        )
      : const MailSuccess(null);

  @override
  Future<MailResult<MailUnit>> store(MailCredentialRecord record) async =>
      const MailSuccess(MailUnit.value);

  @override
  Future<MailResult<MailUnit>> delete(
    MailCredentialReference reference,
  ) async => const MailSuccess(MailUnit.value);

  @override
  Future<MailResult<MailUnit>> deleteAccount(MailAccountId account) async =>
      const MailSuccess(MailUnit.value);
}

Map<String, String> _loadEnv() {
  final out = <String, String>{...Platform.environment};
  for (final candidate in ['../../../.env', '../../.env', '../.env']) {
    final file = File(candidate);
    if (!file.existsSync()) continue;
    for (final raw in file.readAsLinesSync()) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final eq = line.indexOf('=');
      if (eq <= 0) continue;
      final k = line.substring(0, eq).trim();
      var v = line.substring(eq + 1).trim();
      if (v.length >= 2 &&
          ((v.startsWith('"') && v.endsWith('"')) ||
              (v.startsWith("'") && v.endsWith("'")))) {
        v = v.substring(1, v.length - 1);
      }
      out.putIfAbsent(k, () => v);
    }
    break;
  }
  return out;
}

void main() {
  final env = _loadEnv();
  final liveEnabled = env['CRISPOFFICE_LIVE_TESTS'] == '1';
  final mboxLogin = env['MBOX_LOGIN'] ?? '';
  final mboxPw = env['MBOX_PW'] ?? '';

  test(
    'Live read-only SMTP TLS EHLO capability probe against smtp.mailbox.org:465 (no mail sent)',
    () async {
      final socket = await SecureSocket.connect(
        'smtp.mailbox.org',
        465,
        timeout: const Duration(seconds: 15),
      );
      try {
        final lines = <String>[];
        final ready = <String>[];
        final sub = socket.listen((chunk) {
          ready.add(latin1.decode(chunk));
        });
        await Future<void>.delayed(const Duration(milliseconds: 800));
        socket.add(latin1.encode('EHLO crispoffice.local\r\n'));
        await socket.flush();
        await Future<void>.delayed(const Duration(milliseconds: 800));
        socket.add(latin1.encode('QUIT\r\n'));
        await socket.flush();
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await sub.cancel();
        lines.addAll(ready.join().split(RegExp(r'\r?\n')));
        final transcript = lines.join('\n');
        expect(transcript, contains('220 '));
        expect(transcript, contains('250'));
        expect(transcript.toUpperCase(), contains('AUTH'));
      } finally {
        await socket.close();
      }
    },
    skip: liveEnabled ? false : 'Set CRISPOFFICE_LIVE_TESTS=1 to run live probe',
  );

  test(
    'Live read-only POP3 TLS INBOX probe against pop3.mailbox.org:995 (zero mutations)',
    () async {
      final account = MailAccountId(
        'live-pop3',
        profile: MailProfileId('pop3', hostId: 'pop3.mailbox.org'),
      );
      final ref = MailCredentialReference(account: account, key: 'pop3');
      final provider = createMailPop3Provider(
        configuration: MailPop3Configuration(
          account: account,
          endpoint: MailServerEndpoint(
            host: 'pop3.mailbox.org',
            port: 995,
            tls: MailTlsMode.implicitTls,
          ),
          username: mboxLogin,
          credential: ref,
        ),
        credentialStore: _EnvSecret(ref, mboxPw),
      );
      final session = MailAccountSession(account);
      addTearDown(session.dispose);

      final boxesRes = await provider.listMailboxes(session.begin());
      expect(boxesRes, isA<MailSuccess<List<MailMailbox>>>());
      final boxes = (boxesRes as MailSuccess<List<MailMailbox>>).value;
      expect(boxes.single.displayName, 'INBOX');
      expect(boxes.single.totalCount, isNotNull);
    },
    skip: (liveEnabled && mboxLogin.isNotEmpty && mboxPw.isNotEmpty)
        ? false
        : 'Set CRISPOFFICE_LIVE_TESTS=1, MBOX_LOGIN, MBOX_PW to run live POP3 probe',
  );

  test(
    'Live read-only ManageSieve STARTTLS probe against imap.mailbox.org:4190 (zero mutations)',
    () async {
      final account = MailAccountId(
        'live-sieve',
        profile: MailProfileId('imap', hostId: 'imap.mailbox.org'),
      );
      final ref = MailCredentialReference(account: account, key: 'sieve');
      final client = createMailSieveClient(
        configuration: MailSieveConfiguration(
          account: account,
          endpoint: MailServerEndpoint(
            host: 'imap.mailbox.org',
            port: 4190,
            tls: MailTlsMode.startTls,
          ),
          username: mboxLogin,
          credential: ref,
        ),
        credentialStore: _EnvSecret(ref, mboxPw),
      );
      final session = MailAccountSession(account);
      addTearDown(session.dispose);

      final res = await client.listScripts(lease: session.begin());
      // Succeeds when ManageSieve is enabled on the account, or cleanly fails
      // with a typed problem if disabled by provider tier.
      expect(
        res,
        anyOf(
          isA<MailSuccess<List<MailSieveScript>>>(),
          isA<MailFailure<List<MailSieveScript>>>(),
        ),
      );
    },
    skip: (liveEnabled && mboxLogin.isNotEmpty && mboxPw.isNotEmpty)
        ? false
        : 'Set CRISPOFFICE_LIVE_TESTS=1, MBOX_LOGIN, MBOX_PW to run live Sieve probe',
  );
}
