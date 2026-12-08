import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quds_office_studio/studio_ocr_model.dart';
import 'package:quds_office_studio/studio_ocr_model_native.dart';
import 'package:quds_office_studio/studio_pdf_ocr_response.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('malformed OCR regions do not erase valid text and table metadata', () {
    final page = decodeStudioPdfOcrPage('''
{
  "text":"Recognized",
  "lines":[null, {"text":"partial"},
    {"text":"Valid","x":1,"y":2,"dx":20,"dy":0,"height":10,"words":[false]},
    {"text":"Blank geometry","x":0,"y":0,"dx":0,"dy":0,"height":1}],
  "tables":[false,"A\\tB", "   ","C\\tD"],
  "tableLayouts":[null,{"rightToLeft":true,"merges":[null,{"r1":0,"c1":0,"r2":0,"c2":1}]}]
}
''');
    expect(page.text, 'Recognized');
    expect(page.lines.single.text, 'Valid');
    expect(page.lines.single.words, isNull);
    expect(page.tables, ['A\tB', 'C\tD']);
    expect(page.tableLayouts[0]!.rightToLeft, isTrue);
    expect(page.tableLayouts[0]!.merges, [(r1: 0, c1: 0, r2: 0, c2: 1)]);
    expect(page.tableLayouts[1], isNull);
    expect(
      () => decodeStudioPdfOcrPage('{"text":null}'),
      throwsFormatException,
    );
  });

  test(
    'native PDF OCR continues after bad pages and decodes each index once',
    () async {
      final stage = await Directory.systemTemp.createTemp(
        'office-pdf-ocr-batch-',
      );
      addTearDown(() => stage.delete(recursive: true));
      final visited = <int>[];
      final model = await _model(
        stage,
        handler: (call) async {
          final args = call.arguments as Map;
          final page = args['pdfPage'] as int;
          visited.add(page);
          expect(File(args['pdfPath'] as String).readAsBytesSync(), [2, 4, 6]);
          return switch (page) {
            0 => '{"text":"First"}',
            1 => throw PlatformException(code: 'bad-page'),
            2 => 'malformed',
            _ => '{"text":"Last","tables":[]}',
          };
        },
      );
      final observed = <(int, String?)>[];
      await model.recognizePdf(
        readBytes: () async => Uint8List.fromList([2, 4, 6]),
        packageId: studioOcrModelId,
        pages: [0, 1, 0, 2, 3],
        owner: Object(),
        onPage: (page, result) => observed.add((page, result?.text)),
      );
      expect(visited, [0, 1, 2, 3]);
      expect(observed, [(0, 'First'), (1, null), (2, null), (3, 'Last')]);
      expect(model.scanReserved, isFalse);
      expect(
        stage.listSync().where(
          (file) => file.path.contains('crispoffice-ocr-'),
        ),
        isEmpty,
      );
    },
  );

  test('cancellation while locating staging leaves the PDF unstaged', () async {
    final stage = await Directory.systemTemp.createTemp('office-pdf-ocr-stop-');
    addTearDown(() => stage.delete(recursive: true));
    final waiting = Completer<void>();
    final path = Completer<Directory>();
    final model = await _model(
      stage,
      temporary: () {
        waiting.complete();
        return path.future;
      },
      handler: (_) async => fail('Cancelled work reached native OCR'),
    );
    final owner = Object();
    final pending = model.recognizePdf(
      readBytes: () async => Uint8List.fromList([2, 4, 6]),
      packageId: studioOcrModelId,
      pages: [0],
      owner: owner,
      onPage: (_, _) => fail('Cancelled work returned a page'),
    );
    await waiting.future;
    model.cancelRecognition(owner);
    // The cancelled job should not touch this deleted staging path.
    final missing = Directory('${stage.path}/missing');
    path.complete(missing);
    await pending;
    expect(model.scanReserved, isFalse);
    expect(missing.existsSync(), isFalse);
  });
}

Future<NativeStudioOcrModel> _model(
  Directory directory, {
  Future<Directory> Function()? temporary,
  required Future<Object?> Function(MethodCall) handler,
}) async {
  const channel = MethodChannel('test/office_pdf_ocr_batch');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'available') return true;
    if (call.method == 'recognize') return handler(call);
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  final weights = Uint8List.fromList([1, 3, 5]);
  final model = NativeStudioOcrModel(
    directory: () async => directory,
    temporaryDirectory: temporary ?? () async => directory,
    channel: channel,
    client: () => MockClient((_) async => http.Response.bytes(weights, 200)),
    source: Uri.https('example.test', '/model'),
    bytes: weights.length,
    digest: sha256.convert(weights).toString(),
    supported: () => true,
    additionalPackages: const [],
  );
  addTearDown(model.dispose);
  await model.refresh();
  await model.install((_, _) {});
  return model;
}
