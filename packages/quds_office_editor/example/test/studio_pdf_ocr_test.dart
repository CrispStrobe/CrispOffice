import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_engine/quds_office_engine.dart'
    show PdfCanvas, PdfDocument, PdfPage, SheetDeserializer;
import 'package:quds_office_studio/studio_ocr_model.dart';
import 'package:quds_office_studio/studio_pdf_ocr.dart';
import 'package:quds_office_studio/studio_strings.dart';

class _TablePicker extends FilePicker {
  _TablePicker(this.path);
  final String path;
  String? name;
  List<String>? extensions;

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
    name = fileName;
    extensions = allowedExtensions;
    return path;
  }
}

class _PdfModel extends StudioOcrModel {
  final started = Completer<void>();
  final done = Completer<void>();
  List<int> requested = [];
  String? selected;
  Object? runningOwner;
  bool? raster;
  bool? textTables;
  bool cancelled = false;
  VoidCallback? lateResult;

  @override
  bool get available => true;
  @override
  bool get installed => true;
  @override
  bool get busy => false;
  @override
  List<StudioOcrPackage> get packages => [
    const StudioOcrPackage('pp-ocr-v6-tiny', 'Tiny fixture', []),
    const StudioOcrPackage('medium', 'Medium fixture', [], mail: false),
  ];

  @override
  bool packageInstalled(String id) => packages.any((pack) => pack.id == id);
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
  }) async => null;
  @override
  Future<void> recognizePdf({
    required Future<Uint8List> Function() readBytes,
    required String packageId,
    required Iterable<int> pages,
    required Object owner,
    required void Function(int page, StudioPdfOcrPage? result) onPage,
    bool forceRaster = false,
    bool includeTextTables = false,
  }) async {
    requested = pages.toList();
    selected = packageId;
    raster = forceRaster;
    textTables = includeTextTables;
    runningOwner = owner;
    expect(await readBytes(), [1, 2]);
    onPage(requested.first, (
      text: 'Meeting in Zürich',
      tables: ['City\tCount\nZürich\t42', 'Item\tCount\tCode\nPaper\t\tA71'],
      tableLayouts: [
        null,
        (merges: [(r1: 1, c1: 0, r2: 1, c2: 1)], rightToLeft: false),
      ],
      lines: [
        (
          text: 'Meeting in Zürich',
          x: 50.0,
          y: 120.0,
          dx: 240.0,
          dy: 0.0,
          height: 12.0,
          words: null,
        ),
      ],
    ));
    onPage(requested.first, null);
    onPage(-1, null);
    lateResult = () => onPage(requested.last, (
      text: 'Late recognition',
      tables: [],
      lines: [],
      tableLayouts: [],
    ));
    started.complete();
    await done.future;
  }

  @override
  void cancelRecognition(Object owner) {
    expect(owner, same(runningOwner));
    cancelled = true;
    lateResult?.call();
    done.complete();
  }
}

class _ScriptedPdfModel extends _PdfModel {
  _ScriptedPdfModel(this.responses);

  final List<(int, StudioPdfOcrPage?)> responses;

  @override
  Future<void> recognizePdf({
    required Future<Uint8List> Function() readBytes,
    required String packageId,
    required Iterable<int> pages,
    required Object owner,
    required void Function(int page, StudioPdfOcrPage? result) onPage,
    bool forceRaster = false,
    bool includeTextTables = false,
  }) async {
    await readBytes();
    for (final (page, result) in responses) {
      onPage(page, result);
    }
  }
}

StudioPdfOcrPage _recognized(String text, {double height = 10}) => (
  text: text,
  tables: [],
  tableLayouts: [],
  lines: [
    (text: text, x: 10, y: 80, dx: 50, dy: 0, height: height, words: null),
  ],
);

