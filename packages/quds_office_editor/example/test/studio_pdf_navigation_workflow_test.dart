import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/main.dart';
import 'package:quds_office_studio/studio_chrome.dart';
import 'package:quds_office_studio/studio_pdf_surface.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

void main() {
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
      await jump('#nameddest=Fit%20region');
      expect(controller.pageIndex, 1);
      expect(controller.viewport.scale, greaterThan(1.5));
      expect(controller.canGoBack, isTrue);
      expect(controller.canGoForward, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
