import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_studio/studio_pdf_navigation_menu.dart';

const _trigger = Key('pdf-navigation-target');
const _menu = Key('office-context-menu');

Widget _host(void Function(BuildContext, Offset) open) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: Builder(
        builder: (context) => GestureDetector(
          key: _trigger,
          behavior: HitTestBehavior.opaque,
          onSecondaryTapDown: (details) =>
              open(context, details.globalPosition),
          child: const SizedBox(width: 40, height: 40),
        ),
      ),
    ),
  ),
);

Future<void> _rightClick(WidgetTester tester) async {
  await tester.tap(
    find.byKey(_trigger),
    buttons: kSecondaryMouseButton,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  expect(find.byKey(_menu), findsOneWidget);
}

void main() {
  testWidgets('bookmark context copies its title and exact local view', (
    tester,
  ) async {
    final clipboard = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      _host((context, position) {
        showStudioPdfNavigationMenu(
          context: context,
          globalPosition: position,
          t: (en, de, ar) => en,
          pageIndex: 2,
          bookmark: true,
          bookmarkTitle: 'Quoted appendix',
          bookmarkLocation: '#page=3&zoom=125,40,70',
        );
      }),
    );
    for (final label in ['Copy bookmark title', 'Copy bookmark location']) {
      await _rightClick(tester);
      await tester.tap(find.text(label));
      await tester.pump();
    }
    expect(clipboard, ['Quoted appendix', '#page=3&zoom=125,40,70']);
  });

  testWidgets(
    'thumbnail menu navigates and copies the number, label and location',
    (tester) async {
      final clipboard = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      var navigations = 0;
      var dismissals = 0;
      await tester.pumpWidget(
        _host((context, position) {
          showStudioPdfNavigationMenu(
            context: context,
            globalPosition: position,
            t: (en, de, ar) => en,
            pageIndex: 2,
            pageLabel: 'ملحق iv',
            onGoTo: () => navigations++,
            onDismiss: () => dismissals++,
          );
        }),
      );

      await _rightClick(tester);
      expect(navigations, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(navigations, 1);
      expect(find.byKey(_menu), findsNothing);

      for (final item in [
        'Copy page number',
        'Copy page label',
        'Copy page location',
      ]) {
        await _rightClick(tester);
        await tester.tap(find.text(item));
        await tester.pump();
        expect(find.byKey(_menu), findsNothing);
      }

      expect(clipboard, ['3', 'ملحق iv', '#page=3']);
      expect(navigations, 1);
      expect(dismissals, 4);
    },
  );

  testWidgets('bookmark group without a page only offers its branch action', (
    tester,
  ) async {
    var expanded = false;
    var dismissals = 0;
    await tester.pumpWidget(
      _host((context, position) {
        showStudioPdfNavigationMenu(
          context: context,
          globalPosition: position,
          t: (en, de, ar) => de,
          bookmark: true,
          branchExpanded: expanded,
          onToggleBranch: () => expanded = !expanded,
          onDismiss: () => dismissals++,
        );
      }),
    );

    await _rightClick(tester);
    expect(find.text('Zweig ausklappen'), findsOneWidget);
    expect(find.text('Seitenzahl kopieren'), findsNothing);
    expect(find.text('Zum Lesezeichen gehen'), findsNothing);
    await tester.tap(find.text('Zweig ausklappen'));
    await tester.pump();
    expect(expanded, isTrue);

    await _rightClick(tester);
    expect(find.text('Zweig einklappen'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_menu), findsNothing);
    expect(expanded, isTrue);
    expect(dismissals, 2);
  });

  testWidgets(
    'bookmark navigation uses the bookmark action and omits decimal duplicates',
    (tester) async {
      var navigations = 0;
      await tester.pumpWidget(
        _host((context, position) {
          showStudioPdfNavigationMenu(
            context: context,
            globalPosition: position,
            t: (en, de, ar) => en,
            bookmark: true,
            pageIndex: 6,
            pageLabel: '7',
            onGoTo: () => navigations++,
          );
        }),
      );
      await _rightClick(tester);
      expect(find.text('Copy page label'), findsNothing);
      expect(find.text('Copy page number'), findsOneWidget);
      await tester.tap(find.text('Go to bookmark'));
      await tester.pump();
      expect(navigations, 1);
    },
  );
}
