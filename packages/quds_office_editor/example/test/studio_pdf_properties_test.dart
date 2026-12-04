import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_engine/quds_office_engine.dart'
    show PdfDocument, PdfFile, PdfImageArchive;
import 'package:quds_office_studio/studio_pdf_properties.dart';

String _english(String en, String _, String _) => en;
String _german(String _, String de, String _) => de;
String _arabic(String _, String _, String ar) => ar;

PdfFile _plain() =>
    PdfFile.open(PdfDocument(title: 'Original PDF', author: 'Archiv').save());

PdfFile _archive() => PdfFile.open(
  PdfImageArchive.write(
    width: 1,
    height: 1,
    rgba: Uint8List.fromList([0, 0, 0, 255]),
    title: 'Archived PDF',
  ),
);

Future<void> _open(
  WidgetTester tester, {
  PdfFile? file,
  bool canEdit = true,
  FutureOr<void> Function(StudioPdfPropertiesEdit)? onApply,
  String Function(String, String, String) t = _english,
  TextDirection direction = TextDirection.ltr,
  double textScale = 1,
}) async {
  final pdf = file ?? _plain();
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(textDirection: direction, child: child!),
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () => showStudioPdfProperties(
              context,
              file: pdf,
              canEdit: canEdit,
              t: t,
              fileName: 'Dokument.pdf',
              onApply: onApply,
            ),
            child: const Text('Open properties'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open properties'));
  await tester.pumpAndSettle();
}

Finder _field(String name) => find.byKey(ValueKey('pdf-properties-$name'));

Future<void> _enter(WidgetTester tester, String field, String value) async {
  await tester.ensureVisible(_field(field));
  await tester.enterText(_field(field), value);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'applies Unicode properties, clears metadata and trims language on Enter',
    (tester) async {
      StudioPdfPropertiesEdit? applied;
      final file = _plain();
      await _open(tester, file: file, onApply: (value) => applied = value);
      expect(find.text('Document Properties'), findsOneWidget);
      expect(find.text('Dokument.pdf'), findsOneWidget);
      expect(find.text('Original PDF'), findsOneWidget);
      expect(find.text('Archiv'), findsOneWidget);
      await _enter(tester, 'title', 'Bericht 章 ملحق');
      await _enter(tester, 'author', '');
      await _enter(tester, 'subject', 'Anlage');
      await _enter(tester, 'keywords', 'PDF, 文書');
      await _enter(tester, 'creator', 'Archiv-App');
      await _enter(tester, 'language', ' ar-Latn ');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(applied, (
        title: 'Bericht 章 ملحق',
        author: '',
        subject: 'Anlage',
        keywords: 'PDF, 文書',
        creator: 'Archiv-App',
        language: 'ar-Latn',
      ));
      expect(file.info.title, 'Original PDF');
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets(
    'validates changed fields and returns to metadata from file details',
    (tester) async {
      var applied = false;
      await _open(tester, onApply: (_) => applied = true);
      await _enter(tester, 'language', 'bad_tag');
      await tester.tap(find.text('File details'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(applied, isFalse);
      await tester.ensureVisible(_field('language'));
      expect(find.text('Enter a language tag such as en-US.'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      await _enter(tester, 'language', ' ar ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(applied, isTrue);
    },
  );

  testWidgets('a failed apply permits retry and preserves the entered fields', (
    tester,
  ) async {
    var attempts = 0;
    await _open(
      tester,
      onApply: (value) {
        expect(value.title, 'Updated');
        attempts++;
        if (attempts == 1) throw StateError('internal metadata failure');
      },
    );
    await _enter(tester, 'title', 'Updated');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Changes could not be applied.'), findsOneWidget);
    expect(find.text('Updated'), findsOneWidget);
    expect(attempts, 1);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('an asynchronous apply runs once and Escape cannot dismiss it', (
    tester,
  ) async {
    final completion = Completer<void>();
    var attempts = 0;
    await _open(
      tester,
      onApply: (_) {
        attempts++;
        return completion.future;
      },
    );
    await _enter(tester, 'title', 'Pending');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(find.text('Applying…'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    completion.complete();
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('unchanged or cancelled metadata does not run apply', (
    tester,
  ) async {
    var attempts = 0;
    await _open(tester, onApply: (_) => attempts++);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(attempts, 0);
    expect(find.byType(Dialog), findsNothing);

    await _open(tester, onApply: (_) => attempts++);
    await _enter(tester, 'title', 'Cancelled');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(attempts, 0);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets(
    'German read-only properties show PDF/A details and copy raw XMP on demand',
    (tester) async {
      final file = _archive();
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<dynamic, dynamic>)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await _open(
        tester,
        file: file,
        canEdit: false,
        t: _german,
        onApply: (_) => fail('Read-only dialog applied'),
      );
      expect(find.text('Dokumenteigenschaften'), findsOneWidget);
      expect(find.text('Schreibgeschützte Metadaten'), findsOneWidget);
      expect(find.text('Übernehmen'), findsNothing);
      final titleEditor = find.descendant(
        of: _field('title'),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(titleEditor).readOnly, isTrue);
      expect(find.text('XMP kopieren'), findsNothing);

      await tester.tap(find.text('Dateidetails'));
      await tester.pumpAndSettle();
      expect(find.text('PDF-Version'), findsOneWidget);
      expect(find.text('Deklariertes Archivprofil'), findsOneWidget);
      expect(find.text('PDF/A-2B'), findsOneWidget);
      await tester.tap(find.text('XMP'));
      await tester.pumpAndSettle();
      expect(find.text('Aktuelles XMP-Paket'), findsOneWidget);
      await tester.tap(find.text('XMP kopieren'));
      await tester.pumpAndSettle();
      expect(file.documentXmp, isNotEmpty);
      expect(copied, file.documentXmp);
      expect(find.widgetWithText(Semantics, 'XMP kopiert'), findsWidgets);
      await tester.tap(find.text('Schließen'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets('a narrow Arabic dialog retains scrolling and readable tabs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _open(
      tester,
      t: _arabic,
      direction: TextDirection.rtl,
      textScale: 1.3,
      onApply: (_) {},
    );
    expect(find.text('خصائص المستند'), findsOneWidget);
    await _enter(tester, 'language', 'ar');
    expect(find.text('لغة المستند'), findsOneWidget);
    await tester.tap(find.text('XMP'));
    await tester.pumpAndSettle();
    expect(find.text('لا يحتوي ملف PDF هذا على بيانات XMP.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
