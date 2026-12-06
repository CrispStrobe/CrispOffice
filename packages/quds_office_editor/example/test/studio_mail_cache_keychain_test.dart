import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_office_studio/studio_mail_cache_keychain.dart';
import 'package:quds_office_studio/studio_mail_draft_store.dart';
import 'package:quds_office_studio/studio_mail_draft_store_native.dart';

const _channel = MethodChannel('com.crispoffice/mail_cache_keychain');
const _keychain = StudioMailCacheKeychain();
final _profile = 'abc012ef' * 8;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test(
    'forwards exactly the account fingerprint and creation permission',
    () async {
      final modes = <bool>[];
      messenger.setMockMethodCallHandler(_channel, (call) async {
        expect(call.method, 'load');
        final args = call.arguments as Map;
        expect(args.keys, unorderedEquals(['profile', 'createIfMissing']));
        expect(args['profile'], _profile);
        final create = args['createIfMissing'] as bool;
        modes.add(create);
        return create ? (Uint8List(32)..[0] = 4) : null;
      });
      final missing = await _keychain.load(_profile, createIfMissing: false);
      expect((missing as MailSuccess<Uint8List?>).value, isNull);
      final created = await _keychain.load(_profile, createIfMissing: true);
      expect((created as MailSuccess<Uint8List?>).value!.first, 4);
      expect(modes, [false, true]);
    },
  );

  test('fails closed on a malformed key or a native Keychain error', () async {
    messenger.setMockMethodCallHandler(
      _channel,
      (_) async => Uint8List.fromList([1, 2, 3]),
    );
    final bad = await _keychain.load(_profile, createIfMissing: true);
    expect(
      (bad as MailFailure<Uint8List?>).problem.code,
      MailProblemCode.storageFailure,
    );
    messenger.setMockMethodCallHandler(_channel, (_) async {
      throw PlatformException(code: 'mail_cache_key_unavailable');
    });
    final unavailable = await _keychain.load(_profile, createIfMissing: false);
    expect(
      (unavailable as MailFailure<Uint8List?>).problem.code,
      MailProblemCode.permissionDenied,
    );
  });

  test(
    'the opt-in account opener leaves no plaintext profile when protection fails',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'studio-protected-mail-',
      );
      addTearDown(() => directory.delete(recursive: true));
      messenger.setMockMethodCallHandler(_channel, (_) async {
        throw PlatformException(code: 'mail_cache_key_unavailable');
      });
      final account = StudioMailDraftAccount(
        provider: 'ews',
        endpoint: 'https://mail.example.test/EWS/Exchange.asmx',
        login: 'reader@example.test',
        sender: 'reader@example.test',
      );
      Future<void> attempt() async {
        final store = await openStudioMailDraftStore(
          account,
          appDirectory: directory,
        );
        await store.close();
      }

      await expectLater(
        attempt(),
        throwsA(
          isA<StudioMailDraftStoreException>().having(
            (error) => error.code,
            'problem code',
            anyOf(
              MailProblemCode.unsupported,
              MailProblemCode.permissionDenied,
            ),
          ),
        ),
      );
      expect(await directory.list().toList(), isEmpty);
    },
    skip: !const bool.fromEnvironment('CRISPOFFICE_MAIL_ENCRYPTION'),
  );
}
