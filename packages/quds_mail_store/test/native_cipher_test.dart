@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_store/quds_mail_store_cipher_migration.dart';
import 'package:quds_mail_store/quds_mail_store_native.dart';
import 'package:quds_mail_store/quds_mail_store_protected.dart';
import 'package:quds_mail_store/src/platform_configuration.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

final _profile = MailProfileId('cipher-fixture', hostId: 'office-test');
final _account = MailAccountId('account', profile: _profile);
final _inbox = MailMailboxId('inbox', account: _account);
final _key = Uint8List.fromList(List.generate(32, (index) => index + 10));
const _subject = 'confidentialsubjectmarker';
const _body = 'confidentialbodymarker';
const _attachmentText = 'confidentialattachmentmarker';
const _attachmentOcr = 'confidentialattachmentocrmarker';
const _draftText = 'confidentialdraftmarker';
const _wire = 'From: me@example.invalid\r\n\r\nconfidentialwiremarker';

T _value<T>(MailResult<T> result) {
  expect(
    result,
    isA<MailSuccess<T>>(),
    reason: switch (result) {
      MailFailure(:final problem) => problem.code.name,
      _ => null,
    },
  );
  return (result as MailSuccess<T>).value;
}

void _problem<T>(MailResult<T> result, MailProblemCode expected) {
  expect(result, isA<MailFailure<T>>());
  expect((result as MailFailure<T>).problem.code, expected);
}

MailBytes _bytes(String value) => MailBytes(utf8.encode(value));

String _databasePath(Directory appDirectory) => p.join(
  appDirectory.path,
  'quds_mail',
  mailStoreNamespace(_profile),
  'mail.sqlite3',
);

Future<void> _populate(SqliteMailRepository store) async {
  _value(
    await store.createAccount(
      MailStoreAccount(
        id: _account,
        provider: MailProviderKind.ews,
        displayName: 'Synthetic account',
      ),
    ),
  );
  final header = MailHeaderRecord(
    id: MailMessageId('message'),
    remote: MailOpaqueIdentity(
      account: _account,
      provider: MailProviderKind.ews,
      value: 'server-message',
    ),
    envelope: MailEnvelope(subject: _subject),
  );
  final session = MailAccountSession(_account);
  final lease = session.begin();
  final raw = _bytes('Subject: $_subject\r\n\r\n$_body');
  final image = MailBytes(Uint8List.fromList([1, 2, 3]));
  _value(
    await store.saveMailboxView(
      MailMailbox(id: _inbox, displayName: 'Inbox'),
      [header],
      expectedRevision: null,
      hasMore: false,
      lease: lease,
    ),
  );
  _value(
    await store.cacheMessage(
      _account,
      header.id,
      MailMessage(
        raw: raw,
        envelope: header.envelope,
        body: const MailBody(plainText: _body),
        localId: header.id,
        remoteIdentity: header.remote,
        attachments: [
          MailAttachment(
            partPath: '2',
            mediaType: 'text/plain',
            displayName: 'invoice.txt',
            content: _bytes(_attachmentText),
          ),
          MailAttachment(
            partPath: '3',
            mediaType: 'image/png',
            displayName: 'scan.png',
            content: image,
          ),
        ],
      ),
      lease: lease,
    ),
  );
  _value(await store.setAttachmentOcrEnabled(_account, true));
  _value(
    await store.saveCachedAttachmentOcr(
      _account,
      header.id,
      rawHash: raw.sha256,
      attachmentHash: image.sha256,
      extractorVersion: 1,
      text: _attachmentOcr,
    ),
  );
  session.dispose();
  _value(
    await store.saveDraft(
      MailDraft(
        id: 'draft',
        account: _account,
        revision: 0,
        envelope: MailEnvelope(),
        body: const MailBody(plainText: _draftText),
      ),
      expectedRevision: null,
    ),
  );
  _value(
    await store.saveOutbox(
      MailOutboxEntry.queued(
        id: 'queued',
        prepared: MailPreparedMessage(
          account: _account,
          draftId: 'outgoing-draft',
          draftRevision: 0,
          wire: _bytes(_wire),
          envelope: MailTransportEnvelope(
            sender: 'me@example.invalid',
            recipients: ['you@example.invalid'],
          ),
        ),
        now: DateTime.utc(2026, 12, 1),
      ),
      expectedState: null,
      expectedAttemptId: null,
    ),
  );
}

