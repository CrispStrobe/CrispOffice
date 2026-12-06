import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_picture_outline_dialog.dart';
import 'package:quds_office_studio/studio_strings.dart';

void main() {
  testWidgets('insert and drag a wrap point, then apply with Return', (
    tester,
  ) async {
    List<PictureWrapPoint>? result;
    final visual = OfficeVisual(
      kind: OfficeVisualKind.picture,
      width: 100,
      height: 100,
      imageBytes: PngBytes.studioCard(width: 32, height: 32),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showStudioPictureOutlineDialog(
                  context,
                  visual,
                  StudioLanguage.en,
                );
              },
              child: const Text('Open outline'),
            ),
          ),
        ),
      ),
    );
    Future<void> open() async {
      await tester.tap(find.text('Open outline'));
      await tester.pumpAndSettle();
    }

    await open();
    await tester.tap(find.byTooltip('Add point'));
    await tester.pump();
    expect(find.text('2 / 5'), findsOneWidget);
    final rect = tester.getRect(
      find.byKey(const ValueKey('studio-wrap-outline-canvas')),
    );
    final inset = math.min(24.0, rect.shortestSide * .1);
    await tester.dragFrom(
      Offset(rect.center.dx, rect.top + inset),
      const Offset(0, 40),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(result, hasLength(6));
    expect(result![1].x, greaterThan(10800));
    expect(result![1].y, greaterThan(0));
    expect(result!.first, result!.last);

    await open();
    await tester.tapAt(Offset(rect.center.dx, rect.top + inset));
    await tester.pump();
    await tester.tap(find.byTooltip('Remove point'));
    await tester.pump();
    expect(find.text('2 / 4'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(visual.picture.wrapOutline, isNull);
  });
}
