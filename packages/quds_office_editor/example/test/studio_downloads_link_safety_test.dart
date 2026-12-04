import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_studio/studio_downloads_manager.dart';

import 'support/studio_download_fakes.dart';

void main() {
  testWidgets('Downloads exposes link safety independently of dictionaries', (
    tester,
  ) async {
    final dictionaries = FakeDictionaries();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudioDownloadsManager(
            hunspell: dictionaries,
            morphology: FakeMorphology(),
            spacy: FakeModels(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final section = find.byKey(
      const PageStorageKey<String>('downloads-section-link-safety'),
    );
    await tester.ensureVisible(section);
    await tester.tap(section);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Built-in protection'), findsOneWidget);
    expect(find.widgetWithText(SwitchListTile, 'Link safety'), findsOneWidget);
    expect(dictionaries.calls, ['refresh']);
  });
}