Future<void> _checkContents(SqliteMailRepository store) async {
  final view = _value(await store.loadMailboxView(_inbox))!;
  expect(view.headers.single.envelope.subject, _subject);
  final message = _value(
    await store.loadCachedMessage(_account, view.headers.single.id),
  )!;
  expect(utf8.decode(message.raw.bytes), 'Subject: $_subject\r\n\r\n$_body');
  expect(message.body.plainText, _body);
  expect(utf8.decode(message.attachments.first.content.bytes), _attachmentText);
  expect(_value(await store.search(_account, _body)), hasLength(1));
  final matches = _value(
    await store.searchCachedHeaders(_account, 'attachment:$_attachmentText'),
  );
  expect(matches.hits, hasLength(1));
  expect(
    _value(
      await store.searchCachedHeaders(_account, 'attachment:$_attachmentOcr'),
    ).hits,
    hasLength(1),
  );
  expect(
    _value(await store.loadDraft(_account, 'draft'))!.body.plainText,
    _draftText,
  );
  final entries = _value(await store.recoverOutbox(_account));
  expect(utf8.decode(entries.single.prepared.wire.bytes), _wire);
}

void _expectEncrypted(File file) {
  final data = latin1.decode(file.readAsBytesSync());
  expect(data.startsWith('SQLite format 3'), isFalse);
  for (final marker in [
    _subject,
    _body,
    _attachmentText,
    _attachmentOcr,
    _draftText,
    _wire,
  ]) {
    expect(data.contains(marker), isFalse);
  }
}

