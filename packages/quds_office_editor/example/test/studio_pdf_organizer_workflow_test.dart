import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/main.dart';
import 'package:quds_office_studio/studio_files.dart';
import 'package:quds_office_studio/studio_pdf_organizer.dart';
import 'package:quds_office_studio/studio_pdf_surface.dart';

class _Picker extends FilePicker {
  _Picker({this.input});

  File? input;
  String? destination;
  final names = <String?>[];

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
    final source = input;
    if (source == null) return null;
    return FilePickerResult([
      PlatformFile(
        name: StudioFiles.nameOf(source.path),
        path: source.path,
        size: source.lengthSync(),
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
    expect(allowedExtensions, ['pdf']);
    names.add(fileName);
    return destination;
  }
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 12));
  do {
    await Future<void>.delayed(const Duration(milliseconds: 12));
    await tester.pump(const Duration(milliseconds: 24));
    if (condition()) return;
  } while (DateTime.now().isBefore(deadline));
  fail('Timed out waiting for the PDF workflow');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => FilePicker.platform = FilePickerIO());

  test(
    'copy export protects all sources, including symbolic and hard links',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'pdf-export-paths-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final primary = File('${directory.path}/primary.pdf')
        ..writeAsStringSync('primary');
      final external = File('${directory.path}/external.pdf')
        ..writeAsStringSync('external');
      final symbolic = Link('${directory.path}/symbolic.pdf')
        ..createSync(external.path);
      final hard = File('${directory.path}/hard.pdf');
      expect((await Process.run('ln', [external.path, hard.path])).exitCode, 0);
      final previous = FilePicker.platform;
      final picker = _Picker();
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = previous);
      final bytes = Uint8List.fromList([1, 2, 3]);

      Future<bool> save() => StudioFiles.save(
        bytes: bytes,
        fileName: 'copy.pdf',
        ensureExtension: true,
        sourcePath: primary.path,
        additionalSourcePaths: [external.path],
      );
      for (final path in [
        '${directory.path}/primary',
        external.path,
        symbolic.path,
        hard.path,
      ]) {
        picker.destination = path;
        await expectLater(save(), throwsA(isA<StudioExportSourceCollision>()));
      }
      expect(primary.readAsStringSync(), 'primary');
      expect(external.readAsStringSync(), 'external');
      picker.destination = '${directory.path}/copy';
      expect(await save(), isTrue);
      expect(File('${directory.path}/copy.pdf').readAsBytesSync(), bytes);
    },
    skip: Platform.isWindows,
  );

  testWidgets(
    'Studio saves an extracted PDF and retains the original dirty editor and view',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.menu,
        (_) async => null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.menu, null),
      );
      final directory = Directory.systemTemp.createTempSync('studio-organize-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final bytes = File(
        'test/fixtures/pdf_navigation/source.pdf',
      ).readAsBytesSync();
      final source = File('${directory.path}/reference.pdf')
        ..writeAsBytesSync(bytes);
      final destination = File('${directory.path}/result.pdf');
      final previous = FilePicker.platform;
      final picker = _Picker(input: source);
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = previous);

      await tester.binding.setSurfaceSize(const Size(1440, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const QudsOfficeStudioApp());
      await _pump(tester);
      final surface = find.byType(StudioPdfSurface);
      await tester.runAsync(() async {
        final key = defaultTargetPlatform == TargetPlatform.macOS
            ? LogicalKeyboardKey.metaLeft
            : LogicalKeyboardKey.controlLeft;
        await tester.sendKeyDownEvent(key);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
        await tester.sendKeyUpEvent(key);
        await _waitFor(tester, () {
          final widget =
              surface.evaluate().firstOrNull?.widget as StudioPdfSurface?;
          return widget?.controller.pageCount == 4;
        });
      });
      await _pump(tester);

      final controller = tester.widget<StudioPdfSurface>(surface).controller;
      final page = controller.file!
          .resolveNamedDestination('Named section')!
          .pageIndex;
      controller.goToPage(page);
      expect(
        controller.replaceDocumentInfo(const PdfDocInfo(title: 'Pending edit')),
        isTrue,
      );
      await _pump(tester);
      final activeFile = controller.file;
      final viewport = (
        controller.pageIndex,
        controller.viewport.origin,
        controller.viewport.scale,
      );

      final dialog = find.byType(PdfPageOrganizerDialog);
      Future<void> openOrganizer() async {
        await tester.runAsync(() async {
          await tester.tap(
            find.byTooltip('Organize pages…').hitTestable().first,
          );
          await _waitFor(tester, () => dialog.evaluate().isNotEmpty);
        });
        await _pump(tester);
      }

      await openOrganizer();
      expect(tester.widget<PdfPageOrganizerDialog>(dialog).initialPage, page);
      final extract = find.descendant(
        of: dialog,
        matching: find.text('Extract selected pages'),
      );
      Future<void> clickExtractUntil(bool Function() finished) async {
        await tester.runAsync(() async {
          await tester.tap(extract);
          await _waitFor(tester, finished);
        });
        await _pump(tester);
      }

      // Cancel the native save dialog, then try the original file name.
      await clickExtractUntil(() => picker.names.length == 1);
      expect(dialog, findsOneWidget);
      picker.destination = source.path;
      const collision = 'Choose a destination different from the source PDFs.';
      await clickExtractUntil(() => find.text(collision).evaluate().isNotEmpty);
      expect(source.readAsBytesSync(), bytes);

      picker.destination = destination.path;
      await clickExtractUntil(
        () => destination.existsSync() && dialog.evaluate().isEmpty,
      );
      expect(picker.names, List.filled(3, 'reference-extracted.pdf'));
      final exported = PdfFile.open(destination.readAsBytesSync());
      expect(exported.pageCount, 1);
      expect(exported.pageAt(0).label, activeFile!.pageAt(page).label);
      expect(exported.info.title, 'Pending edit');
      expect(controller.file, same(activeFile));
      expect(controller.isDirty, isTrue);
      expect(controller.canUndo, isTrue);
      expect((
        controller.pageIndex,
        controller.viewport.origin,
        controller.viewport.scale,
      ), viewport);
      expect(source.readAsBytesSync(), bytes);

      await openOrganizer();
      Future<void> command(String name) async {
        await tester.tap(
          find.descendant(of: dialog, matching: find.byTooltip(name)),
        );
        await _pump(tester);
      }

      await command('Move earlier');
      await command('Rotate left');
      await command('Duplicate pages');
      await command('Insert blank page');
      final otherBytes = PdfToolbox.reorder(bytes, [2]);
      final other = File('${directory.path}/supplement.pdf')
        ..writeAsBytesSync(otherBytes);
      picker.input = other;
      await tester.runAsync(() async {
        await command('Add PDF files');
        await _waitFor(
          tester,
          () => find.text('supplement.pdf').evaluate().isNotEmpty,
        );
      });
      await _pump(tester);
      final create = find.byKey(const ValueKey('pdf-organizer-save'));
      picker.destination = other.path;
      await tester.runAsync(() async {
        await tester.tap(create);
        await _waitFor(
          tester,
          () => find.text(collision).evaluate().isNotEmpty,
        );
      });
      await _pump(tester);
      expect(other.readAsBytesSync(), otherBytes);

      final assembled = File('${directory.path}/combined.pdf');
      picker.destination = assembled.path;
      await tester.runAsync(() async {
        await tester.tap(create);
        await _waitFor(
          tester,
          () => assembled.existsSync() && dialog.evaluate().isEmpty,
        );
      });
      await _pump(tester);
      final combined = PdfFile.open(assembled.readAsBytesSync());
      expect(combined.pageCount, 7);
      expect(combined.pageAt(0).rotate, 0);
      expect(combined.pageAt(1).rotate, 0);
      expect(combined.displayList(0).plainText, contains('Named destination'));
      expect(
        combined.displayList(1).plainText,
        combined.displayList(0).plainText,
      );
      expect(combined.displayList(2).plainText, isEmpty);
      expect(combined.displayList(3).plainText, contains('navigation fixture'));
      expect(combined.displayList(6).plainText, contains('Section-1'));
      expect(combined.info.title, 'Pending edit');
      expect(controller.file, same(activeFile));
      expect(source.readAsBytesSync(), bytes);

      final output = Platform.environment['CRISP_PDF_ORGANIZER_OUTPUT'];
      if (output != null) {
        source.copySync('$output/source.pdf');
        destination.copySync('$output/extracted.pdf');
        other.copySync('$output/supplement.pdf');
        assembled.copySync('$output/combined.pdf');
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );
}
