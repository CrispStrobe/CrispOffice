import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  testWidgets('Studio converts text and tables through the Documents ribbon', (
    tester,
  ) async {
    final preferences = StudioRibbonPreferences(persist: false);
    addTearDown(preferences.dispose);
    final document = WmlDocument(
      sections: [
        WmlSection(
          blocks: [
            WmlParagraph(inlines: [WmlRun(text: 'Name\tCity')]),
            WmlParagraph(inlines: [WmlRun(text: 'Ada\tZürich')]),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      QudsOfficeStudioApp(
        home: SuiteWorkspace(
          initialWord: (name: 'Conversion', document: document),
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
    word.selectAll();
    await tester.tap(find.byKey(const ValueKey('ribbon-tab-insert')));
    await _frames(tester);
    final tableMenu = find.byKey(
      const ValueKey('ribbon-menu-word-insert-table'),
    );
    await tester.ensureVisible(tableMenu);
    await tester.tap(tableMenu);
    await _frames(tester);
    await tester.tap(
      find.widgetWithText(MenuItemButton, 'Convert Text to Table…'),
    );
    await _frames(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _frames(tester);

    final table = word.document.sections.single.blocks
        .whereType<WmlTable>()
        .single;
    expect(table.rows.length, 2);
    expect(table.grid.length, 2);
    expect(word.tableAtCaret?.table, same(table));

    await tester.tap(find.byKey(const ValueKey('ribbon-tab-layout')));
    await _frames(tester);
    final asText = find.byTooltip('Convert Table to Text…');
    await tester.ensureVisible(asText);
    await tester.tap(asText);
    await _frames(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _frames(tester);
    expect(word.document.paragraphs.map((p) => p.text), [
      'Name\tCity',
      'Ada\tZürich',
    ]);
    expect(word.document.sections.single.blocks.whereType<WmlTable>(), isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await _frames(tester);
  });
}