void main() {
  final probe = sqlite.sqlite3.openInMemory();
  final hasCipher = probe.select('PRAGMA cipher_version').isNotEmpty;
  probe.close();
  final required = Platform.environment['CRISP_MAIL_REQUIRE_SQLCIPHER'] == '1';
  test(
    'qualification runner loads SQLCipher',
    () => expect(hasCipher, isTrue),
    skip: !required,
  );

  late Directory directory;
  setUp(
    () async =>
        directory = await Directory.systemTemp.createTemp('mail-cipher-test-'),
  );
  tearDown(() async => directory.delete(recursive: true));

  test('rejects malformed keys before creating a profile', () async {
    _problem(
      await openNativeMailStore(
        appDirectory: directory,
        profile: _profile,
        encryptionKey: Uint8List(31),
      ),
      MailProblemCode.invalidInput,
    );
    expect(directory.listSync(), isEmpty);
  });

  test('stock SQLite rejects encryption before creating any files', () async {
    _problem(
      await openNativeMailStore(
        appDirectory: directory,
        profile: _profile,
        encryptionKey: _key,
      ),
      MailProblemCode.unsupported,
    );
    _problem(
      await stageNativeMailStoreEncryption(
        appDirectory: directory,
        profile: _profile,
        encryptionKey: _key,
      ),
      MailProblemCode.unsupported,
    );
    expect(directory.listSync(), isEmpty);
  }, skip: hasCipher);

  test(
    'keyed repository persists full data and rejects wrong and missing keys',
    () async {
      final store = _value(
        await openNativeMailStore(
          appDirectory: directory,
          profile: _profile,
          encryptionKey: _key,
        ),
      );
      final file = File(_databasePath(directory));
      try {
        await _populate(store);
        final wal = File('${file.path}-wal');
        expect(wal.lengthSync(), greaterThan(32));
        expect(latin1.decode(wal.readAsBytesSync()), isNot(contains(_body)));
        expect(
          latin1.decode(wal.readAsBytesSync()),
          isNot(contains(_attachmentText)),
        );
        expect(
          latin1.decode(wal.readAsBytesSync()),
          isNot(contains(_attachmentOcr)),
        );
      } finally {
        await store.close();
      }
      _expectEncrypted(file);
      _problem(
        await openNativeMailStore(
          appDirectory: directory,
          profile: _profile,
          encryptionKey: Uint8List(32),
        ),
        MailProblemCode.permissionDenied,
      );
      expect(
        await openNativeMailStore(appDirectory: directory, profile: _profile),
        isA<MailFailure<SqliteMailRepository>>(),
      );
      final reopened = _value(
        await openNativeMailStore(
          appDirectory: directory,
          profile: _profile,
          encryptionKey: _key,
        ),
      );
      try {
        await _checkContents(reopened);
      } finally {
        await reopened.close();
      }
    },
    skip: !hasCipher,
  );

  test(
    'stages the real schema without changing the source and honors its owner',
    () async {
      final source = _value(
        await openNativeMailStore(appDirectory: directory, profile: _profile),
      );
      try {
        await _populate(source);
        _problem(
          await stageNativeMailStoreEncryption(
            appDirectory: directory,
            profile: _profile,
            encryptionKey: _key,
          ),
          MailProblemCode.conflict,
        );
      } finally {
        await source.close();
      }
      final original = File(_databasePath(directory));
      final before = original.readAsBytesSync();
      _problem(
        await openNativeMailStore(
          appDirectory: directory,
          profile: _profile,
          encryptionKey: _key,
        ),
        MailProblemCode.permissionDenied,
      );
      final staged = _value(
        await stageNativeMailStoreEncryption(
          appDirectory: directory,
          profile: _profile,
          encryptionKey: _key,
        ),
      );
      expect(original.readAsBytesSync(), before);
      expect(staged.parent.listSync().map((entry) => p.basename(entry.path)), [
        'mail.sqlite3',
      ]);
      _expectEncrypted(staged);

      final destination = Directory(p.join(directory.path, 'restored'));
      final moved = File(_databasePath(destination));
      moved.parent.createSync(recursive: true);
      staged.copySync(moved.path);
      final restored = _value(
        await openNativeMailStore(
          appDirectory: destination,
          profile: _profile,
          encryptionKey: _key,
        ),
      );
      try {
        await _checkContents(restored);
      } finally {
        await restored.close();
      }
      final plain = _value(
        await openNativeMailStore(appDirectory: directory, profile: _profile),
      );
      try {
        await _checkContents(plain);
      } finally {
        await plain.close();
      }
    },
    skip: !hasCipher,
  );

  test(
    'macOS cutover holds the profile lock and promotes a fresh encrypted copy',
    () async {
      final path = _databasePath(directory);
      final source = _value(
        await openNativeMailStore(appDirectory: directory, profile: _profile),
      );
      try {
        await _populate(source);
        _problem(
          await cutoverNativeMailStoreEncryption(
            appDirectory: directory,
            profile: _profile,
            encryptionKey: _key,
          ),
          MailProblemCode.conflict,
        );
      } finally {
        await source.close();
      }
      final diagnostic = File('$path.cipher-next')..writeAsBytesSync([1, 2, 3]);
      expect(
        _value(
          await cutoverNativeMailStoreEncryption(
            appDirectory: directory,
            profile: _profile,
            encryptionKey: _key,
          ),
        ),
        NativeMailCipherCutoverResult.promoted,
      );
      expect(diagnostic.existsSync(), isFalse);
      final file = File(path);
      _expectEncrypted(file);
      final committed = await file.readAsBytes();
      _problem(
        await cutoverNativeMailStoreEncryption(
          appDirectory: directory,
          profile: _profile,
          encryptionKey: Uint8List(32),
        ),
        MailProblemCode.permissionDenied,
      );
      expect(await file.readAsBytes(), committed);
      expect(
        _value(
          await cutoverNativeMailStoreEncryption(
            appDirectory: directory,
            profile: _profile,
            encryptionKey: _key,
          ),
        ),
        NativeMailCipherCutoverResult.alreadyEncrypted,
      );
      expect(
        await openNativeMailStore(appDirectory: directory, profile: _profile),
        isA<MailFailure<SqliteMailRepository>>(),
      );
      final reopened = _value(
        await openNativeMailStore(
          appDirectory: directory,
          profile: _profile,
          encryptionKey: _key,
        ),
      );
      try {
        await _checkContents(reopened);
      } finally {
        await reopened.close();
      }
    },
    skip: !hasCipher || !Platform.isMacOS,
  );

  test(
    'stock builds reject protected opening before requesting a key',
    () async {
      _problem(
        await openProtectedNativeMailStore(
          appDirectory: directory,
          profile: _profile,
          keyProvider: ({required createIfMissing}) async {
            fail('An unsupported runtime must not request a vault key');
          },
        ),
        MailProblemCode.unsupported,
      );
      expect(directory.listSync(), isEmpty);
    },
    skip: hasCipher,
  );

  test(
    'protected open creates one durable key and never replaces a missing key',
    () async {
      Uint8List? stored;
      final requests = <bool>[];
      final issued = <Uint8List>[];
      Future<MailResult<Uint8List?>> keyProvider({
        required bool createIfMissing,
      }) async {
        requests.add(createIfMissing);
        if (createIfMissing && stored == null) {
          stored = Uint8List.fromList(_key);
        }
        final copy = stored == null ? null : Uint8List.fromList(stored!);
        if (copy != null) issued.add(copy);
        return MailSuccess(copy);
      }

      Future<MailResult<SqliteMailRepository>> open() =>
          openProtectedNativeMailStore(
            appDirectory: directory,
            profile: _profile,
            keyProvider: keyProvider,
          );
      final fresh = _value(await open());
      try {
        await _populate(fresh);
      } finally {
        await fresh.close();
      }
      final file = File(_databasePath(directory));
      _expectEncrypted(file);
      final reopened = _value(await open());
      try {
        await _checkContents(reopened);
      } finally {
        await reopened.close();
      }
      final before = file.readAsBytesSync();
      stored = null;
      _problem(await open(), MailProblemCode.permissionDenied);
      expect(file.readAsBytesSync(), before);
      expect(requests, [true, false, false]);
      expect(issued.every((key) => key.every((byte) => byte == 0)), isTrue);
    },
    skip: !hasCipher || !Platform.isMacOS,
  );

  test(
    'protected open uses the persisted key to resume conversion after the owner closes',
    () async {
      final original = _value(
        await openNativeMailStore(appDirectory: directory, profile: _profile),
      );
      var persisted = false;
      var creations = 0;
      final requests = <bool>[];
      Future<MailResult<SqliteMailRepository>> open() =>
          openProtectedNativeMailStore(
            appDirectory: directory,
            profile: _profile,
            keyProvider: ({required createIfMissing}) async {
              requests.add(createIfMissing);
              if (!persisted && createIfMissing) {
                persisted = true;
                creations++;
              }
              return MailSuccess(persisted ? Uint8List.fromList(_key) : null);
            },
          );
      try {
        await _populate(original);
        _problem(await open(), MailProblemCode.conflict);
        expect(persisted, isTrue);
        await _checkContents(original);
      } finally {
        await original.close();
      }

      final converted = _value(await open());
      try {
        await _checkContents(converted);
      } finally {
        await converted.close();
      }
      _expectEncrypted(File(_databasePath(directory)));
      expect(creations, 1);
      expect(requests, [true, true]);
    },
    skip: !hasCipher || !Platform.isMacOS,
  );

  final crashFixture = Platform.environment['CRISP_MAIL_CIPHER_CRASH_FIXTURE'];
  for (final checkpoint in NativeMailCipherCutoverCheckpoint.values) {
    test(
      'macOS cutover resumes after the process stops ${checkpoint.name}',
      () async {
        final source = _value(
          await openNativeMailStore(appDirectory: directory, profile: _profile),
        );
        try {
          await _populate(source);
        } finally {
          await source.close();
        }
        final child = await Process.run(crashFixture!, [
          directory.path,
          checkpoint.name,
        ]).timeout(const Duration(seconds: 30));
        expect(
          child.exitCode,
          70 + checkpoint.index,
          reason: '${child.stderr}',
        );
        final before =
            checkpoint == NativeMailCipherCutoverCheckpoint.beforeRename;
        final path = _databasePath(directory);
        if (before) {
          expect(File('$path.cipher-next').existsSync(), isTrue);
          final old = _value(
            await openNativeMailStore(
              appDirectory: directory,
              profile: _profile,
            ),
          );
          try {
            await _checkContents(old);
            _value(
              await old.saveDraft(
                MailDraft(
                  id: 'later',
                  account: _account,
                  revision: 0,
                  envelope: MailEnvelope(),
                  body: const MailBody(plainText: 'Created after interruption'),
                ),
                expectedRevision: null,
              ),
            );
          } finally {
            await old.close();
          }
        } else {
          _expectEncrypted(File(path));
        }

        expect(
          _value(
            await cutoverNativeMailStoreEncryption(
              appDirectory: directory,
              profile: _profile,
              encryptionKey: _key,
            ),
          ),
          before
              ? NativeMailCipherCutoverResult.promoted
              : NativeMailCipherCutoverResult.alreadyEncrypted,
        );
        final recovered = _value(
          await openNativeMailStore(
            appDirectory: directory,
            profile: _profile,
            encryptionKey: _key,
          ),
        );
        try {
          await _checkContents(recovered);
          if (before) {
            expect(
              _value(
                await recovered.loadDraft(_account, 'later'),
              )?.body.plainText,
              'Created after interruption',
            );
          }
        } finally {
          await recovered.close();
        }
        expect(File('$path.cipher-next').existsSync(), isFalse);
      },
      skip: !hasCipher || !Platform.isMacOS || crashFixture == null,
    );
  }
}
