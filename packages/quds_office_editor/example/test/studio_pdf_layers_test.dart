import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_pdf_layers.dart';

import 'support/pdf_interactive_fixture.dart';

Future<void> _open(WidgetTester tester, PdfViewerController controller) async {
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () => showStudioPdfLayers(
              context,
              controller: controller,
              t: (en, de, ar) => en,
            ),
            child: const Text('Open layers'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open layers'));
  await tester.pumpAndSettle();
}

final _chooser = find.byKey(const ValueKey('pdf-layer-configurations'));

Finder _layer(String label) => find.widgetWithText(CheckboxListTile, label);

Future<void> _choose(WidgetTester tester, String option) async {
  await tester.tap(_chooser);
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).hitTestable().last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('configuration switches update page text and preserve revision', (
    tester,
  ) async {
    final bytes = interactivePdfFixture(
      alternateLayers: '''
      /Configs [
        << /Name (Details only) /Creator (Fixture author) /BaseState /OFF /ON [10 0 R] >>
        << /Name (Locked details) /BaseState /OFF /ON [10 0 R]
           /Locked [10 0 R] /RBGroups [[10 0 R 11 0 R]] >>
        << /Name (Empty controls) /Order [] >>
      ]
    ''',
    );
    final controller = PdfEditorController.fromBytes(bytes);
    final revision = controller.contentRevision;
    await _open(tester, controller);
    expect(controller.lists.first.plainText, contains('FIXED MARK'));
    await _choose(tester, 'Details only');
    expect(controller.lists.first.plainText, contains('DETAIL MARK'));
    expect(controller.lists.first.plainText, isNot(contains('FIXED MARK')));
    expect(find.byTooltip('Details only · Fixture author'), findsWidgets);
    await tester.tap(_layer('Details'));
    await tester.pumpAndSettle();
    expect(controller.lists.first.plainText, isNot(contains('DETAIL MARK')));
    await tester.tap(find.text('Reset visibility'));
    await tester.pumpAndSettle();
    expect(controller.lists.first.plainText, contains('DETAIL MARK'));
    await _choose(tester, 'Locked details');
    expect(
      tester.widget<CheckboxListTile>(_layer('Details')).onChanged,
      isNull,
    );
    expect(
      tester.widget<CheckboxListTile>(_layer('Fixed layer')).onChanged,
      isNull,
    );
    expect(find.text('Conflicts with a locked layer'), findsOneWidget);
    await _choose(tester, 'Empty controls');
    expect(
      find.text('No layer controls in this configuration'),
      findsOneWidget,
    );
    await _choose(tester, 'Document default');
    expect(controller.lists.first.plainText, contains('FIXED MARK'));
    expect(controller.lists.first.plainText, isNot(contains('DETAIL MARK')));
    expect(controller.contentRevision, revision);
    expect(controller.canUndo, isFalse);
    expect(controller.saveBytes(), bytes);
  });

  testWidgets('the layer hierarchy collapses and search reveals its matches', (
    tester,
  ) async {
    final file = PdfFile.open(
      interactivePdfFixture(layerOrder: '[(Overlays) 10 0 R [11 0 R]]'),
    );
    final controller = PdfViewerController(file: file);
    await _open(tester, controller);
    expect(find.text('Overlays'), findsOneWidget);
    expect(_layer('Details'), findsOneWidget);
    expect(_layer('Fixed layer'), findsOneWidget);
    await tester.tap(find.byTooltip('Collapse layers').last);
    await tester.pumpAndSettle();
    expect(_layer('Fixed layer'), findsNothing);
    expect(_layer('Details'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'FIXED');
    await tester.pumpAndSettle();
    expect(_layer('Fixed layer'), findsOneWidget);
    expect(find.text('Overlays'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'nonexistent');
    await tester.pumpAndSettle();
    expect(find.text('No matching layers'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Overlays');
    await tester.pumpAndSettle();
    expect(_layer('Details'), findsOneWidget);
    expect(_layer('Fixed layer'), findsOneWidget);
  });
}
