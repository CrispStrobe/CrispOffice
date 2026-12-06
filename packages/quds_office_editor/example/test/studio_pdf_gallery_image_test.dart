import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_sample_pdf.dart';

Future<List<List<int>>> _colors(
  WidgetTester tester,
  GlobalKey boundaryKey,
  List<Offset> points,
) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      return [
        for (final point in points)
          [
            for (var channel = 0; channel < 3; channel++)
              data.getUint8(
                (point.dy.floor() * image.width + point.dx.floor()) * 4 +
                    channel,
              ),
          ],
      ];
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  testWidgets('gallery page seven retains its gradients in the main raster', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 560);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final lists = PdfFile.open(studioSamplePdf()).displayLists();
    const pageIndex = 6;
    final list = lists[pageIndex];
    expect(list.ops.whereType<PdfDrawImage>(), hasLength(3));
    const zoom = 0.375;
    final originY = PdfPageLayout.stackTop(lists, pageIndex, zoom) - 24;
    final viewport = VirtualViewport(origin: Offset(0, originY), scale: zoom);
    final mainKey = GlobalKey();
    final thumbKey = GlobalKey();
    var pageRasterFinished = false;

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 380,
                height: 480,
                child: RepaintBoundary(
                  key: mainKey,
                  child: PdfCanvasView(
                    lists: lists,
                    viewport: viewport,
                    scale: zoom,
                    config: const OfficeSurfaceConfig(),
                    showScrollIndicators: false,
                    onRender: (page) {
                      if (page == pageIndex) pageRasterFinished = true;
                    },
                  ),
                ),
              ),
              SizedBox(
                width: 300,
                child: RepaintBoundary(
                  key: thumbKey,
                  child: PdfPageThumb(list: list),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    // Image decoding, font registration, and page rasterization finish in
    // native asynchronous tasks. Sample after both paths have settled.
    await tester.runAsync(() async {
      final end = DateTime.now().add(const Duration(seconds: 10));
      do {
        await Future<void>.delayed(const Duration(milliseconds: 12));
        await tester.pump(const Duration(milliseconds: 16));
      } while (!pageRasterFinished && DateTime.now().isBefore(end));
    });
    expect(pageRasterFinished, isTrue);
    await tester.pump();

    const points = [
      Offset(166.75, 260),
      Offset(428.25, 260),
      Offset(161, 530),
      Offset(434, 530),
    ];
    const expected = [
      [70, 100, 140],
      [170, 100, 100],
      [130, 150, 160],
      [140, 110, 80],
    ];
    const mainScale = 0.5;
    final mainLeft = PdfPageLayout.crossStart(
      list.page.width * mainScale,
      380,
      inset: PdfPageLayout.gutter,
      showScrollIndicators: false,
    );
    final thumbScale = 300 / list.page.width;
    final mainColors = await _colors(tester, mainKey, [
      for (final point in points)
        Offset(mainLeft + point.dx * mainScale, 24 + point.dy * mainScale),
    ]);
    final thumbColors = await _colors(tester, thumbKey, [
      for (final point in points) point * thumbScale,
    ]);
    for (final (index, rgb) in expected.indexed) {
      for (final (channel, sample) in rgb.indexed) {
        expect(thumbColors[index][channel], closeTo(sample, 5));
        expect(mainColors[index][channel], closeTo(sample, 5));
      }
    }
  });
}
