import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_studio/studio_command_search.dart';
import 'package:quds_office_studio/studio_shortcuts.dart';
import 'package:quds_office_studio/studio_strings.dart';

void main() {
  for (final language in StudioLanguage.values) {
    testWidgets('command search works in a narrow window in ${language.name}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 300));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showDialog<String>(
                    context: context,
                    builder: (_) => Directionality(
                      textDirection: language == StudioLanguage.ar
                          ? TextDirection.rtl
                          : TextDirection.ltr,
                      child: StudioCommandSearch(
                        strings: StudioStrings(language),
                        actions: StudioShortcutCatalog.actions,
                        bindings: StudioShortcutCatalog.menuBindings(
                          {},
                          mac: false,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Search'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'ctrl+shift+s');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('command-file.saveAs')));
      await tester.pumpAndSettle();
      expect(result, 'file.saveAs');
    });
  }
}
