import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_store/quds_mail_store_native.dart';
import 'package:quds_office_studio/studio_mail_mailbox_store.dart';
import 'package:quds_office_studio/studio_ocr_model.dart';
import 'package:quds_office_studio/studio_ocr_model_native.dart';

class _Recognizer extends StudioOcrModel {
  final inputs = <(Uint8List, bool)>[];
  final called = Completer<void>();
  final output = Completer<String>();
  @override
  bool get available => true;
  @override
  bool get installed => true;
  @override
  bool get busy => false;
  @override
  Future<void> refresh() async {}
  @override
  Future<void> install(void Function(int, int) progress) async {}
  @override
  void cancel() {}
  @override
  Future<void> remove() async {}

  @override
  Future<String?> recognize(
    Uint8List bytes, {
    required bool pdf,
    Object? owner,
  }) {
    inputs.add((bytes, pdf));
    if (!called.isCompleted) called.complete();
    return output.future;
  }
}

T _success<T>(MailResult<T> result) => (result as MailSuccess<T>).value;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'model download verifies data before publishing and unloads on removal',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'office-ocr-model-',
      );
      addTearDown(() => directory.delete(recursive: true));
      const channel = MethodChannel('test/office_ocr');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var unloaded = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'available':
            return true;
          case 'unload':
            unloaded = true;
            return null;
          case 'recognize':
            expect(call.arguments['bytes'], [5, 6]);
            expect(call.arguments['pdf'], isTrue);
            return 'recognized';
          default:
            throw StateError('Unexpected method');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final good = utf8.encode('model weights');
      var transfer = List<int>.filled(good.length, 0);
      final model = NativeStudioOcrModel(
        directory: () async => directory,
        channel: channel,
        client: () =>
            MockClient((request) async => http.Response.bytes(transfer, 200)),
        source: Uri.https('example.test', '/model'),
        bytes: good.length,
        digest: sha256.convert(good).toString(),
        supported: () => true,
      );
      addTearDown(model.dispose);
      await model.refresh();
      expect(model.available, isTrue);
      expect(model.installed, isFalse);
      await expectLater(model.install((_, _) {}), throwsStateError);
      expect(model.installed, isFalse);
      final models = Directory('${directory.path}/ocr-models');
      expect(await models.list().toList(), isEmpty);

      transfer = good;
      await model.install((_, _) => model.cancel());
      expect(model.installed, isFalse);
      expect(await models.list().toList(), isEmpty);
      final progress = <int>[];
      await model.install((received, total) {
        expect(total, good.length);
        progress.add(received);
      });
      expect(progress.last, good.length);
      expect(model.installed, isTrue);
      await model.refresh();
      expect(model.installed, isTrue);
      expect(
        await model.recognize(Uint8List.fromList([5, 6]), pdf: true),
        'recognized',
      );
      await model.remove();
      expect(unloaded, isTrue);
      expect(model.installed, isFalse);
      expect(await models.list().toList(), isEmpty);
    },
  );

  test(
    'paired models publish atomically and retain the selected recognizer',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'office-ocr-pair-',
      );
      addTearDown(() => directory.delete(recursive: true));
      const channel = MethodChannel('test/office_ocr_pair');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      Map<dynamic, dynamic>? request;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'available') return true;
        if (call.method == 'recognize') {
          request = call.arguments as Map<dynamic, dynamic>;
          return 'recognized';
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final data = Uint8List.fromList([7, 8, 9]);
      final digest = sha256.convert(data).toString();
      StudioOcrWeight file(String name, String path) => (
        name: name,
        source: Uri.https('example.test', path),
        bytes: data.length,
        digest: digest,
        asset: null,
      );
      final package = StudioOcrPackage(
        'pair',
        'Fixture',
        [file('detector.gguf', '/detector'), file('model.gguf', '/recognizer')],
        tesseract: true,
        visualRtl: true,
      );
      var corrupt = true;
      final model = NativeStudioOcrModel(
        directory: () async => directory,
        channel: channel,
        client: () => MockClient(
          (req) async => http.Response.bytes(
            req.url.path == '/recognizer' && corrupt ? [0, 0, 0] : data,
            200,
          ),
        ),
        source: Uri.https('example.test', '/old'),
        bytes: data.length,
        digest: digest,
        supported: () => true,
        additionalPackages: [package],
      );
      addTearDown(model.dispose);
      await model.refresh();
      await model.install((_, _) {});
      await expectLater(
        model.installPackage('pair', (_, _) {}),
        throwsStateError,
      );
      expect(
        await Directory('${directory.path}/ocr-models/pair').exists(),
        isFalse,
      );
      corrupt = false;
      final totals = <int>[];
      await model.installPackage('pair', (received, total) {
        expect(total, 2 * data.length);
        totals.add(received);
      });
      expect(totals.last, 2 * data.length);
      expect(model.activePackageId, studioOcrModelId);
      await model.usePackage('pair');
      await model.refresh();
      expect(model.activePackageId, 'pair');
      expect(await model.recognize(data, pdf: false), 'recognized');
      expect(request?['model'], endsWith('/pair/model.gguf'));
      expect(request?['detector'], endsWith('/pair/detector.gguf'));
      expect(request?['tesseract'], isTrue);
      expect(request?['visualRtl'], isTrue);
      await model.removePackage('pair');
      expect(model.activePackageId, studioOcrModelId);
    },
  );

  test(
    'Latin installs its verified bundled weight beside the downloaded detector',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'office-ocr-latin-',
      );
      addTearDown(() => directory.delete(recursive: true));
      const channel = MethodChannel('test/office_ocr_latin');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => true);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final latin = studioOcrPackages.singleWhere(
        (value) => value.id == 'tesseract-la',
      );
      final detector = Uint8List.fromList([6, 8, 2]);
      final url = Uri.https('example.test', '/detector');
      final requested = <Uri>[];
      final bundle = StudioOcrPackage(latin.id, latin.title, [
        (
          name: 'detector.gguf',
          source: url,
          bytes: detector.length,
          digest: sha256.convert(detector).toString(),
          asset: null,
        ),
        latin.weights.last,
      ], tesseract: true);
      final model = NativeStudioOcrModel(
        directory: () async => directory,
        channel: channel,
        client: () => MockClient((req) async {
          requested.add(req.url);
          return http.Response.bytes(detector, 200);
        }),
        supported: () => true,
        additionalPackages: [bundle],
      );
      addTearDown(model.dispose);
      await model.refresh();
      await model.installPackage(latin.id, (_, _) {});
      expect(requested, [url]);
      expect(model.activePackageId, latin.id);
      final installed = File(
        '${directory.path}/ocr-models/${latin.id}/model.gguf',
      );
      expect(
        (await sha256.bind(installed.openRead()).first).toString(),
        latin.weights.last.digest,
      );
    },
  );

  test(
    'PDF OCR uses its own model, cancels and cleans up the snapshot',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'office-pdf-ocr-',
      );
      addTearDown(() => directory.delete(recursive: true));
      const channel = MethodChannel('test/office_pdf_ocr');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final bytes = Uint8List.fromList([25, 50, 75]);
      final running = Completer<void>();
      final interrupted = Completer<void>();
      final requests = <int>[];
      String? snapshot;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'available':
            return true;
          case 'recognize':
            final args = call.arguments as Map<dynamic, dynamic>;
            expect(args['model'], endsWith('/pdf-only/model.gguf'));
            expect(args['bytes'], isEmpty);
            expect(args['pdf'], isTrue);
            snapshot = args['pdfPath'] as String;
            expect(args['includeTextTables'], isTrue);
            expect(await File(snapshot!).readAsBytes(), bytes);
            final page = args['pdfPage'] as int;
            requests.add(page);
            if (page == 1) {
              return '{"text":"Scanned page","lines":[{"text":"Scanned page",'
                  '"x":10,"y":20,"dx":60,"dy":0,"height":14,'
                  '"words":[{"start":0.1,"end":0.6},{"start":0.7,"end":1}]}],'
                  '"tables":["Item\\tCount\\nPaper\\t42","Merged\\t\\nPaper\\t42"],'
                  '"tableLayouts":[null,{"rightToLeft":true,"merges":['
                  '{"r1":0,"c1":0,"r2":0,"c2":1},{"r1":0,"c2":"bad"}]}]}';
            }
            running.complete();
            await interrupted.future;
            return 'Cancelled page';
          case 'cancel':
            interrupted.complete();
            return null;
          default:
            return null;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final model = NativeStudioOcrModel(
        directory: () async => directory,
        temporaryDirectory: () async => directory,
        channel: channel,
        client: () => MockClient((_) async => http.Response.bytes(bytes, 200)),
        supported: () => true,
        additionalPackages: [
          StudioOcrPackage('pdf-only', 'PDF Model', [
            (
              name: 'model.gguf',
              source: Uri.https('example.test', '/model'),
              bytes: bytes.length,
              digest: sha256.convert(bytes).toString(),
              asset: null,
            ),
          ], mail: false),
        ],
      );
      addTearDown(model.dispose);
      await model.refresh();
      await model.installPackage('pdf-only', (_, _) {});
      await model.usePackage('pdf-only');
      expect(model.installed, isTrue);
      expect(model.activePackageId, isNull);
      final owner = Object();
      final recognized = <(int, StudioPdfOcrPage?)>[];
      final scan = model.recognizePdf(
        readBytes: () async => bytes,
        packageId: 'pdf-only',
        pages: [1, 4, 6],
        includeTextTables: true,
        owner: owner,
        onPage: (page, text) => recognized.add((page, text)),
      );
      await running.future;
      expect(model.scanReserved, isTrue);
      expect(await model.recognize(bytes, pdf: true), isNull);
      await model.removePackage('pdf-only');
      expect(model.packageInstalled('pdf-only'), isTrue);
      model.cancelRecognition(owner);
      await scan;
      expect(requests, [1, 4]);
      expect(recognized.single.$1, 1);
      expect(recognized.single.$2?.text, 'Scanned page');
      expect(recognized.single.$2?.lines.single.dx, 60);
      expect(recognized.single.$2?.lines.single.words?.last.start, 0.7);
      expect(recognized.single.$2?.tables, [
        'Item\tCount\nPaper\t42',
        'Merged\t\nPaper\t42',
      ]);
      final layouts = recognized.single.$2!.tableLayouts;
      expect(layouts.first, isNull);
      expect(layouts.last?.rightToLeft, isTrue);
      expect(layouts.last?.merges, [(r1: 0, c1: 0, r2: 0, c2: 1)]);
      expect(await File(snapshot!).parent.exists(), isFalse);
      expect(model.scanReserved, isFalse);
      await model.removePackage('pdf-only');
      expect(
        await Directory('${directory.path}/ocr-models/pdf-only').exists(),
        isFalse,
      );
    },
  );

  for (final (backfill, optOutWhileRunning) in [
    (false, false),
    (false, true),
    (true, false),
    (true, true),
  ]) {
    test(
      '${backfill ? 'saved attachment scan' : 'cached mail OCR'} ${optOutWhileRunning ? 'drops stale results' : 'indexes and reuses results'}',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'office-mail-ocr-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final profile = MailProfileId('ocr-fixture', hostId: 'test-office');
        final account = MailAccountId('ocr-fixture', profile: profile);
        final repository = _success(
          await openNativeMailStore(appDirectory: directory, profile: profile),
        );
        Future<void> pending = Future<void>.value();
        Future<T> serialize<T>(Future<T> Function() work) {
          final next = pending.then((_) => work());
          pending = next.then<void>(
            (_) {},
            onError: (Object _, StackTrace _) {},
          );
          return next;
        }

        addTearDown(() async {
          await pending;
          await repository.close();
        });
        _success(
          await repository.createAccount(
            MailStoreAccount(
              id: account,
              provider: MailProviderKind.ews,
              displayName: 'Fixture',
            ),
          ),
        );
        final model = _Recognizer();
        addTearDown(model.dispose);
        final store = SqliteStudioMailMailboxStore(
          repository: repository,
          account: account,
          serialize: serialize,
          ocrModel: model,
        );
        final header = MailHeaderRecord(
          id: MailMessageId('message'),
          remote: MailOpaqueIdentity(
            account: account,
            provider: MailProviderKind.ews,
            value: 'server-message',
          ),
          envelope: MailEnvelope(subject: 'Synthetic scan'),
        );
        final session = MailAccountSession(account);
        addTearDown(session.dispose);
        final lease = session.begin();
        await store.saveView(
          MailMailbox(
            id: MailMailboxId('inbox', account: account),
            displayName: 'Inbox',
          ),
          [header],
          hasMore: false,
          lease: lease,
        );
        const policy = MailCachePolicy(
          maxMessages: 100,
          maxBytes: 16 * 1024 * 1024,
        );
        final message = MailMessage(
          raw: MailBytes(Uint8List.fromList([1, 2])),
          localId: header.id,
          remoteIdentity: header.remote,
          envelope: header.envelope,
          body: const MailBody(plainText: 'Scan attached'),
          attachments: [
            MailAttachment(
              partPath: '2',
              mediaType: 'application/octet-stream',
              displayName: 'scan.pdf',
              content: MailBytes(Uint8List.fromList([3, 4])),
            ),
          ],
        );
        await store.cacheMessage(header, message, lease: lease);
        expect(model.inputs, isEmpty);
        await store.saveCachePolicyWithOcr(policy, true);
        final scan = store.attachmentOcrScan;
        Future<StudioMailOcrScan?> scanFinished() async {
          while (scan.value?.state == StudioMailOcrScanState.running) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          return scan.value;
        }

        if (backfill) {
          expect(store.startAttachmentOcrScan(), isTrue);
          expect(store.startAttachmentOcrScan(), isFalse);
          expect(scan.value?.state, StudioMailOcrScanState.running);
        } else {
          expect(await store.loadMessage(header), isNotNull);
        }
        await model.called.future.timeout(const Duration(seconds: 15));
        expect(model.inputs.single.$1, [3, 4]);
        expect(model.inputs.single.$2, isTrue);
        if (optOutWhileRunning) {
          await store.saveCachePolicyWithOcr(policy, false);
          await store.saveCachePolicyWithOcr(policy, true);
        }
        model.output.complete('Aurora 7421');
        final stopwatch = Stopwatch()..start();
        var hits = (await store.searchCachedHeaders('attachment:aurora')).hits;
        while (!optOutWhileRunning &&
            hits.isEmpty &&
            stopwatch.elapsed < const Duration(seconds: 15)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          hits = (await store.searchCachedHeaders('attachment:aurora')).hits;
        }
        expect(hits, hasLength(optOutWhileRunning ? 0 : 1));
        if (backfill) {
          final status = await scanFinished().timeout(
            const Duration(seconds: 15),
          );
          expect(
            status?.state,
            optOutWhileRunning
                ? StudioMailOcrScanState.stopped
                : StudioMailOcrScanState.complete,
          );
          expect(status?.indexed, optOutWhileRunning ? 0 : 1);
          if (!optOutWhileRunning) {
            expect(status?.messages, 1);
            expect(store.startAttachmentOcrScan(), isTrue);
            final repeated = await scanFinished().timeout(
              const Duration(seconds: 15),
            );
            expect(repeated?.indexed, 0);
            expect(model.inputs, hasLength(1));
          }
        }
        if (!optOutWhileRunning) {
          expect(await store.loadMessage(header), isNotNull);
          await Future<void>.delayed(const Duration(milliseconds: 100));
          expect(model.inputs, hasLength(1));
        }
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
}
