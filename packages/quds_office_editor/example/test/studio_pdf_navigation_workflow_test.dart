import 'dart:io';
import 'dart:math' as math;

import 'package:crisp_link_safety_flutter/crisp_link_safety_flutter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/main.dart';
import 'package:quds_office_studio/studio_chrome.dart';
import 'package:quds_office_studio/studio_pdf_surface.dart';
import 'package:quds_office_studio/studio_pdf_thumbnails.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

void main() {
  testWidgets('a PDF annotation reviews the URI before dispatch', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(LinkSafetyController.instance.load);
    await tester.binding.setSurfaceSize(const Size(1440, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const uri = 'https://192.0.2.1/view?ref=pdf';
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    final opened = <String>[];
    messenger.setMockMethodCallHandler(launcher, (call) async {
      expect(call.method, 'launch');
      opened.add((call.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    final document = PdfDocument()
      ..addPage(
        PdfPage(
          width: 400,
          height: 600,
          content: (PdfCanvas(
            400,
            600,
          )..fillRect(5, 5, 40, 40, '1565C0')).toStream(),
          links: const [
            PdfLinkAnnot(x: 0, y: 0, width: 400, height: 600, uri: uri),
          ],
        ),
      );
    await tester.pumpWidget(const QudsOfficeStudioApp());
    await settle(tester);
    final switcher = find.byWidgetPredicate(
      (widget) => widget is StudioAppSwitcher && widget.label == 'PDF',
    );
    await tester.ensureVisible(switcher);
    await tester.tap(switcher);
    await settle(tester);
    final controller = tester
        .widget<StudioPdfSurface>(find.byType(StudioPdfSurface))
        .controller;
    await tester.runAsync(() => controller.loadBytesAsync(document.save()));
    await settle(tester);
    final target = tester.getCenter(find.byType(PdfCanvasView));
    await tester.tapAt(target);
    await tester.pumpAndSettle();
    expect(find.text('Check this link'), findsOneWidget);
    expect(opened, isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    await tester.tapAt(target);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open anyway'));
    await tester.pumpAndSettle();
    expect(opened, [uri]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets(
    'a real rotated PDF follows links and reconstructs prior view in Studio',
    (tester) async {
      const path = 'test/fixtures/pdf_navigation/source.pdf';
      final bytes = File(path).readAsBytesSync();
      await tester.binding.setSurfaceSize(const Size(1440, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const QudsOfficeStudioApp());
      await settle(tester);
      final pdfApp = find.byWidgetPredicate(
        (widget) => widget is StudioAppSwitcher && widget.label == 'PDF',
      );
      await tester.ensureVisible(pdfApp);
      await tester.tap(pdfApp);
      await settle(tester);
      final controller = tester
          .widget<StudioPdfSurface>(find.byType(StudioPdfSurface))
          .controller;
      await tester.runAsync(() => controller.loadBytesAsync(bytes));
      await settle(tester);
      expect(controller.file!.pageRecs.map((page) => page.info.label), [
        'i',
        'ii',
        'Section-1',
        '3',
      ]);
      controller.goToPage(0, history: false);
      controller.setScale(1, animate: false);
      await tester.pumpAndSettle();
      controller.viewportChanged();
      await tester.pumpAndSettle();
      final previousView = find.byWidgetPredicate(
        (widget) => widget is StudioCmd && widget.label == 'Previous view',
      );
      final chromeBeforeScroll = tester.widget(previousView);
      controller.viewport.origin += const Offset(0, 8);
      controller.viewportChanged();
      await tester.pumpAndSettle();
      expect(controller.pageIndex, 0);
      expect(tester.widget(previousView), same(chromeBeforeScroll));
      final canvas = find.byType(PdfCanvasView);
      final oldView = (controller.viewport.origin, controller.viewport.scale);
      final widget = tester.widget<PdfCanvasView>(canvas);
      final scale = controller.viewport.scale * 96 / 72;
      final pageW = controller.lists.first.page.width * scale;
      final available =
          tester.getSize(canvas).width - (widget.showScrollIndicators ? 14 : 0);
      final left = math.max(36.0, (available - pageW) / 2);
      final local =
          Offset(left + 170 * scale, 24 + 153 * scale) -
          controller.viewport.origin;
      await tester.tapAt(tester.getTopLeft(canvas) + local);
      await settle(tester);
      expect(controller.pageIndex, 1);
      expect(controller.viewport.scale, 1.5);
      expect(controller.viewport.origin.dx, greaterThan(0));
      expect(controller.selection, isNull);
      final namedView = (controller.viewport.origin, controller.viewport.scale);

      await tester.tap(find.byTooltip('Previous view').hitTestable().first);
      await settle(tester);
      expect(controller.pageIndex, 0);
      expect((controller.viewport.origin, controller.viewport.scale), oldView);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await settle(tester);
      expect(controller.pageIndex, 1);
      expect((
        controller.viewport.origin,
        controller.viewport.scale,
      ), namedView);

      Future<void> jump(String request) async {
        await tester.tap(find.byTooltip('Go To…').hitTestable().first);
        await settle(tester);
        await tester.enterText(find.byType(TextField).last, request);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await settle(tester);
      }

      await jump('3');
      expect(controller.pageIndex, 3);
      await jump('#page=3');
      expect(controller.pageIndex, 2);
      await jump('−١');
      expect(controller.pageIndex, 1);
      await jump('#page=2&zoom=125,40,70');
      expect(controller.pageIndex, 1);
      expect(controller.viewport.scale, 1.25);
      await jump('#nameddest=Fit%20region');
      expect(controller.pageIndex, 1);
      expect(controller.viewport.scale, greaterThan(1.5));
      expect(controller.canGoBack, isTrue);
      expect(controller.canGoForward, isFalse);

      Future<void> wheelToPage(int page) async {
        final target = PdfPageLayout.stackTop(
          controller.lists,
          page,
          controller.viewport.scale,
        );
        tester.binding.handlePointerEvent(
          PointerScrollEvent(
            kind: PointerDeviceKind.trackpad,
            position: tester.getCenter(canvas),
            scrollDelta: Offset(0, target - controller.viewport.origin.dy),
          ),
        );
        await settle(tester);
        await settle(tester);
        expect(controller.pageIndex, page);
      }

      final surface = find.byType(StudioPdfSurface);
      final nextPage = find.byWidgetPredicate(
        (widget) => widget is StudioCmd && widget.label == 'Next page',
      );
      final canvasBeforeCrossing = tester.widget(canvas);
      final surfaceBeforeCrossing = tester.widget(surface);
      final chromeBeforeCrossing = tester.widget(nextPage);
      await wheelToPage(2);
      expect(tester.widget(canvas), same(canvasBeforeCrossing));
      expect(tester.widget(surface), same(surfaceBeforeCrossing));
      expect(tester.widget(nextPage), same(chromeBeforeCrossing));
      expect(
        tester
            .widget<StudioPdfThumbnails>(find.byType(StudioPdfThumbnails))
            .currentPage,
        2,
      );
      expect(find.textContaining('Page 3/4 (Section-1)'), findsOneWidget);

      await wheelToPage(3);
      expect(tester.widget<StudioCmd>(nextPage).onPressed, isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
