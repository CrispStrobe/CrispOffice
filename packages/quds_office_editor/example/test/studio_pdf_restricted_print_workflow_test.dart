import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/main.dart';
import 'package:quds_office_studio/studio_pdf_restricted_print.dart';
import 'package:quds_office_studio/studio_pdf_surface.dart';
import 'package:quds_office_studio/studio_print_dialog.dart';

File _fixture(String name) =>
    File('../../quds_office_engine/test/fixtures/pdf_security/$name.pdf');

class _Picker extends FilePicker {
  int exports = 0;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    final file = _fixture('r6-low-geometry');
    return FilePickerResult([
      PlatformFile(
        name: 'Restricted fixture.pdf',
        path: file.absolute.path,
        size: file.lengthSync(),
      ),
    ]);
  }

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    exports++;
    return null;
  }
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Future<void> _waitFor(
  WidgetTester tester,
  bool Function() condition,
  String stage,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 25));
  do {
    await Future<void>.delayed(const Duration(milliseconds: 12));
    await tester.pump(const Duration(milliseconds: 24));
    if (condition()) return;
  } while (DateTime.now().isBefore(deadline));
  fail('Timed out waiting for $stage');
}

Future<void> _command(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => FilePicker.platform = FilePickerIO());

  testWidgets('a canceled worker never hands off an incomplete spool', (
    tester,
  ) async {
    final file = PdfFile.open(_fixture('r6-low-geometry').readAsBytesSync());
    final progress = <int>[];
    final output = await tester.runAsync(
      () => studioPrepareRestrictedPdfPrint(
        file: file,
        indices: [1, 0],
        shouldContinue: () => progress.isEmpty,
        onPage: progress.add,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(output, isNull);
    expect(progress, [1]);
  });

  testWidgets(
    'Studio sends only the selected low-resolution pages to the print channel',
    (tester) async {
      final picker = _Picker();
      final previousPicker = FilePicker.platform;
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = previousPicker);
      final sourceBytes = _fixture('r6-low-geometry').readAsBytesSync();
      final spools = <Uint8List>[];
      final requests = <Map<Object?, Object?>>[];
      const channel = MethodChannel('net.nfet.printing');
      const codec = StandardMethodCodec();
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.menu,
        (_) async => null,
      );
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'printPdf') return null;
        final arguments = (call.arguments as Map).cast<Object?, Object?>();
        requests.add(arguments);
        await messenger.handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(MethodCall('onLayout', arguments)),
          (reply) => spools.add(codec.decodeEnvelope(reply!) as Uint8List),
        );
        await messenger.handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(
            MethodCall('onCompleted', {
              'job': arguments['job'],
              'completed': true,
            }),
          ),
          (_) {},
        );
        return 1;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.menu, null);
        messenger.setMockMethodCallHandler(channel, null);
      });

      await tester.binding.setSurfaceSize(const Size(1440, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const QudsOfficeStudioApp());
      await _pump(tester);
      final surface = find.byType(StudioPdfSurface);
      await tester.runAsync(() async {
        await _command(tester, LogicalKeyboardKey.keyO);
        await _waitFor(tester, () {
          final widget =
              surface.evaluate().firstOrNull?.widget as StudioPdfSurface?;
          return widget?.controller.pageCount == 2;
        }, 'the encrypted PDF to open');
      });
      await _pump(tester);
      final controller = tester.widget<StudioPdfSurface>(surface).controller;
      expect(controller.file!.printQuality, PdfPrintQuality.lowResolution);
      expect(controller.canCopyText, isFalse);

      final review = find.byType(StudioPrintDialog);
      final print = find.descendant(
        of: review,
        matching: find.widgetWithText(FilledButton, 'Print'),
      );
      bool printReady() => switch (print.evaluate().firstOrNull?.widget) {
        FilledButton(:final onPressed) => onPressed != null,
        _ => false,
      };
      Future<void> openPrintReview() async {
        await tester.runAsync(() async {
          await _command(tester, LogicalKeyboardKey.keyP);
          await _waitFor(tester, printReady, 'print preview');
        });
        await _pump(tester);
      }

      await _command(tester, LogicalKeyboardKey.keyP, shift: true);
      await _pump(tester);
      expect(review, findsNothing);
      expect(picker.exports, 0);

      await openPrintReview();
      expect(
        find.textContaining('image-only printing at up to 150 DPI'),
        findsOneWidget,
      );
      expect(requests, isEmpty);
      await tester.tap(find.text('All pages'));
      await _pump(tester);
      await tester.tap(find.text('Page range').last);
      await _pump(tester);
      final from = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'From',
      );
      await tester.runAsync(() async {
        await tester.enterText(from, '2');
        await _waitFor(tester, printReady, 'the second-page preview');
      });
      await _pump(tester);
      await tester.runAsync(() async {
        await tester.tap(print);
        await _waitFor(
          tester,
          () => spools.length == 1,
          'print channel payload',
        );
      });
      await _pump(tester);
      final spool = PdfFile.open(spools.single);
      expect(spool.encrypted, isFalse);
      expect(spool.pageCount, 1);
      final page = spool.displayList(0);
      final raster = page.ops.whereType<PdfDrawImage>().single;
      expect((page.page.width, page.page.height), (240, 160));
      expect((raster.pixelWidth, raster.pixelHeight), (500, 333));
      expect(raster.bytes.toSet().length, greaterThan(1));
      expect(page.runs, isEmpty);
      expect(spool.info.title, 'Print job');
      expect(spool.info.author, isEmpty);
      expect(spool.embeddedFiles, isEmpty);
      expect(spool.pageLabelRanges, isEmpty);
      expect(latin1.decode(spools.single), isNot(contains('Private')));
      expect(requests.single['dynamic'], isFalse);
      expect((requests.single['width'], requests.single['height']), (240, 160));
      expect(controller.file!.originalBytes, sourceBytes);
      expect(controller.isDirty, isFalse);
      final output = Platform.environment['CRISP_PDF_PRINT_OUTPUT'];
      if (output != null) File(output).writeAsBytesSync(spools.single);

      final denied = _fixture('r6-unicode').readAsBytesSync();
      await tester.runAsync(
        () => controller.loadBytesAsync(denied, password: 'Rätsel-北'),
      );
      await _pump(tester);
      await _command(tester, LogicalKeyboardKey.keyP);
      await _pump(tester);
      expect(review, findsNothing);
      expect(requests, hasLength(1));

      final full = _fixture('r6-normalized').readAsBytesSync();
      await tester.runAsync(
        () => controller.loadBytesAsync(full, password: 'pass café IX'),
      );
      await _pump(tester);
      await openPrintReview();
      expect(find.textContaining('image-only printing'), findsNothing);
      await tester.runAsync(() async {
        await tester.tap(print);
        await _waitFor(
          tester,
          () => spools.length == 2,
          'full-quality print job',
        );
      });
      expect(PdfFile.open(spools.last).displayList(0).runs, isNotEmpty);
      await _pump(tester);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );
}
