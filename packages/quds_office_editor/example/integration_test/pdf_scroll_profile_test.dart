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
import 'package:quds_office_studio/main.dart';
import 'package:quds_office_studio/studio_chrome.dart';
import 'package:quds_office_studio/studio_pdf_surface.dart';
import 'package:quds_office_studio/studio_recent_files.dart';
import 'package:quds_office_studio/studio_ribbon_preferences.dart';
import 'package:quds_office_studio/studio_settings.dart';
import 'package:quds_office_studio/suite_workspace.dart';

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

Uint8List _vectorDocument() {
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
  return document.save();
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
      VirtualViewport viewport, {
      VoidCallback? afterFrame,
    }) async {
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
        afterFrame?.call();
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
    final vectorDocument = _vectorDocument();
    await _mount(tester, PdfFile.open(vectorDocument).displayLists());
    final vectorViewport = tester.widget<PdfCanvasView>(canvas).viewport;
    await run('denseVectors', List.filled(108, 120), vectorViewport);

    Future<void> runMotion({
      required String label,
      required int eventCount,
      required Duration cadence,
      required double distance,
      required Future<void> Function(int index, Duration timestamp) send,
      Future<void> Function(Duration timestamp)? finish,
    }) async {
      await Future<void>.delayed(settle);
      receiveTimings.clear();
      final initial = vectorViewport.origin.dy;
      final clock = Stopwatch()..start();
      final painted = <({int frame, int time, double y})>[];
      var sampling = true;
      void sample(Duration _) {
        if (!sampling) return;
        painted.add((
          frame: ui.PlatformDispatcher.instance.frameData.frameNumber,
          time: clock.elapsedMicroseconds,
          y: vectorViewport.origin.dy,
        ));
        scheduler.addPostFrameCallback(sample);
      }

      scheduler.addPostFrameCallback(sample);
      final input = <int>[];
      try {
        for (var index = 0; index < eventCount; index++) {
          final wait = cadence * index - clock.elapsed;
          if (wait > Duration.zero) await Future<void>.delayed(wait);
          input.add(clock.elapsedMicroseconds);
          await send(index, clock.elapsed);
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await finish?.call(clock.elapsed);
        await Future<void>.delayed(settle);
      } finally {
        sampling = false;
      }
      expect(vectorViewport.origin.dy, closeTo(initial + distance, 0.01));
      var previous = initial;
      final movement = <({int frame, int time, int deltaMilliPx})>[];
      for (final sample in painted) {
        final delta = sample.y - previous;
        if (delta.abs() < .001) continue;
        movement.add((
          frame: sample.frame,
          time: sample.time,
          deltaMilliPx: (delta.abs() * 1000).round(),
        ));
        previous = sample.y;
      }
      expect(movement.length, greaterThan(1));
      final frameNumbers = movement.map((sample) => sample.frame).toSet();
      final movingFrames = receiveTimings
          .where((frame) => frameNumbers.contains(frame.frameNumber))
          .toList();
      expect(movingFrames, isNotEmpty);
      reports[label] = {
        'inputEvents': input.length,
        'movingFrames': _frameSummary(movingFrames, budget),
        'movementPerFrameMilliPx': _distribution(
          movement.map((sample) => sample.deltaMilliPx),
        ),
        'movementGapUs': _distribution([
          for (var index = 1; index < movement.length; index++)
            movement[index].time - movement[index - 1].time,
        ]),
        'inputGapUs': _distribution([
          for (var index = 1; index < input.length; index++)
            input[index] - input[index - 1],
        ]),
        'firstMotionUs': movement.first.time - input.first,
        'lastMotionAfterInputUs': movement.last.time - input.last,
      };
    }

    // Flutter's macOS embedder maps a coarse wheel line to 40 logical pixels.
    // Send it by wall clock, independently of the application's frame rate.
    final point = tester.getCenter(canvas);
    HardwareKeyboard.instance.clearState();
    await runMotion(
      label: 'nativeMouseWheel',
      eventCount: 24,
      cadence: const Duration(milliseconds: 96),
      distance: -960,
      send: (_, timestamp) async {
        binding.handlePointerEventForSource(
          PointerScrollEvent(
            timeStamp: timestamp,
            position: point,
            viewId: realView.viewId,
            kind: PointerDeviceKind.mouse,
            scrollDelta: const Offset(0, -40),
          ),
          source: TestBindingEventSource.test,
        );
      },
    );

    // Finger-driven macOS scroll arrives as pan/zoom, not trackpad wheel input.
    final trackpad = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );
    await runMotion(
      label: 'nativeTrackpadPan',
      eventCount: 120,
      cadence: const Duration(microseconds: 8333),
      distance: -1020,
      send: (index, timestamp) async {
        if (index == 0) {
          await trackpad.panZoomStart(point, timeStamp: timestamp);
        }
        await trackpad.panZoomUpdate(
          point,
          pan: Offset(0, 8.5 * (index + 1)),
          timeStamp: timestamp,
        );
      },
      finish: (timestamp) => trackpad.panZoomEnd(timeStamp: timestamp),
    );
    final ribbon = StudioRibbonPreferences(persist: false);
    await tester.pumpWidget(
      QudsOfficeStudioApp(
        home: SuiteWorkspace(
          ribbonPreferences: ribbon,
          settingsStore: StudioSettingsStore(
            backend: MemoryStudioSettingsBackend(),
          ),
          recentFiles: StudioRecentFiles(MemoryStudioSettingsBackend()),
        ),
      ),
    );
    final pdfApp = find.byWidgetPredicate(
      (widget) => widget is StudioAppSwitcher && widget.label == 'PDF',
    );
    await tester.ensureVisible(pdfApp);
    await tester.tap(pdfApp);
    await tester.pump();
    final surface = find.byType(StudioPdfSurface);
    final controller = tester.widget<StudioPdfSurface>(surface).controller;
    await controller.loadBytesAsync(vectorDocument);
    controller.setScale(_scale, animate: false);
    controller.goToPage(2, history: false);
    await tester.pump();
    await Future<void>.delayed(settle);
    var lastSurface = tester.widget(surface);
    var lastCanvas = tester.widget(canvas);
    var lastPage = controller.pageIndex;
    var workspaceChanges = 0;
    var canvasChanges = 0;
    var visiblePageChanges = 0;
    await run(
      'studioDenseVectors',
      List.filled(108, 75),
      controller.viewport,
      afterFrame: () {
        final nextSurface = tester.widget(surface);
        final nextCanvas = tester.widget(canvas);
        final nextPage = controller.pageIndex;
        if (!identical(nextSurface, lastSurface)) workspaceChanges++;
        if (!identical(nextCanvas, lastCanvas)) canvasChanges++;
        if (nextPage != lastPage) visiblePageChanges++;
        lastSurface = nextSurface;
        lastCanvas = nextCanvas;
        lastPage = nextPage;
      },
    );
    expect(visiblePageChanges, greaterThan(6));
    (reports['studioDenseVectors']! as Map<String, Object>).addAll({
      'observedPageChanges': visiblePageChanges,
      'workspaceWidgetUpdates': workspaceChanges,
      'canvasWidgetUpdates': canvasChanges,
    });
    final studioSize = tester.getSize(canvas);
    await tester.pumpWidget(const SizedBox.shrink());
    ribbon.dispose();

    binding.reportData = {
      'viewportWidth': _surface.width,
      'viewportHeight': _surface.height,
      'studioViewportWidth': studioSize.width,
      'studioViewportHeight': studioSize.height,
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
