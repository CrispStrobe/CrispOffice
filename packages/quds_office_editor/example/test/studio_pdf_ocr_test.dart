import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_engine/quds_office_engine.dart'
    show SheetDeserializer;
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
    started.complete();
    await done.future;
  }

  @override
  void cancelRecognition(Object owner) {
    expect(owner, same(runningOwner));
    cancelled = true;
    done.complete();
  }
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
}
