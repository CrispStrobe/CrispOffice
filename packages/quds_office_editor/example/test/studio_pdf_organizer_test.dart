import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart' show PdfPageThumb;
import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:quds_office_studio/studio_pdf_organizer.dart';

Uint8List _pdf(int count, {String title = 'Primary'}) {
  final document = PdfDocument(title: title);
  for (int index = 0; index < count; index++) {
    document.addPage(
      PdfPage(
        width: 200 + index.toDouble(),
        height: 300,
        content: Uint8List.fromList(ascii.encode('20 20 60 30 re f')),
        label: '$title-${index + 1}',
      ),
    );
  }
  return document.save();
}

Finder _slot(int id) => find.byKey(ValueKey(id));
Finder _button(String id) => find.byKey(ValueKey('pdf-organizer-$id'));

Future<void> _open(
  WidgetTester tester, {
  Uint8List? bytes,
  int initialPage = 0,
  Locale locale = const Locale('en'),
  Future<bool> Function(PdfPageOrganizerPlan)? save,
  ValueChanged<PdfPageOrganizerPlan?>? onClose,
}) async {
  final source = bytes ?? _pdf(4);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () async {
              final result = await showDialog<PdfPageOrganizerPlan>(
                context: context,
                builder: (_) => PdfPageOrganizerDialog(
                  file: PdfFile.open(source),
                  bytes: source,
                  name: 'Primary.pdf',
                  locale: locale,
                  initialPage: initialPage,
                  onSave: save,
                ),
              );
              onClose?.call(result);
            },
            child: const Text('Open organizer'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open organizer'));
  await tester.pumpAndSettle();
}

Future<void> _command(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip(label).hitTestable());
  await tester.pumpAndSettle();
}

class _ImportPicker extends FilePicker {
  _ImportPicker(this.inputs);

  final List<PlatformFile> inputs;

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
    expect(type, FileType.custom);
    expect(allowedExtensions, ['pdf']);
    expect(allowMultiple, isTrue);
    return FilePickerResult(inputs);
  }
}

