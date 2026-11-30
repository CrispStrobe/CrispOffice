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

  testWidgets('Studio fits and pads table cell text through the ribbon', (
    tester,
  ) async {
    final preferences = StudioRibbonPreferences(persist: false);
    addTearDown(preferences.dispose);
    const text = 'Fitted text occupies a single line';
    final paragraph = WmlParagraph(inlines: [WmlRun(text: text)]);
    final cell = WmlTableCell(blocks: [paragraph]);
    final table = WmlTable(
      grid: [86],
      rows: [
        WmlTableRow(cells: [cell]),
      ],
    );
    final document = WmlDocument(
      sections: [
        WmlSection(blocks: [table]),
      ],
    );
    await tester.pumpWidget(
      QudsOfficeStudioApp(
        home: SuiteWorkspace(
          initialWord: (name: 'Fit text', document: document),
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
    Iterable<LaidOutLine> textLines() => word.documentLaidOut.pages
        .expand((page) => page.lines)
        .where((line) => identical(line.sourceParagraph, paragraph));
    expect(textLines().length, greaterThan(1));

    await tester.tap(find.byKey(const ValueKey('ribbon-tab-layout')));
    await _frames(tester);
    final cellLayout = find.byTooltip('Cell Layout…');
    await tester.ensureVisible(cellLayout);
    await tester.tap(cellLayout);
    await _frames(tester);
    final fit = find.widgetWithText(
      DropdownButtonFormField<String>,
      'Fit text to cell',
    );
    await tester.ensureVisible(fit);
    await tester.tap(fit);
    await _frames(tester);
    await tester.tap(find.text('Fit text').last);
    await _frames(tester);
    for (final (label, text) in [('Left', '14'), ('Top', '7')]) {
      final padding = find.widgetWithText(TextFormField, label);
      await tester.ensureVisible(padding);
      await tester.enterText(padding, text);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _frames(tester);

    expect(cell.fitsText, isTrue);
    expect(cell.padding?.left, 14);
    expect(cell.padding?.top, 7);
    expect(textLines().single.horizontalScale, inExclusiveRange(0, 1));
    final reopened = WordDeserializer().readBytes(word.saveBytes());
    final saved = reopened.sections.single.blocks.whereType<WmlTable>().single;
    expect(saved.rows.single.cells.single.fitsText, isTrue);
    expect(reopened.paragraphs.single.text, text);
    final odt = OdtDocumentWriter.writeBytes(reopened);
    final fromOdt = (await tester.runAsync(
      () => OdtDocumentReader.readBytes(odt),
    ))!;
    final tableFromOdt = fromOdt.sections.single.blocks
        .whereType<WmlTable>()
        .single;
    final insets = tableFromOdt.rows.single.cells.single.resolveInsets(
      tableFromOdt.properties.cellInsets,
    );
    expect(
      (insets.left, insets.top, insets.right, insets.bottom),
      (14, 7, 4, 4),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await _frames(tester);
  });
}
