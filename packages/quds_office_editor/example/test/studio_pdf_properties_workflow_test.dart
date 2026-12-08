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

Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

void main() {
  testWidgets(
    'PDF properties are editable from Studio, undoable and saved as PDF/A',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.menu,
        (_) async => null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.menu, null),
      );
      String? detailCopy;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          detailCopy = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final bytes = PdfImageArchive.writePages(
        [
          PdfImageArchive.encodePage(
            width: 2,
            height: 2,
            rgba: Uint8List.fromList([
              200,
              30,
              75,
              255,
              255,
              185,
              90,
              255,
              140,
              50,
              20,
              255,
              50,
              40,
              100,
              255,
            ]),
            pageSize: (width: 350, height: 500),
          ),
          PdfImageArchive.encodePage(
            width: 1,
            height: 1,
            rgba: Uint8List.fromList([20, 40, 100, 255]),
            pageSize: (width: 420, height: 580),
          ),
        ],
        properties: const PdfDocInfo(
          title: 'Before editing',
          author: 'Original author',
          subject: 'Archive subject',
          keywords: 'archive; original',
          creator: 'Source application',
          language: 'en-GB',
        ),
      );
      await tester.binding.setSurfaceSize(const Size(1440, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const QudsOfficeStudioApp());
      await _pump(tester);
      final pdf = find.byWidgetPredicate(
        (widget) => widget is StudioAppSwitcher && widget.label == 'PDF',
      );
      await tester.ensureVisible(pdf);
      await tester.tap(pdf);
      await _pump(tester);
      final editor = tester
          .widget<StudioPdfSurface>(find.byType(StudioPdfSurface))
          .controller;
      await tester.runAsync(() => editor.loadBytesAsync(bytes));
      await _pump(tester);
      editor.goToPage(1);
      await _pump(tester);

      final modifier = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(modifier);
      await _pump(tester);

      Finder field(String name) => find.byKey(ValueKey('pdf-properties-$name'));
      expect(field('title'), findsOneWidget);
      await tester.tap(find.text('File details'));
      await _pump(tester);
      await tester.tap(find.text('Copy details'));
      await _pump(tester);
      expect(detailCopy, contains('Current page: 2'));
      expect(detailCopy, contains('Visible page size: 420 × 580 pt'));
      await tester.tap(find.text('Metadata'));
      await _pump(tester);
      await tester.enterText(field('title'), 'Edited & 東京');
      await tester.enterText(field('author'), 'مريم Müller');
      await tester.enterText(field('subject'), '');
      await tester.enterText(field('keywords'), 'catalogue; assessment');
      await tester.enterText(field('creator'), 'CrispOffice Studio');
      await tester.enterText(field('language'), 'de-DE');
      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      await _pump(tester);

      final edited = editor.file!.info;
      expect(edited.title, 'Edited & 東京');
      expect(edited.author, 'مريم Müller');
      expect(edited.subject, isEmpty);
      expect(edited.keywords, 'catalogue; assessment');
      expect(edited.creator, 'CrispOffice Studio');
      expect(edited.language, 'de-DE');
      expect(editor.canUndo, isTrue);
      editor.undo();
      await _pump(tester);
      expect(editor.file!.info.title, 'Before editing');
      editor.redo();
      await _pump(tester);
      expect(editor.file!.info.title, edited.title);

      await tester.tapAt(
        tester.getCenter(find.byType(PdfCanvasView)),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await _pump(tester);
      await tester.tap(find.text('Properties'));
      await _pump(tester);
      expect(field('title'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await _pump(tester);

      final saved = await tester.runAsync(editor.saveBytesAsync);
      expect(saved, isNotNull);
      expect(saved!.sublist(0, bytes.length), bytes);
      final reopened = PdfFile.open(saved);
      expect(reopened.pdfAProfile, 'PDF/A-2B');
      expect(reopened.info.title, edited.title);
      expect(reopened.info.author, edited.author);
      expect(reopened.info.subject, isEmpty);
      expect(reopened.info.language, 'de-DE');
      expect(reopened.info.xmp, contains('Edited &amp; 東京'));
      expect(reopened.info.xmp, isNot(contains('Archive subject')));
      final output = Platform.environment['CRISP_PDF_PROPERTIES_OUTPUT'];
      if (output != null) {
        File('$output/source.pdf').writeAsBytesSync(bytes);
        File('$output/edited.pdf').writeAsBytesSync(saved);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );
}
