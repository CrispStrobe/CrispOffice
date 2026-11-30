import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/main.dart';
import 'package:quds_office_studio/studio_ribbon_preferences.dart';
import 'package:quds_office_studio/studio_settings.dart';
import 'package:quds_office_studio/suite_workspace.dart';

Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Studio applies relative width and accessible table metadata', (
    tester,
  ) async {
    final preferences = StudioRibbonPreferences(persist: false);
    addTearDown(preferences.dispose);
    final table = WmlTable(
      grid: [72, 108],
      rows: [
        WmlTableRow(
          cells: [
            for (final text in ['Region', 'Units'])
              WmlTableCell(
                blocks: [
                  WmlParagraph(inlines: [WmlRun(text: text)]),
                ],
              ),
          ],
        ),
      ],
    );
    final section = WmlSection(blocks: [table]);
    await tester.pumpWidget(
      QudsOfficeStudioApp(
        home: SuiteWorkspace(
          initialWord: (
            name: 'Table properties',
            document: WmlDocument(sections: [section]),
          ),
          ribbonPreferences: preferences,
          settingsStore: StudioSettingsStore(
            backend: MemoryStudioSettingsBackend(),
          ),
        ),
      ),
    );
    await _frames(tester);
    final word = tester
        .widget<QudsWordEditor>(find.byType(QudsWordEditor))
        .controller;
    await tester.tap(find.byKey(const ValueKey('ribbon-tab-layout')));
    await _frames(tester);
    final tableLayout = find.byTooltip('Table Layout…');
    await tester.ensureVisible(tableLayout);
    await tester.tap(tableLayout);
    await _frames(tester);

    for (final (label, text) in [
      ('Relative width (%)', '50'),
      ('Table title', 'Regional totals'),
      ('Table description', 'Units by region'),
    ]) {
      final field = find.widgetWithText(TextFormField, label);
      await tester.ensureVisible(field);
      await tester.enterText(field, text);
    }
    await tester.tap(find.text('Apply'));
    await _frames(tester);
    final widths = word.displayedTableGridWidths(table);
    expect(widths[0] + widths[1], closeTo(section.contentWidth / 2, 0.01));
    expect(widths[0] / widths[1], closeTo(2 / 3, 0.001));
    final reopened = WordDeserializer().readBytes(word.saveBytes());
    final props = reopened.sections.single.blocks
        .whereType<WmlTable>()
        .single
        .properties;
    expect(props.preferredWidthPercent, 50);
    expect(props.title, 'Regional totals');
    expect(props.description, 'Units by region');

    await tester.pumpWidget(const SizedBox.shrink());
    await _frames(tester);
  });
}
