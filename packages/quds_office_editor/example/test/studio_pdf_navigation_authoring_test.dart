import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/main.dart';
import 'package:quds_office_studio/studio_chrome.dart';
import 'package:quds_office_studio/studio_pdf_surface.dart';

Finder _text(String label) =>
    find.byWidgetPredicate((widget) => widget is Text && widget.data == label);

Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Future<void> _bookmarkMenu(
  WidgetTester tester,
  String title,
  String action,
) async {
  final bookmark = _text(title).hitTestable().first;
  await tester.ensureVisible(bookmark);
  await tester.tap(
    bookmark,
    buttons: kSecondaryMouseButton,
    kind: PointerDeviceKind.mouse,
  );
  await _pump(tester);
  final item = find.text(action).hitTestable().first;
  await tester.ensureVisible(item);
  await tester.tap(item);
  await _pump(tester);
}

void main() {
  testWidgets(
    'author, arrange, number, undo and reopen a real PDF in Studio',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.menu,
        (_) async => null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.menu, null),
      );
      final bytes = File(
        'test/fixtures/pdf_navigation/source.pdf',
      ).readAsBytesSync();
      await tester.binding.setSurfaceSize(const Size(1440, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const QudsOfficeStudioApp());
      await _pump(tester);
      final pdfApp = find.byWidgetPredicate(
        (widget) => widget is StudioAppSwitcher && widget.label == 'PDF',
      );
      await tester.ensureVisible(pdfApp);
      await tester.tap(pdfApp);
      await _pump(tester);
      final controller = tester
          .widget<StudioPdfSurface>(find.byType(StudioPdfSurface))
          .controller;
      await tester.runAsync(() => controller.loadBytesAsync(bytes));
      await _pump(tester);
      controller.goToDestination(
        controller.file!.resolveNamedDestination('Named section')!,
      );
      await _pump(tester);
      expect(controller.pageIndex, 1);
      expect(controller.canEditNavigation, isTrue);
      final before = (controller.viewport.origin, controller.viewport.scale);

      final modifier = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      await tester.sendKeyUpEvent(modifier);
      await _pump(tester);
      final titleField = find.byKey(const ValueKey('pdf-bookmark-title'));
      expect(titleField, findsOneWidget);
      await tester.enterText(titleField, 'Research 章');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _pump(tester);
      final bookmark = controller.file!.outline!.children.last;
      expect(bookmark.title, 'Research 章');
      expect(bookmark.destination!.pageIndex, 1);
      expect(bookmark.destination!.zoom, 1.5);
      expect((controller.viewport.origin, controller.viewport.scale), before);

      await _bookmarkMenu(tester, 'Research 章', 'Edit bookmark…');
      await tester.enterText(titleField, 'Research annex 章');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await _pump(tester);
      final renamed = controller.file!.outline!.children.last;
      expect(renamed.title, 'Research annex 章');
      expect(renamed.destination, bookmark.destination);

      await _bookmarkMenu(
        tester,
        'Research annex 章',
        'Nest under previous bookmark',
      );
      final cover = controller.file!.outline!.children.last;
      expect(cover.title, 'Back to cover');
      expect(cover.children.single.title, 'Research annex 章');
      await _bookmarkMenu(tester, 'Research annex 章', 'Delete bookmark');
      expect(controller.file!.outline!.children.last.children, isEmpty);
      controller.undo();
      await _pump(tester);
      expect(
        controller.file!.outline!.children.last.children.single.title,
        'Research annex 章',
      );

      await tester.tap(find.byTooltip('Find bookmarks').hitTestable().first);
      await _pump(tester);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Search bookmarks'),
        'annex',
      );
      await _pump(tester);
      expect(_text('Contents'), findsNothing);
      expect(_text('Back to cover'), findsOneWidget);
      expect(_text('Research annex 章'), findsOneWidget);
      await tester.tap(find.byTooltip('Find bookmarks').hitTestable().first);
      await _pump(tester);

      final numbering = find.byTooltip('Page numbering…').hitTestable().first;
      await tester.tap(numbering);
      await _pump(tester);
      await tester.enterText(
        find.byKey(const ValueKey('pdf-labels-first')),
        '2',
      );
      await tester.enterText(
        find.byKey(const ValueKey('pdf-labels-last')),
        '3',
      );
      await tester.tap(find.byKey(const ValueKey('pdf-labels-style')));
      await _pump(tester);
      await tester.tap(find.text('Roman (I, II, III)').last);
      await _pump(tester);
      await tester.enterText(
        find.byKey(const ValueKey('pdf-labels-prefix')),
        '付録-',
      );
      await tester.enterText(
        find.byKey(const ValueKey('pdf-labels-start')),
        '4',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _pump(tester);

      List<String> labels() =>
          controller.file!.pageRecs.map((page) => page.info.label).toList();
      expect(labels(), ['i', '付録-IV', '付録-V', '3']);
      controller.undo();
      await _pump(tester);
      expect(labels(), ['i', 'ii', 'Section-1', '3']);
      controller.redo();
      await _pump(tester);
      expect(labels(), ['i', '付録-IV', '付録-V', '3']);
      expect(controller.file!.resolvePageLabel('付録-V'), 2);

      await tester.tap(numbering);
      await _pump(tester);
      await tester.tap(find.byKey(const ValueKey('pdf-labels-style')));
      await _pump(tester);
      await tester.tap(find.text('Reset to physical numbers').last);
      await _pump(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      await _pump(tester);
      expect(labels(), ['i', '2', '付録-V', '3']);
      controller.undo();
      await _pump(tester);
      expect(labels(), ['i', '付録-IV', '付録-V', '3']);

      final saved = await tester.runAsync(controller.saveBytesAsync);
      expect(saved, isNotNull);
      expect(saved!.sublist(0, bytes.length), bytes);
      final reopened = PdfFile.open(saved);
      expect(reopened.pageRecs.map((page) => page.info.label), labels());
      expect(
        reopened.outline!.children.last.children.single.title,
        'Research annex 章',
      );
      expect(
        reopened.outline!.children.last.children.single.destination,
        bookmark.destination,
      );
      expect(reopened.resolveNamedDestination('Named section')!.zoom, 1.5);
      final savePath = Platform.environment['CRISP_PDF_AUTHORING_OUTPUT'];
      if (savePath != null) File(savePath).writeAsBytesSync(saved);
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.macOS,
    }),
  );
}
