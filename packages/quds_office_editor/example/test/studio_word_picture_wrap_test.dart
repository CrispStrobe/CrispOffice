import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_picture_wrap.dart';
import 'package:quds_office_studio/studio_strings.dart';

void main() {
  testWidgets('wide wrap grid and narrow menu expose all seven choices', (
    tester,
  ) async {
    final choices = <PictureWrap>[];
    Future<void> show(double width) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: StudioPictureWrap(
                value: PictureWrap.inline,
                language: StudioLanguage.de,
                onChanged: choices.add,
              ),
            ),
          ),
        ),
      ),
    );
    Finder tile(PictureWrap wrap) =>
        find.byKey(ValueKey(('studio-picture-wrap', wrap)));
    await show(265);
    for (final wrap in PictureWrap.values) {
      expect(tile(wrap), findsOneWidget);
    }
    expect(
      tester.getTopLeft(tile(PictureWrap.square)).dy,
      tester.getTopLeft(tile(PictureWrap.through)).dy,
    );
    expect(
      tester.getTopLeft(tile(PictureWrap.topAndBottom)).dy,
      greaterThan(tester.getTopLeft(tile(PictureWrap.square)).dy),
    );
    await tester.tap(tile(PictureWrap.tight));
    await show(172);
    final dropdown = find.byKey(const ValueKey('studio-picture-wrap-dropdown'));
    expect(dropdown, findsOneWidget);
    expect(
      tester.widget<DropdownButton<PictureWrap>>(dropdown).items,
      hasLength(7),
    );
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vor den Text').last);
    expect(choices, [PictureWrap.tight, PictureWrap.inFront]);
    expect(tester.takeException(), isNull);
  });
}
