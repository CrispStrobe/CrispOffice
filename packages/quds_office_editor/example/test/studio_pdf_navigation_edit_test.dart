import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_studio/studio_pdf_navigation_edit.dart';

String _english(String en, String _, String _) => en;
String _arabic(String _, String _, String ar) => ar;

Future<void> _open<T>(
  WidgetTester tester,
  Future<T?> Function(BuildContext) dialog,
  ValueChanged<T?> done, {
  TextDirection direction = TextDirection.ltr,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) =>
          Directionality(textDirection: direction, child: child!),
      home: Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () async => done(await dialog(context)),
            child: const Text('Open editor'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open editor'));
  await tester.pumpAndSettle();
}

Finder _field(String key) => find.byKey(ValueKey(key));

Future<void> _pick(WidgetTester tester, String field, String label) async {
  await tester.ensureVisible(_field(field));
  await tester.tap(_field(field));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String field, String value) async {
  await tester.ensureVisible(_field(field));
  await tester.enterText(_field(field), value);
  await tester.pumpAndSettle();
}

Future<void> _submit(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a new bookmark captures the current view on Enter', (
    tester,
  ) async {
    StudioPdfBookmarkEdit? edit;
    await _open(
      tester,
      (context) => showStudioPdfBookmarkEditor(
        context,
        pageCount: 6,
        currentPage: 3,
        t: _english,
      ),
      (result) => edit = result,
    );
    expect(find.text('Add bookmark'), findsOneWidget);
    expect(find.text('Current view'), findsOneWidget);
    await _enter(tester, 'pdf-bookmark-title', '   Anlage ملحق   ');
    await _submit(tester);
    expect(edit, (
      title: 'Anlage ملحق',
      pageIndex: 3,
      isOpen: true,
      keepDestination: false,
      captureCurrentView: true,
    ));
  });

  testWidgets(
    'renaming an existing bookmark explicitly keeps its destination',
    (tester) async {
      StudioPdfBookmarkEdit? edit;
      await _open(
        tester,
        (context) => showStudioPdfBookmarkEditor(
          context,
          pageCount: 4,
          currentPage: 0,
          t: _english,
          initialTitle: 'External reference',
          initialOpen: false,
          hasChildren: true,
        ),
        (result) => edit = result,
      );
      expect(find.text('Keep existing destination'), findsOneWidget);
      await _enter(tester, 'pdf-bookmark-title', 'References');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(edit, (
        title: 'References',
        pageIndex: null,
        isOpen: false,
        keepDestination: true,
        captureCurrentView: false,
      ));
    },
  );

  testWidgets('thumbnail bookmark preselects a page and validates its target', (
    tester,
  ) async {
    StudioPdfBookmarkEdit? edit;
    await _open(
      tester,
      (context) => showStudioPdfBookmarkEditor(
        context,
        pageCount: 4,
        currentPage: 2,
        t: _english,
        canCaptureCurrentView: false,
      ),
      (result) => edit = result,
    );
    expect(find.text('Physical page number'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    await _pick(tester, 'pdf-bookmark-target', 'Physical page number');
    expect(find.text('Current view'), findsNothing);
    await _enter(tester, 'pdf-bookmark-page', '0');
    await _submit(tester);
    expect(edit, isNull);
    expect(find.text('Enter a title.'), findsOneWidget);
    expect(find.text('Enter a page from 1 to 4.'), findsOneWidget);
    await _enter(tester, 'pdf-bookmark-title', 'Appendix');
    await _enter(tester, 'pdf-bookmark-page', '٣');
    await _submit(tester);
    expect(edit, (
      title: 'Appendix',
      pageIndex: 2,
      isOpen: true,
      keepDestination: false,
      captureCurrentView: false,
    ));
  });

  testWidgets('an untargeted heading can start collapsed', (tester) async {
    StudioPdfBookmarkEdit? edit;
    await _open(
      tester,
      (context) => showStudioPdfBookmarkEditor(
        context,
        pageCount: 4,
        currentPage: 0,
        t: _english,
      ),
      (result) => edit = result,
    );
    await _pick(tester, 'pdf-bookmark-target', 'Heading without a destination');
    await _enter(tester, 'pdf-bookmark-title', 'Appendices');
    await tester.tap(find.text('Expand children by default'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(edit, (
      title: 'Appendices',
      pageIndex: null,
      isOpen: false,
      keepDestination: false,
      captureCurrentView: false,
    ));
  });

  testWidgets(
    'a numbering range validates physical pages and returns a Roman pattern',
    (tester) async {
      StudioPdfPageLabelsEdit? edit;
      await _open(
        tester,
        (context) => showStudioPdfPageLabelsEditor(
          context,
          pageCount: 10,
          currentPage: 1,
          t: _english,
        ),
        (result) => edit = result,
      );
      await _enter(tester, 'pdf-labels-first', '4');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(edit, isNull);
      expect(find.text('Use the first page or a later page.'), findsOneWidget);
      await _enter(tester, 'pdf-labels-last', '8');
      await _pick(tester, 'pdf-labels-style', 'Roman (i, ii, iii)');
      await _enter(tester, 'pdf-labels-prefix', 'ملحق ');
      await _enter(tester, 'pdf-labels-start', '249998');
      await _submit(tester);
      expect(edit, isNull);
      expect(find.text('The last label number is too large.'), findsOneWidget);
      await _enter(tester, 'pdf-labels-start', '4');
      await _submit(tester);
      expect(edit?.firstPage, 3);
      expect(edit?.lastPage, 7);
      expect(edit?.style, StudioPdfPageLabelStyle.lowerRoman);
      expect(edit?.prefix, 'ملحق ');
      expect(edit?.startNumber, 4);
    },
  );

  testWidgets(
    'resetting an existing range removes the prefix and starting ordinal',
    (tester) async {
      StudioPdfPageLabelsEdit? edit;
      await _open(
        tester,
        (context) => showStudioPdfPageLabelsEditor(
          context,
          pageCount: 10,
          currentPage: 3,
          t: _english,
          initialRange: const StudioPdfPageLabelsEdit(
            firstPage: 0,
            lastPage: 5,
            style: StudioPdfPageLabelStyle.upperLetters,
            prefix: 'Sect ',
            startNumber: 8,
          ),
        ),
        (result) => edit = result,
      );
      expect(find.text('Sect '), findsOneWidget);
      expect(find.text('Letters (A, B, C)'), findsOneWidget);
      await _pick(tester, 'pdf-labels-style', 'Reset to physical numbers');
      expect(_field('pdf-labels-prefix'), findsNothing);
      expect(_field('pdf-labels-start'), findsNothing);
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(edit?.firstPage, 0);
      expect(edit?.lastPage, 5);
      expect(edit?.style, StudioPdfPageLabelStyle.physical);
      expect(edit?.prefix, '');
      expect(edit?.startNumber, 1);
    },
  );

  testWidgets('fixed Unicode labels work in a narrow Arabic dialog', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    StudioPdfPageLabelsEdit? edit;
    await _open(
      tester,
      (context) => showStudioPdfPageLabelsEditor(
        context,
        pageCount: 10,
        currentPage: 2,
        t: _arabic,
        initialLabel: 'ملحق',
      ),
      (result) => edit = result,
      direction: TextDirection.rtl,
    );
    expect(find.text('ترقيم الصفحات'), findsOneWidget);
    expect(find.text('تسمية ثابتة'), findsOneWidget);
    expect(_field('pdf-labels-start'), findsNothing);
    await _enter(tester, 'pdf-labels-prefix', 'ملحق (ب)');
    await _submit(tester);
    expect(edit?.firstPage, 2);
    expect(edit?.lastPage, 2);
    expect(edit?.style, StudioPdfPageLabelStyle.prefixOnly);
    expect(edit?.prefix, 'ملحق (ب)');
    expect(tester.takeException(), isNull);
  });
}
