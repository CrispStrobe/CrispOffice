import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_chrome.dart';
import 'package:quds_office_studio/studio_ribbon_preferences.dart';
import 'package:quds_office_studio/suite_workspace.dart';

Finder _key(String value) => find.byKey(ValueKey(value));

Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

Future<WordEditorController> _studio(WidgetTester tester) async {
  final preferences = StudioRibbonPreferences(persist: false);
  await tester.binding.setSurfaceSize(const Size(1440, 1000));
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await _frames(tester);
    preferences.dispose();
    await tester.binding.setSurfaceSize(null);
  });
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(fontFamily: 'Liberation Sans'),
      home: SuiteWorkspace(ribbonPreferences: preferences),
    ),
  );
  await _frames(tester);
  final word = tester
      .widget<QudsWordEditor>(find.byType(QudsWordEditor))
      .controller;
  word.proofing.enabled = false;
  word.document = WmlDocument.empty(text: 'Heading');
  word.commands.clear();
  word.refresh();
  await _frames(tester);
  await tester.tap(_key('ribbon-tab-layout'));
  await _frames(tester);
  return word;
}

Future<void> _choose(WidgetTester tester, String menu, String label) async {
  final finder = _key('ribbon-menu-$menu');
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.descendant(
        of: find.byType(StudioRibbonStrip),
        matching: find.byType(Scrollable),
      ),
    );
  }
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await _frames(tester);
  final choice = find.widgetWithText(MenuItemButton, label);
  await tester.ensureVisible(choice);
  await tester.tap(choice);
  await _frames(tester);
}

void main() {
  testWidgets('a menu sets the lines on each side and the shading', (
    tester,
  ) async {
    final word = await _studio(tester);
    WmlParagraphProps look() => word.activeParagraphProperties;

    await _choose(tester, 'paragraph-borders', 'Below');
    expect(WordParagraphBorders.named(look().borders!).single.$1, 'bottom');
    await _choose(tester, 'paragraph-borders', 'Above');
    expect(
      [
        for (final (side, _) in WordParagraphBorders.named(look().borders!))
          side,
      ],
      ['top', 'bottom'],
    );
    await _choose(tester, 'paragraph-borders', 'Below');
    expect(WordParagraphBorders.named(look().borders!).single.$1, 'top');
    await _choose(tester, 'paragraph-borders', 'Box');
    expect(WordParagraphBorders.named(look().borders!), hasLength(4));
    await _choose(tester, 'paragraph-borders', 'No border');
    expect(look().borders, isNull);

    await _choose(tester, 'paragraph-shading', 'Light blue');
    expect(look().shadingFill, 'DEEAF6');
    await _choose(tester, 'paragraph-shading', 'None');
    expect(look().shadingFill, isNull);
  });

  testWidgets('a dialog sets style, width and color of the lines', (
    tester,
  ) async {
    final word = await _studio(tester);
    WmlParagraphBorders? borders() => word.activeParagraphProperties.borders;

    Future<void> tap(String key) async {
      await tester.ensureVisible(_key(key));
      await tester.pump();
      await tester.tap(_key(key));
      await _frames(tester);
    }

    Future<void> pick(String field, String label) async {
      final button = find.byWidgetPredicate(
        (widget) =>
            widget.key is ValueKey<(String, Object)> &&
            (widget.key! as ValueKey<(String, Object)>).value.$1 == field,
      );
      await tester.ensureVisible(button);
      await tester.tap(button);
      await _frames(tester);
      await tester.tap(find.text(label).last);
      await _frames(tester);
    }

    await _choose(tester, 'paragraph-borders', 'Borders and shading…');
    await tap('word-borders-bottom');
    await pick('word-borders-style', 'Double');
    await pick('word-borders-width', '1.5 pt');
    await tap('word-borders-color-C00000');
    await tap('word-borders-shade-F2F2F2');
    expect(borders(), isNull, reason: 'nothing changes before Apply');
    await tap('word-borders-apply');
    final line = borders()!.bottom!;
    expect(
      [line.style, line.width, line.color, line.space],
      ['double', 1.5, 'C00000', 1],
    );
    expect(WordParagraphBorders.named(borders()!), hasLength(1));
    expect(word.activeParagraphProperties.shadingFill, 'F2F2F2');

    // A change belongs to one line, if that is chosen.
    await _choose(tester, 'paragraph-borders', 'Above');
    await _choose(tester, 'paragraph-borders', 'Borders and shading…');
    await tap('word-borders-edited');
    await tester.tap(find.text('Above').last);
    await _frames(tester);
    await tap('word-borders-color-000000');
    await tap('word-borders-apply');
    expect(
      [borders()!.top!.color, borders()!.bottom!.color],
      ['000000', 'C00000'],
    );

    word.undo();
    expect(borders()!.top!.color, 'C00000');
  });
}