Future<void> _openDialog(
  WidgetTester tester,
  StudioOcrModel model, {
  int pageCount = 1,
  bool searchableCopyAllowed = true,
  String? sourcePath,
}) async {
  final pdf = PdfDocument();
  final canvas = PdfCanvas(200, 300);
  pdf.addPage(PdfPage(width: 200, height: 300, content: canvas.toStream()));
  final bytes = pdf.save();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: StudioPdfOcrDialog(
          model: model,
          language: StudioLanguage.en,
          name: 'sample.pdf',
          pageCount: pageCount,
          currentPage: 0,
          readBytes: () async => bytes,
          searchableCopyAllowed: searchableCopyAllowed,
          sourcePath: sourcePath,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('PDF OCR validates ranges and keeps completed pages on stop', (
    tester,
  ) async {
    final model = _PdfModel();
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudioPdfOcrDialog(
            model: model,
            language: StudioLanguage.en,
            name: 'sample.pdf',
            pageCount: 6,
            currentPage: 2,
            readBytes: () async => Uint8List.fromList([1, 2]),
            archivalProfile: 'PDF/A-2B',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final pages = find.byKey(const ValueKey('pdf-ocr-pages'));
    final run = find.byKey(const ValueKey('pdf-ocr-run'));
    final archivalWarning = find.text(
      'This file declares PDF/A-2B. Validate the searchable copy before archiving.',
    );
    expect(archivalWarning, findsNothing);
    expect(tester.widget<TextField>(pages).controller!.text, '3');
    await tester.enterText(pages, '7');
    await tester.tap(run);
    await tester.pumpAndSettle();
    expect(find.text('Enter pages between 1 and 6.'), findsOneWidget);
    expect(model.started.isCompleted, isFalse);

    await tester.tap(find.byKey(const ValueKey('pdf-ocr-model')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Medium fixture').last);
    await tester.pumpAndSettle();
    await tester.enterText(pages, '3-4, 2, 4');
    await tester.tap(find.text('Also OCR pages with selectable text'));
    await tester.tap(find.text('Include text-only borderless tables'));
    await tester.tap(run);
    await tester.pump();
    expect(model.selected, 'medium');
    expect(model.requested, [1, 2, 3]);
    expect(model.raster, isTrue);
    expect(model.textTables, isTrue);
    expect(find.text('1 / 3'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(model.cancelled, isTrue);
    expect(find.text('Stopped after 1 of 3 pages.'), findsOneWidget);
    expect(archivalWarning, findsOneWidget);
    final text = tester.widget<TextField>(
      find.byKey(const ValueKey('pdf-ocr-result')),
    );
    expect(text.readOnly, isTrue);
    expect(text.controller!.text, 'Page 2\nMeeting in Zürich');
    expect(
      find.byKey(const ValueKey('pdf-ocr-save-searchable')),
      findsOneWidget,
    );
    final directory = Directory.systemTemp.createTempSync('pdf-table-export-');
    final saved = File('${directory.path}/table.tsv');
    final picker = _TablePicker('${directory.path}/table');
    FilePicker.platform = picker;
    addTearDown(() {
      FilePicker.platform = FilePickerIO();
      directory.deleteSync(recursive: true);
    });
    Future<void> export(String menuKey, File file) async {
      final menu = find.byKey(ValueKey(menuKey));
      await tester.runAsync(() async {
        await tester.tap(menu);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Page 2 · Table 2'));
        await tester.pumpAndSettle();
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (DateTime.now().isBefore(deadline)) {
          await tester.pump();
          if (tester.widget<PopupMenuButton<Object?>>(menu).enabled &&
              await file.exists() &&
              await file.length() > 0) {
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        fail('Timed out waiting for ${file.path}');
      });
    }

    await export('pdf-ocr-save-table', saved);
    expect(picker.name, 'sample-page-2-table-2.tsv');
    expect(find.text('Saved sample-page-2-table-2.tsv.'), findsOneWidget);
    expect(picker.extensions, ['tsv']);
    expect(saved.readAsStringSync(), 'Item\tCount\tCode\nPaper\t\tA71\n');

    final workbook = File('${directory.path}/table.xlsx');
    await export('pdf-ocr-save-xlsx', workbook);
    expect(picker.name, 'sample-page-2-table-2.xlsx');
    expect(picker.extensions, ['xlsx']);
    final sheet = SheetDeserializer()
        .readBytes(workbook.readAsBytesSync())
        .firstSheet;
    expect(sheet.merges.single.a1, 'A2:B2');
    expect(sheet.cellA1('A2').value, 'Paper');
    expect(sheet.cellA1('C2').value, 'A71');
  });

  testWidgets(
    'OCR preserves page order, reports failed pages and allows text-only export',
    (tester) async {
      final model = _ScriptedPdfModel([
        (2, _recognized('Third')),
        (1, null),
        (0, _recognized('First')),
      ]);
      addTearDown(model.dispose);
      await _openDialog(
        tester,
        model,
        pageCount: 3,
        searchableCopyAllowed: false,
      );
      await tester.enterText(find.byKey(const ValueKey('pdf-ocr-pages')), '');
      await tester.tap(find.byKey(const ValueKey('pdf-ocr-run')));
      await tester.pumpAndSettle();
      expect(
        find.text('Processed 2 of 3 pages. 1 could not be read.'),
        findsOneWidget,
      );
      final output = tester.widget<TextField>(
        find.byKey(const ValueKey('pdf-ocr-result')),
      );
      expect(output.controller!.text, 'Page 1\nFirst\n\nPage 3\nThird');
      expect(find.text('Save text…'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('pdf-ocr-save-searchable')),
        findsNothing,
      );
      expect(find.text('This PDF permits text export only.'), findsOneWidget);
    },
  );

  testWidgets(
    'searchable export with unusable positions does not open a file picker',
    (tester) async {
      final model = _ScriptedPdfModel([
        (0, _recognized('Copyable', height: 0)),
      ]);
      final picker = _TablePicker('/does-not-write/fixture');
      FilePicker.platform = picker;
      addTearDown(() {
        model.dispose();
        FilePicker.platform = FilePickerIO();
      });
      await _openDialog(tester, model);
      await tester.tap(find.byKey(const ValueKey('pdf-ocr-run')));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('pdf-ocr-save-searchable')));
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        final notice = find.text(
          'No usable text positions are available for a searchable copy.',
        );
        while (DateTime.now().isBefore(deadline)) {
          await tester.pump();
          if (notice.evaluate().isNotEmpty) return;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        fail('Searchable export did not report unusable positions');
      });
      expect(picker.name, isNull);
    },
  );

  testWidgets(
    'searchable export preserves the original when its path is selected',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync('pdf-ocr-output-');
      final source = File('${directory.path}/source.pdf')
        ..writeAsStringSync('Original');
      final picker = _TablePicker(source.path);
      final model = _ScriptedPdfModel([(0, _recognized('Recognized text'))]);
      FilePicker.platform = picker;
      addTearDown(() {
        model.dispose();
        FilePicker.platform = FilePickerIO();
        directory.deleteSync(recursive: true);
      });
      await _openDialog(tester, model, sourcePath: source.path);
      await tester.tap(find.byKey(const ValueKey('pdf-ocr-run')));
      await tester.pumpAndSettle();
      final warning = find.text(
        'Choose a different file for the searchable copy.',
      );
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('pdf-ocr-save-searchable')));
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (DateTime.now().isBefore(deadline)) {
          await tester.pump();
          if (warning.evaluate().isNotEmpty) return;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        fail('Searchable export did not report the source path collision');
      });
      expect(picker.name, 'sample-searchable.pdf');
      expect(source.readAsStringSync(), 'Original');
    },
  );
}
