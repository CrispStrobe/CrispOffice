import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_pdf_forms.dart';

Future<void> _openForm(
  WidgetTester tester,
  List<PdfFormField> fields,
  ValueChanged<Map<String, String>?> onDone,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () async {
              onDone(
                await showStudioPdfForms(
                  context,
                  fields: fields,
                  canEdit: true,
                  t: (en, de, ar) => en,
                ),
              );
            },
            child: const Text('Open form'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open form'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('resets to the authored default and applies with Enter', (
    tester,
  ) async {
    final field = PdfFormField(
      name: 'Person.Name',
      label: 'Preferred name',
      type: 'Tx',
      value: 'Current value',
      defaultValue: 'Default',
      objectId: 7,
    );
    Map<String, String>? edits;
    await _openForm(tester, [field], (value) => edits = value);
    expect(find.text('Preferred name'), findsOneWidget);
    await tester.tap(find.byTooltip('Reset field'));
    await tester.pump();
    expect(find.text('Default'), findsOneWidget);
    await tester.tap(find.byType(TextFormField));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(edits, {'Person.Name': 'Default'});
    expect(field.value, 'Current value');
  });

  testWidgets('filters by alternate name and reveals hidden errors', (
    tester,
  ) async {
    final field = PdfFormField(
      name: 'Field1',
      label: 'Applicant',
      type: 'Tx',
      maxLength: 2,
      objectId: 1,
    );
    Map<String, String>? edits;
    await _openForm(tester, [
      field,
      for (var index = 2; index < 7; index++)
        PdfFormField(name: 'Field$index', type: 'Tx', objectId: index),
    ], (value) => edits = value);
    await tester.enterText(find.byType(TextField).first, 'applicant');
    await tester.pump();
    expect(find.text('Applicant'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'too long');
    await tester.pump();
    expect(find.text('Invalid value.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'field2');
    await tester.pump();
    await tester.tap(find.text('Show fields with errors'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid value.'), findsOneWidget);
    final input = find.byType(TextFormField).first;
    await tester.enterText(input, 'OK');
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(edits, {'Field1': 'OK'});
  });

  testWidgets('reset form stages editable defaults across all fields', (
    tester,
  ) async {
    Map<String, String>? edits;
    await _openForm(tester, [
      PdfFormField(name: 'First', type: 'Tx', value: 'Old', objectId: 1),
      PdfFormField(
        name: 'Second',
        type: 'Tx',
        value: 'Current',
        defaultValue: 'Default',
        objectId: 2,
      ),
      PdfFormField(
        name: 'Read only',
        type: 'Tx',
        value: 'Keep',
        readOnly: true,
        objectId: 3,
      ),
    ], (value) => edits = value);
    await tester.tap(find.text('Reset form'));
    await tester.pump();
    expect(find.text('Default'), findsOneWidget);
    expect(find.text('Old'), findsNothing);
    expect(find.byTooltip('Read only'), findsOneWidget);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(edits, {'First': '', 'Second': 'Default'});
  });

  testWidgets('editable combos accept presets and custom text', (tester) async {
    final field = PdfFormField(
      name: 'Language',
      type: 'Ch',
      fieldFlags: (1 << 17) | (1 << 18),
      options: ['German', 'French'],
      optionValues: ['de', 'fr'],
      value: 'fr',
      objectId: 2,
    );
    Map<String, String>? edits;
    await _openForm(tester, [field], (value) => edits = value);
    await tester.tap(find.byTooltip('Choices'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('German'));
    await tester.pumpAndSettle();
    expect(find.text('de'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'ar');
    await tester.pump();
    await tester.tap(find.byTooltip('Choices'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('German'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(edits, {'Language': 'de'});
  });

  testWidgets(
    'forbidden radio deselection and ambiguous names stay unavailable',
    (tester) async {
      await _openForm(tester, [
        PdfFormField(
          name: 'Radio',
          type: 'Btn',
          fieldFlags: (1 << 14) | (1 << 15),
          exportValue: 'Yes',
          value: 'Yes',
          objectId: 3,
        ),
        for (var index = 4; index <= 5; index++)
          PdfFormField(name: 'Duplicate', type: 'Tx', objectId: index),
      ], (_) {});
      expect(find.byTooltip('Read only'), findsNWidgets(2));
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.text('None'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    },
  );
}
