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

  testWidgets('Studio edits table width, metadata, and conditional styling', (
    tester,
  ) async {
    final preferences = StudioRibbonPreferences(persist: false);
    addTearDown(preferences.dispose);
    final package = OpcPackage.create(OpcPackageKind.word);
    package
        .createPart(
          '/word/theme/theme1.xml',
          'application/vnd.openxmlformats-officedocument.theme+xml',
        )
        .writeText(
          '<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
          '<a:themeElements><a:clrScheme><a:accent1><a:srgbClr val="0000FF"/>'
          '</a:accent1></a:clrScheme></a:themeElements></a:theme>',
        );
    package
        .createPart('/word/styles.xml', OfficeContentTypes.wordStyles)
        .writeText(
          '<w:styles xmlns:w="${OfficeNamespaces.w}">'
          '<w:style w:type="table" w:styleId="RegionalTotals">'
          '<w:name w:val="Regional Totals"/><w:tblStylePr w:type="firstRow">'
          '<w:rPr><w:b/></w:rPr>'
          '<w:tcPr><w:shd w:val="clear" w:fill="228844"/></w:tcPr>'
          '</w:tblStylePr></w:style></w:styles>',
        );
    package
        .relationshipsFor('/word/document.xml')
        .add(type: RelationshipTypes.styles, target: 'styles.xml');
    package
        .getPart('/word/document.xml')!
        .writeText(
          '<w:document xmlns:w="${OfficeNamespaces.w}"><w:body><w:tbl>'
          '<w:tblPr><w:tblStyle w:val="RegionalTotals"/>'
          '<w:tblLook w:val="0420"/></w:tblPr>'
          '<w:tblGrid><w:gridCol w:w="1440"/><w:gridCol w:w="2160"/></w:tblGrid>'
          '<w:tr>${['Region', 'Units'].map((text) => '<w:tc><w:p><w:r><w:t>$text</w:t></w:r></w:p></w:tc>').join()}'
          '</w:tr></w:tbl></w:body></w:document>',
        );
    final document = WordDeserializer().read(package);
    final section = document.sections.single;
    final table = section.blocks.whereType<WmlTable>().single;
    final cell = table.rows.single.cells.first;
    final heading =
        (cell.blocks.single as WmlParagraph).inlines.single as WmlRun;
    expect(heading.properties.bold, isTrue);
    expect(cell.fillColor, '228844');
    await tester.pumpWidget(
      QudsOfficeStudioApp(
        home: SuiteWorkspace(
          initialWord: (name: 'Table properties', document: document),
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
    word.insertTableRowAt(table, 0);
    await _frames(tester);
    expect(heading.properties.bold, isFalse);
    expect(cell.fillColor, isNull);
    final firstCell = table.rows.first.cells.first;
    final blank =
        (firstCell.blocks.single as WmlParagraph).inlines.single as WmlRun;
    expect(blank.properties.bold, isTrue);
    expect(firstCell.fillColor, '228844');
    word.undo();
    await _frames(tester);
    expect(heading.properties.bold, isTrue);
    expect(cell.fillColor, '228844');

    await tester.tap(find.byKey(const ValueKey('ribbon-tab-layout')));
    await _frames(tester);
    final tableLayout = find.byTooltip('Table Layout…');
    await tester.ensureVisible(tableLayout);
    await tester.tap(tableLayout);
    await _frames(tester);

    final firstRow = find.widgetWithText(CheckboxListTile, 'First row');
    await Scrollable.ensureVisible(tester.element(firstRow), alignment: 0.5);
    await _frames(tester);
    expect(firstRow.hitTestable(), findsOneWidget);
    await tester.tap(firstRow);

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
    expect(heading.properties.bold, isFalse);
    expect(cell.fillColor, isNull);
    final widths = word.displayedTableGridWidths(table);
    expect(widths[0] + widths[1], closeTo(section.contentWidth / 2, 0.01));
    expect(widths[0] / widths[1], closeTo(2 / 3, 0.001));
    final reopened = WordDeserializer().readBytes(word.saveBytes());
    final props = reopened.sections.single.blocks
        .whereType<WmlTable>()
        .single
        .properties;
    expect(props.styleLook.firstRow, isFalse);
    expect(props.preferredWidthPercent, 50);
    expect(props.title, 'Regional totals');
    expect(props.description, 'Units by region');

    final gallery = find.byTooltip('Table Styles…');
    await Scrollable.ensureVisible(tester.element(gallery), alignment: 0.5);
    await _frames(tester);
    expect(gallery.hitTestable(), findsOneWidget);
    await tester.tap(gallery);
    await _frames(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Ocean'));
    await _frames(tester);
    expect(table.properties.styleId, WordTableStylePreset.ocean.id);
    expect(table.properties.preferredWidthPercent, 50);
    // The existing look has First row disabled and starts a band at row one.
    expect(cell.fillColor, 'ECF6FC');
    final styled = WordDeserializer().readBytes(word.saveBytes());
    final styledTable = styled.sections.single.blocks
        .whereType<WmlTable>()
        .single;
    expect(styledTable.rows.single.cells.first.fillColor, 'ECF6FC');
    await tester.tap(gallery);
    await _frames(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Regional Totals'));
    await _frames(tester);
    expect(table.properties.styleId, 'RegionalTotals');
    expect(cell.fillColor, isNull);
    word.undo();
    expect(table.properties.styleId, WordTableStylePreset.ocean.id);
    expect(cell.fillColor, 'ECF6FC');
    word.undo();
    expect(table.properties.styleId, 'RegionalTotals');
    expect(cell.fillColor, isNull);

    await tester.tap(gallery);
    await _frames(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Theme accent 1'));
    await _frames(tester);
    expect(table.properties.styleId, WordTableStylePreset.accent1.id);
    expect(cell.fillColor, 'D2D2FF');
    final themeSaved = WordDeserializer().readBytes(word.saveBytes());
    final themeTable = themeSaved.sections.single.blocks
        .whereType<WmlTable>()
        .single;
    expect(themeTable.rows.single.cells.first.fillColor, 'D2D2FF');
    word.undo();
    expect(cell.fillColor, isNull);

    Future<void> tapAutoFit(String name) async {
      final button = find.byTooltip(name);
      await Scrollable.ensureVisible(tester.element(button), alignment: 0.5);
      await _frames(tester);
      expect(button.hitTestable(), findsOneWidget);
      await tester.tap(button.hitTestable());
      await _frames(tester);
    }

    await tapAutoFit('Window');
    expect(table.properties.preferredWidthPercent, 100);
    expect(WordTable.gridWidth(table), closeTo(section.contentWidth, 0.01));
    await tapAutoFit('Fixed');
    expect(table.properties.fixedLayout, isTrue);
    expect(table.properties.preferredWidthPercent, isNull);
    await tapAutoFit('Contents');
    expect(table.properties.fixedLayout, isFalse);
    expect(WordTable.gridWidth(table), lessThan(section.contentWidth / 2));
    final contentFit = WordDeserializer()
        .readBytes(word.saveBytes())
        .sections
        .single
        .blocks
        .whereType<WmlTable>()
        .single;
    expect(contentFit.properties.fixedLayout, isFalse);
    expect(contentFit.properties.reflowsToContents, isTrue);
    expect(
      WordTable.gridWidth(contentFit),
      closeTo(WordTable.gridWidth(table), 0.05),
    );
    final narrow = WordTable.gridWidth(table);
    word.caret
      ..paragraphIndex = 0
      ..logicalIndex = 0
      ..collapseSelection();
    word.insertText('Quarterly sales overview ');
    await _frames(tester);
    expect(WordTable.gridWidth(table), greaterThan(narrow));
    word.undo();
    await _frames(tester);
    expect(WordTable.gridWidth(table), closeTo(narrow, .05));
    word.undo();
    expect(table.properties.fixedLayout, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await _frames(tester);
  });
}
