import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_studio/studio_ocr_model.dart';
import 'package:quds_office_studio/studio_pdf_ocr.dart';
import 'package:quds_office_studio/studio_strings.dart';

class _PdfModel extends StudioOcrModel {
  final started = Completer<void>();
  final done = Completer<void>();
  List<int> requested = [];
  String? selected;
  Object? runningOwner;
  bool? raster;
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
  }) async {
    requested = pages.toList();
    selected = packageId;
    raster = forceRaster;
    runningOwner = owner;
    expect(await readBytes(), [1, 2]);
    onPage(requested.first, (
      text: 'Meeting in Zürich',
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
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final pages = find.byKey(const ValueKey('pdf-ocr-pages'));
    final run = find.byKey(const ValueKey('pdf-ocr-run'));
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
    await tester.tap(run);
    await tester.pump();
    expect(model.selected, 'medium');
    expect(model.requested, [1, 2, 3]);
    expect(model.raster, isTrue);
    expect(find.text('1 / 3'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(model.cancelled, isTrue);
    expect(find.text('Stopped after 1 of 3 pages.'), findsOneWidget);
    final text = tester.widget<TextField>(
      find.byKey(const ValueKey('pdf-ocr-result')),
    );
    expect(text.readOnly, isTrue);
    expect(text.controller!.text, 'Page 2\nMeeting in Zürich');
    expect(
      find.byKey(const ValueKey('pdf-ocr-save-searchable')),
      findsOneWidget,
    );
  });
}
