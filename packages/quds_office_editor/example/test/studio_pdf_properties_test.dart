import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

PdfFile _labeledPdf({String userUnit = '2'}) {
  const xmp =
      '<x:xmpmeta xmlns:x="adobe:ns:meta/">'
      '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
      '<rdf:Description rdf:about="" xmlns:pdfuaid="http://www.aiim.org/pdfua/ns/id/" pdfuaid:part="1"/>'
      '</rdf:RDF></x:xmpmeta>';
  final objects = [
    '<</Type/Catalog /Pages 2 0 R /Version /2.0 /Metadata 5 0 R '
        '/PageLabels <</Nums [1 <</P(appendix)>>]>>>>',
    '<</Type/Pages /Kids [3 0 R 4 0 R] /Count 2>>',
    '<</Type/Page /Parent 2 0 R /MediaBox[0 0 300 400]>>',
    '<</Type/Page /Parent 2 0 R /MediaBox[0 0 300 400] '
        '/CropBox[10 20 110 170] /Rotate 90 /UserUnit $userUnit>>',
    '<</Type/Metadata /Subtype/XML /Length ${xmp.length}>>\nstream\n$xmp\nendstream',
  ];
  final writer = StringBuffer('%PDF-1.7\n');
  final offsets = <int>[];
  for (final (index, object) in objects.indexed) {
    offsets.add(writer.length);
    writer.write('${index + 1} 0 obj\n$object\nendobj\n');
  }
  final xref = writer.length;
  writer.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final offset in offsets) {
    writer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  writer.write(
    'trailer\n<</Size ${objects.length + 1} /Root 1 0 R>>\nstartxref\n$xref\n%%EOF\n',
  );
  return PdfFile.open(Uint8List.fromList(ascii.encode(writer.toString())));
}

Future<void> _open(
  WidgetTester tester, {
  PdfFile? file,
  bool canEdit = true,
  int currentPage = 0,
  bool hasUnsavedChanges = false,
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
              currentPage: currentPage,
              hasUnsavedChanges: hasUnsavedChanges,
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
      final languageEditor = find.descendant(
        of: _field('language'),
        matching: find.byType(EditableText),
      );
      expect(
        tester.widget<EditableText>(languageEditor).focusNode.hasFocus,
        isTrue,
      );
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

  testWidgets('details copy includes the actual page geometry and profile', (
    tester,
  ) async {
    final file = _labeledPdf();
    final clipboard = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await _open(tester, file: file, currentPage: 1, hasUnsavedChanges: true);
    expect(find.byTooltip('Dokument.pdf'), findsOneWidget);
    await tester.tap(find.text('File details'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy details'));
    await tester.pumpAndSettle();
    expect(find.text('Details copied'), findsOneWidget);
    for (final line in [
      'PDF version: 2.0',
      'File header version: 1.7',
      'Declared accessibility profile: PDF/UA-1',
      'Document state: Unsaved changes',
      'Original file size: ${file.originalBytes.length} bytes',
      'Current page: appendix (2)',
      'Visible page size: 300 × 200 pt',
      'Paper size: 600 × 800 pt',
      'Page rotation: 90°',
    ]) {
      expect(clipboard.single.split('\n'), contains(line));
    }
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Details copied'), findsNothing);
  });

  testWidgets('copy-restricted PDFs show details without copy actions', (
    tester,
  ) async {
    final bytes = File(
      '../../quds_office_engine/test/fixtures/pdf_security/r6-empty.pdf',
    ).readAsBytesSync();
    final file = PdfFile.open(bytes);
    expect(file.permissions!.canCopy, isFalse);
    await _open(tester, file: file, canEdit: false);
    await tester.tap(find.text('File details'));
    await tester.pumpAndSettle();
    expect(find.text('PDF version'), findsOneWidget);
    expect(find.text('Copy details'), findsNothing);
    expect(find.byType(SelectableText), findsNothing);
    await tester.tap(find.text('XMP'));
    await tester.pumpAndSettle();
    expect(find.text('Copy XMP'), findsNothing);
  });

  testWidgets('invalid page scale leaves physical sizes unspecified', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var copied = '';
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await _open(tester, file: _labeledPdf(userUnit: '-1'), currentPage: 1);
    await tester.tap(find.text('File details'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy details'));
    await tester.pumpAndSettle();
    expect(copied, contains('Current page: appendix (2)'));
    expect(copied, isNot(contains('Visible page size:')));
    expect(copied, isNot(contains('Paper size:')));
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
  });

  testWidgets('reset restores all local edits and clears validation', (
    tester,
  ) async {
    var applied = false;
    await _open(tester, onApply: (_) => applied = true);
    final reset = find.byWidgetPredicate(
      (widget) =>
          widget is IconButton && widget.tooltip == 'Reset metadata edits',
    );
    expect(tester.widget<IconButton>(reset).onPressed, isNull);
    await _enter(tester, 'title', 'Transient title');
    await _enter(tester, 'author', 'Transient author');
    await _enter(tester, 'language', 'bad_tag');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a language tag such as en-US.'), findsOneWidget);
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(find.text('Original PDF'), findsOneWidget);
    expect(find.text('Archiv'), findsOneWidget);
    expect(find.text('Enter a language tag such as en-US.'), findsNothing);
    expect(tester.widget<IconButton>(reset).onPressed, isNull);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(applied, isFalse);
  });

  testWidgets('copy feedback stays on the initiating tab and permits retry', (
    tester,
  ) async {
    final pending = Completer<void>();
    final messenger = tester.binding.defaultBinaryMessenger;
    var requests = 0;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        requests++;
        if (requests == 1) await pending.future;
        if (requests == 2) {
          throw PlatformException(code: 'clipboard-unavailable');
        }
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await _open(tester, file: _archive());
    await tester.tap(find.text('XMP'));
    await tester.pumpAndSettle();
    final copy = find.widgetWithText(TextButton, 'Copy XMP');
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(copy).onPressed, isNull);
    await tester.tap(find.text('File details'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('XMP'));
    await tester.pumpAndSettle();
    pending.complete();
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.text('XMP copied'), findsNothing);
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(find.text('XMP could not be copied.'), findsOneWidget);
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(find.text('XMP copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('XMP copied'), findsNothing);
  });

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
