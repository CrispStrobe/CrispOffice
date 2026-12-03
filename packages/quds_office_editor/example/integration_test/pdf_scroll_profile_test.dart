// Run through flutter drive --profile. See docs/PDF.md.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

const _surface = Size(760, 540);
const _scale = 0.75;
const _box = PdfBox(llx: 0, lly: 0, urx: 612, ury: 792);

List<PdfDisplayList> _scans() {
  const width = 1600;
  const height = 2200;
  final rgb = Uint8List(width * height * 3);
  final rgba = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = y * width + x;
      final tone = x % 140 < 80 && y % 64 < 24 ? 45 : 235;
      rgb.fillRange(i * 3, i * 3 + 3, tone);
      rgba.fillRange(i * 4, i * 4 + 3, tone);
      rgba[i * 4 + 3] = y % 64 < 24 ? 160 : 255;
    }
  }
  return List.generate(29, (index) {
    final alpha = index.isOdd;
    return PdfDisplayList(
      page: PdfPageInfo(index: index, mediaBox: _box, cropBox: _box),
      ops: [
        PdfDrawImage(
          x: 0,
          y: 0,
          width: 612,
          height: 792,
          bytes: Uint8List.sublistView(alpha ? rgba : rgb),
          pixelWidth: width,
          pixelHeight: height,
          hasAlpha: alpha,
        ),
      ],
    );
  });
}

List<PdfDisplayList> _vectors() {
  final document = PdfDocument();
  final canvas = PdfCanvas(612, 792);
  for (var row = 0; row < 100; row++) {
    for (var column = 0; column < 16; column++) {
      canvas.fillRect(
        column * 38 + 2,
        row * 7.5 + 2,
        31,
        5,
        (row + column).isEven ? '1565C0' : '90CAF9',
      );
    }
  }
  final stream = canvas.toStream();
  for (var page = 0; page < 29; page++) {
    document.addPage(PdfPage(width: 612, height: 792, content: stream));
  }
  return PdfFile.open(document.save()).displayLists();
}

Map<String, int> _distribution(Iterable<int> measurements) {
  final sorted = measurements.toList()..sort();
  int percentile(double p) => sorted[(sorted.length * p).ceil() - 1];
  return {
    'p50Us': percentile(0.50),
    'p95Us': percentile(0.95),
    'p99Us': percentile(0.99),
    'maxUs': sorted.last,
  };
}

Map<String, Object> _frameSummary(List<ui.FrameTiming> frames, int budget) => {
  'frames': frames.length,
  'build': _distribution(
    frames.map((frame) => frame.buildDuration.inMicroseconds),
  ),
  'raster': _distribution(
    frames.map((frame) => frame.rasterDuration.inMicroseconds),
  ),
  'total': _distribution(frames.map((frame) => frame.totalSpan.inMicroseconds)),
  'vsyncOverhead': _distribution(
    frames.map((frame) => frame.vsyncOverhead.inMicroseconds),
  ),
  'overBuildOrRasterBudget': frames
      .where(
        (frame) =>
            frame.buildDuration.inMicroseconds > budget ||
            frame.rasterDuration.inMicroseconds > budget,
      )
      .length,
  'overTotalBudget': frames
      .where((frame) => frame.totalSpan.inMicroseconds > budget)
      .length,
};

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('native PDF scroll frame timings', (tester) async {
    final scheduler = SchedulerBinding.instance;
    final realView = View.of(await _mount(tester, _scans()));
    final refreshHz = realView.display.refreshRate;
    final budget = (1000000 / (refreshHz > 0 ? refreshHz : 60)).round();
    final receiveTimings = <ui.FrameTiming>[];

    void onTimings(List<ui.FrameTiming> timings) =>
        receiveTimings.addAll(timings);
    scheduler.addTimingsCallback(onTimings);
    addTearDown(() => scheduler.removeTimingsCallback(onTimings));

    final reports = <String, Object>{};
    final canvas = find.byType(PdfCanvasView);
    const settle = Duration(milliseconds: 1250);
    Future<void> run(
      String label,
      List<double> deltas,
      VirtualViewport viewport,
    ) async {
      final point = tester.getCenter(canvas);
      await Future<void>.delayed(settle);
      receiveTimings.clear();
      final start = viewport.origin;
      final inputFrameNumbers = <int>{};
      for (final delta in deltas) {
        // A live desktop can report modifier keys from outside this test.
        HardwareKeyboard.instance.clearState();
        binding.handlePointerEventForSource(
          PointerScrollEvent(
            position: point,
            viewId: realView.viewId,
            kind: PointerDeviceKind.trackpad,
            scrollDelta: Offset(0, delta),
          ),
          source: TestBindingEventSource.test,
        );
        await scheduler.endOfFrame;
        inputFrameNumbers.add(
          ui.PlatformDispatcher.instance.frameData.frameNumber,
        );
        await Future<void>.delayed(const Duration(milliseconds: 4));
      }
      final expected = deltas.fold<double>(start.dy, (y, delta) => y + delta);
      expect(viewport.origin.dy, closeTo(expected, 0.01));
      await Future<void>.delayed(settle);
      final frames = receiveTimings.toList();
      expect(frames.length, greaterThanOrEqualTo(deltas.length));
      expect(inputFrameNumbers, hasLength(deltas.length));
      final inputFrames =
          frames
              .where((frame) => inputFrameNumbers.contains(frame.frameNumber))
              .toList()
            ..sort((a, b) => a.frameNumber.compareTo(b.frameNumber));
      expect(inputFrames.length, greaterThan(deltas.length * 0.9));
      int vsync(ui.FrameTiming frame) =>
          frame.timestampInMicroseconds(ui.FramePhase.vsyncStart);
      final gaps = [
        for (var index = 1; index < inputFrames.length; index++)
          vsync(inputFrames[index]) - vsync(inputFrames[index - 1]),
      ];
      reports[label] = {
        'inputEvents': deltas.length,
        ..._frameSummary(frames, budget),
        'inputFrames': _frameSummary(inputFrames, budget),
        'inputVsyncGaps': _distribution(gaps),
      };
    }

    final scanViewport = tester.widget<PdfCanvasView>(canvas).viewport;
    await run('coldScans', List.filled(108, 120), scanViewport);
    await run(
      'warmScans',
      List.generate(120, (i) => i.isEven ? 3.25 : -3.25),
      scanViewport,
    );
    await _mount(tester, _vectors());
    final vectorViewport = tester.widget<PdfCanvasView>(canvas).viewport;
    await run('denseVectors', List.filled(108, 120), vectorViewport);
    binding.reportData = {
      'viewportWidth': _surface.width,
      'viewportHeight': _surface.height,
      'devicePixelRatio': realView.devicePixelRatio,
      'refreshRateHz': refreshHz,
      'budgetUs': budget,
      'runs': reports,
    };
  });
}

Future<BuildContext> _mount(
  WidgetTester tester,
  List<PdfDisplayList> pages,
) async {
  final viewport = VirtualViewport(scale: _scale, origin: const Offset(0, 144));
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFFE6E6E6),
        child: Center(
          child: SizedBox.fromSize(
            size: _surface,
            child: PdfCanvasView(
              key: ObjectKey(pages),
              lists: pages,
              viewport: viewport,
              scale: _scale,
              config: const OfficeSurfaceConfig(),
              showScrollIndicators: false,
            ),
          ),
        ),
      ),
    ),
  );
  final canvas = find.byType(PdfCanvasView);
  expect(tester.getSize(canvas), _surface);
  return tester.element(canvas);
}
