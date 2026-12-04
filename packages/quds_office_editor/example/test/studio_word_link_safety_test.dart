import 'package:crisp_link_safety_flutter/crisp_link_safety_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/main.dart';
import 'package:quds_office_studio/studio_settings.dart';
import 'package:quds_office_studio/suite_workspace.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _frame(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

void main() {
  testWidgets('a Ctrl-click in Word reviews the displayed destination', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(LinkSafetyController.instance.load);
    await tester.binding.setSurfaceSize(const Size(1440, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const uri = 'https://checkout.example/pay?ref=word';
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    final opened = <String>[];
    messenger.setMockMethodCallHandler(launcher, (call) async {
      expect(call.method, 'launch');
      opened.add((call.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    final document = WmlDocument(
      sections: [
        WmlSection(
          blocks: [
            WmlParagraph(
              inlines: [
                WordLink.linkedRun(
                  'https://billing.example',
                  const WmlHyperlink(url: uri),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      QudsOfficeStudioApp(
        home: SuiteWorkspace(
          initialWord: (name: 'Link.docx', document: document),
          settingsStore: StudioSettingsStore(
            backend: MemoryStudioSettingsBackend(),
          ),
        ),
      ),
    );
    await _frame(tester);
    final canvas = tester.renderObject<RenderWordCanvas>(
      find.byType(WordCanvas),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    Offset? linkPoint;
    for (double y = 8; y < canvas.size.height && linkPoint == null; y += 8) {
      for (double x = 8; x < canvas.size.width; x += 8) {
        final point = Offset(x, y);
        if (canvas.cursorFor(point) == SystemMouseCursors.click) {
          linkPoint = point;
          break;
        }
      }
    }
    expect(linkPoint, isNotNull);
    await tester.tapAt(canvas.localToGlobal(linkPoint!));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _frame(tester);
    expect(find.text('Check this link'), findsOneWidget);
    expect(find.text('billing.example'), findsOneWidget);
    expect(find.text('checkout.example'), findsOneWidget);
    expect(opened, isEmpty);
    await tester.tap(find.text('Open anyway'));
    await _frame(tester);
    expect(opened, [uri]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