void main() {
  testWidgets('edits several pages as a group and exports in displayed order', (
    tester,
  ) async {
    PdfPageOrganizerPlan? result;
    await _open(tester, initialPage: 1, onClose: (value) => result = value);
    expect(find.text('1 selected · 4 pages'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tapAt(tester.getCenter(_slot(2)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(find.text('2 selected · 4 pages'), findsOneWidget);

    await _command(tester, 'Rotate left');
    await _command(tester, 'Move earlier');
    await _command(tester, 'Duplicate pages');
    expect(find.text('2 selected · 6 pages'), findsOneWidget);
    await _command(tester, 'Undo');
    expect(find.text('2 selected · 4 pages'), findsOneWidget);
    await _command(tester, 'Redo');
    await _command(tester, 'Remove pages');
    expect(find.text('1 selected · 4 pages'), findsOneWidget);
    await _command(tester, 'Undo');
    await _command(tester, 'Insert blank page');
    expect(find.text('1 selected · 7 pages'), findsOneWidget);
    await tester.tap(_button('save'));
    await tester.pumpAndSettle();
    expect(result!.extract, isFalse);
    expect(result!.pages.map((page) => page.sourceIndex), [
      0,
      0,
      0,
      0,
      -1,
      0,
      0,
    ]);
    expect(result!.pages.map((page) => page.pageIndex), [1, 1, 2, 2, 0, 0, 3]);
    final output = PdfFile.open(result!.buildPdf());
    expect(output.pageCount, 7);
    expect(output.info.title, 'Primary');
    expect(
      List.generate(output.pageCount, (index) => output.pageAt(index).rotate),
      [270, 270, 270, 270, 0, 0, 0],
    );
    expect(output.pageAt(0).label, 'Primary-2');
    expect(output.pageAt(4).mediaBox.width, closeTo(595.28, 0.001));
    expect(tester.takeException(), isNull);
  });

  testWidgets('mouse drag, modifier selection and arrow shortcuts reorder', (
    tester,
  ) async {
    PdfPageOrganizerPlan? result;
    await _open(tester, onClose: (value) => result = value);
    final handle = find.descendant(
      of: _slot(0),
      matching: find.byIcon(Icons.drag_indicator),
    );
    final from = tester.getCenter(handle);
    final to = tester.getCenter(_slot(2));
    await tester.dragFrom(from, to - from, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    // Appended-after-target order is [1, 2, 0, 3]. Move selected 0 back one.
    await tester.tapAt(tester.getCenter(_slot(0)));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.tapAt(tester.getCenter(_slot(3)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('2 selected · 4 pages'), findsOneWidget);
    await tester.tap(_button('extract'));
    await tester.pumpAndSettle();

    expect(result!.extract, isTrue);
    expect(result!.pages.map((page) => page.pageIndex), [0, 3]);
    expect(result!.sourcePaths, isEmpty);
  });

  testWidgets('Select all cannot remove the last page', (tester) async {
    PdfPageOrganizerPlan? result;
    await _open(tester, onClose: (value) => result = value);
    await _command(tester, 'Select all pages');
    final remove = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == 'Remove pages',
      ),
    );
    expect(remove.onPressed, isNull);
    await _command(tester, 'Clear selection');
    expect(tester.widget<OutlinedButton>(_button('extract')).onPressed, isNull);
    await tester.tap(_button('save'));
    await tester.pumpAndSettle();
    expect(result!.pages.map((page) => page.pageIndex), [0, 1, 2, 3]);
  });

  testWidgets('cancelled and failed save keep the arrangement available', (
    tester,
  ) async {
    PdfPageOrganizerPlan? result;
    final calls = <PdfPageOrganizerPlan>[];
    final firstAttempt = Completer<bool>();
    await _open(
      tester,
      save: (plan) async {
        calls.add(plan);
        if (calls.length == 1) return firstAttempt.future;
        if (calls.length == 2) {
          throw const FormatException('Choose another file.');
        }
        return true;
      },
      onClose: (value) => result = value,
    );
    await _command(tester, 'Move later');
    await tester.tap(_button('save'));
    await tester.pump();
    expect(tester.widget<FilledButton>(_button('save')).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(_button('extract')).onPressed, isNull);
    firstAttempt.complete(false);
    await tester.pumpAndSettle();

    await tester.tap(_button('save'));
    await tester.pumpAndSettle();
    expect(find.text('Choose another file.'), findsOneWidget);
    expect(find.byType(PdfPageOrganizerDialog), findsOneWidget);
    await tester.tap(_button('save'));
    await tester.pumpAndSettle();
    expect(calls, hasLength(3));
    for (final plan in calls) {
      expect(plan.pages.map((page) => page.pageIndex), [1, 0, 2, 3]);
    }
    expect(result, same(calls.last));
  });

  testWidgets('a narrow RTL organizer lazily reveals a distant starting page', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(410, 520));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _open(
      tester,
      bytes: _pdf(200),
      initialPage: 194,
      locale: const Locale('ar'),
    );
    expect(find.text('تنظيم الصفحات'), findsOneWidget);
    expect(_slot(194).hitTestable(), findsOneWidget);
    expect(_slot(0), findsNothing);
    expect(find.byType(PdfPageThumb).evaluate().length, lessThan(20));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'imports several PDFs, reports invalid input and extracts across sources',
    (tester) async {
      FilePicker.platform = FilePickerIO();
      final previous = FilePicker.platform;
      addTearDown(() => FilePicker.platform = previous);
      final alpha = _pdf(1, title: 'Alpha');
      final beta = _pdf(1, title: 'Beta');
      FilePicker.platform = _ImportPicker([
        PlatformFile(
          name: 'Alpha.pdf',
          bytes: alpha,
          path: '/fixtures/Alpha.pdf',
          size: alpha.length,
        ),
        PlatformFile(name: 'Unreadable.pdf', bytes: Uint8List(3), size: 3),
        PlatformFile(
          name: 'Beta.pdf',
          bytes: beta,
          path: '/fixtures/Beta.pdf',
          size: beta.length,
        ),
      ]);

      PdfPageOrganizerPlan? result;
      await _open(tester, onClose: (value) => result = value);
      final importedPreviews = [
        for (final id in [4, 5])
          find.descendant(of: _slot(id), matching: find.byType(PdfPageThumb)),
      ];
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Add PDF files'));
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (importedPreviews.any((finder) => finder.evaluate().isEmpty) &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 12));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(
        find.text('Could not add these PDFs: Unreadable.pdf'),
        findsOneWidget,
      );
      expect(find.text('2 selected · 6 pages'), findsOneWidget);
      for (final preview in importedPreviews) {
        expect(preview, findsOneWidget);
      }
      await tester.tap(_button('extract'));
      await tester.pumpAndSettle();
      expect(result!.sources, hasLength(3));
      if (!kIsWeb) {
        expect(result!.sourcePaths, [
          '/fixtures/Alpha.pdf',
          '/fixtures/Beta.pdf',
        ]);
      }
      final output = PdfFile.open(result!.buildPdf());
      expect(output.pageCount, 2);
      expect(output.info.title, 'Primary');
      expect(output.pageAt(0).label, 'Alpha-1');
      expect(output.pageAt(1).label, 'Beta-1');
    },
  );
}
