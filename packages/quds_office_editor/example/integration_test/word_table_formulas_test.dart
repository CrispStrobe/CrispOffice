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

  testWidgets(
    'Studio edits and recalculates table formulas from the Layout ribbon',
    (tester) async {
      final preferences = StudioRibbonPreferences(persist: false);
      addTearDown(preferences.dispose);
      final cells = [
        for (final text in ['2', '3', ''])
          WmlTableCell(
            blocks: [
              WmlParagraph(inlines: [WmlRun(text: text)]),
            ],
          ),
      ];
      final rate = WmlRun(text: '3');
      final source = WmlTable(
        grid: [80],
        rows: [
          WmlTableRow(
            cells: [
              WmlTableCell(
                blocks: [
                  WmlParagraph(
                    inlines: [
                      WmlBookmarkBoundary(
                        id: '1',
                        isStart: true,
                        name: 'Rates',
                      ),
                      WmlBookmarkBoundary(
                        id: '2',
                        isStart: true,
                        name: 'Tax_Rate',
                      ),
                      rate,
                      WmlBookmarkBoundary(id: '2', isStart: false),
                      WmlBookmarkBoundary(id: '1', isStart: false),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      final table = WmlTable(
        grid: [80],
        rows: [
          for (final cell in cells) WmlTableRow(cells: [cell]),
        ],
      );
      final doc = WmlDocument(
        sections: [
          WmlSection(blocks: [source, table]),
        ],
      );
      await tester.pumpWidget(
        QudsOfficeStudioApp(
          home: SuiteWorkspace(
            initialWord: (name: 'Table formulas', document: doc),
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
      word.caret
        ..paragraphIndex = doc.paragraphs.toList().indexOf(
          cells.last.blocks.single as WmlParagraph,
        )
        ..logicalIndex = 0
        ..collapseSelection();
      Future<void> clickCommand(String name) async {
        final command = find.byTooltip(name);
        await Scrollable.ensureVisible(tester.element(command), alignment: 0.5);
        await _frames(tester);
        expect(command.hitTestable(), findsOneWidget);
        await tester.tap(command);
        await _frames(tester);
      }

      await tester.tap(find.byKey(const ValueKey('ribbon-tab-layout')));
      await _frames(tester);
      await clickCommand('Table Formula…');
      const code = r'=SUM(C)+Rates R1C1+Tax_Rate \# "$000.00"';
      expect(
        WordTableFormulas.preview(table, 2, 0, code, document: doc),
        r'$011.00',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Formula'),
        code,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      await _frames(tester);
      expect(WordTableFormulas.field(cells.last)?.text, r'$011.00');

      rate.text = '8';
      await clickCommand('Recalculate Formulas');
      expect(WordTableFormulas.field(cells.last)?.text, r'$021.00');

      final reopened = WordDeserializer().readBytes(word.saveBytes());
      final saved = reopened.sections.single.blocks.whereType<WmlTable>().last;
      final field = WordTableFormulas.field(saved.rows.last.cells.single);
      expect(field?.text, r'$021.00');
      expect(field?.fieldInstruction, code);

      await clickCommand('Table Formula…');
      await tester.enterText(
        find.widgetWithText(TextField, 'Row or column'),
        '1',
      );
      await tester.tap(find.widgetWithText(TextButton, 'Sum column'));
      await _frames(tester);
      const localCode = r'=SUM(R1C1:R2C1) \# "$000.00"';
      expect(find.text(localCode), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      await _frames(tester);
      expect(WordTableFormulas.field(cells.last)?.text, r'$005.00');
      expect(WordTableFormulas.field(cells.last)?.fieldInstruction, localCode);

      await clickCommand('Table Formula…');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Formula'),
        r'=ROUND(SUM(ABOVE)/8,2) \# "000,00%"',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      await _frames(tester);
      expect(WordTableFormulas.field(cells.last)?.text, '063,00%');
      final formulaDocument = WmlDocument(
        sections: [
          WmlSection(blocks: [table]),
        ],
      );
      final odt = OdtDocumentWriter.writeEditableZoteroBytes(formulaDocument);
      final imported = (await tester.runAsync(
        () => OdtDocumentReader.readBytes(odt),
      ))!;
      final importedTable = imported.sections.single.blocks
          .whereType<WmlTable>()
          .single;
      final importedField = WordTableFormulas.field(
        importedTable.rows.last.cells.single,
      );
      expect(importedField?.text, '063,00%');
      expect(
        importedField?.fieldInstruction?.replaceAll(' ', ''),
        r'=ROUND(SUM(A1:A2)/8,2)\#"000,00%"',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await _frames(tester);
    },
  );

  testWidgets('nested Boolean formulas can reference a compound merge in ODT', (
    tester,
  ) async {
    WmlTableCell cell(String text, {WmlVMerge merge = WmlVMerge.none}) =>
        WmlTableCell(
          vMerge: merge,
          blocks: [
            WmlParagraph(inlines: [WmlRun(text: text)]),
          ],
        );
    final formula = cell('');
    final table = WmlTable(
      grid: [65, 75, 110],
      rows: [
        WmlTableRow(
          cells: [
            cell('2', merge: WmlVMerge.restart)..gridSpan = 2,
            cell('4'),
          ],
        ),
        WmlTableRow(
          cells: [
            cell('', merge: WmlVMerge.cont)..gridSpan = 2,
            formula,
          ],
        ),
      ],
    );
    final doc = WmlDocument(
      sections: [
        WmlSection(blocks: [table]),
      ],
    );
    final preferences = StudioRibbonPreferences(persist: false);
    addTearDown(preferences.dispose);
    await tester.pumpWidget(
      QudsOfficeStudioApp(
        home: SuiteWorkspace(
          initialWord: (name: 'Merged cell formula', document: doc),
          ribbonPreferences: preferences,
          settingsStore: StudioSettingsStore(
            backend: MemoryStudioSettingsBackend(),
          ),
        ),
      ),
    );
    await _frames(tester);
    final word = tester.widget<QudsWordEditor>(find.byType(QudsWordEditor));
    word.controller.caret
      ..paragraphIndex = doc.paragraphs.toList().indexOf(
        formula.blocks.single as WmlParagraph,
      )
      ..logicalIndex = 0
      ..collapseSelection();
    await tester.tap(find.byKey(const ValueKey('ribbon-tab-layout')));
    await _frames(tester);
    final command = find.byTooltip('Table Formula…');
    await Scrollable.ensureVisible(tester.element(command), alignment: 0.5);
    await _frames(tester);
    await tester.tap(command);
    await _frames(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Formula'),
      '=AND(OR(C1+2<3*3,0),NOT(B2<>2))',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
    await _frames(tester);
    expect(WordTableFormulas.field(formula)?.text, '1');

    final odt = OdtDocumentWriter.writeBytes(doc);
    final reopened = (await tester.runAsync(
      () => OdtDocumentReader.readBytes(odt),
    ))!;
    final saved = reopened.sections.single.blocks.whereType<WmlTable>().single;
    expect(saved.rows.last.cells.first.vMerge, WmlVMerge.cont);
    expect(
      WordTableFormulas.field(saved.rows.last.cells.last)?.fieldInstruction,
      '=AND(OR((C1 + 2)<(3 * 3),0),NOT((A1)<>(2)))',
    );
    final source = saved.rows.first.cells.last.blocks.single as WmlParagraph;
    (source.inlines.single as WmlRun).text = '12';
    expect(WordTableFormulas.refresh(reopened), isTrue);
    expect(WordTableFormulas.field(saved.rows.last.cells.last)?.text, '0');
    await tester.pumpWidget(const SizedBox.shrink());
    await _frames(tester);
  });
}
