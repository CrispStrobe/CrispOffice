import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as paths;
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_document_session.dart';
import 'package:quds_office_studio/studio_recent_files.dart';
import 'package:quds_office_studio/studio_ribbon_preferences.dart';
import 'package:quds_office_studio/studio_settings.dart';
import 'package:quds_office_studio/studio_window.dart';
import 'package:quds_office_studio/suite_workspace.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('replacement invalidates callbacks from the previous untitled file', () {
    final session = StudioDocumentSession<Object>('Document1.docx');
    final original = session.documentId;
    final controller = Object();
    session.controller = controller;

    session.replace('Document1.docx');

    expect(session.owns(original), isFalse);
    expect(session.owns(session.documentId), isTrue);
    expect(session.controller, same(controller));
    expect(session.writablePath, isNull);
    expect(session.matchesPath(null), isFalse);
  });

  test('converted source and save destination have distinct lifetimes', () {
    final session = StudioDocumentSession<Object>('Book1.xlsx');
    session.replace('Example.xlsx', sourceIdentity: '/files/Example.xls');
    final document = session.documentId;

    expect(session.matchesPath('/files/Example.xls'), isTrue);
    expect(session.writablePath, isNull);

    session.recordSave(
      '/files/Example.xlsx',
      name: 'Example.xlsx',
      sourceIdentity: '/files/Example.xlsx',
    );

    expect(session.matchesPath('/files/Example.xls'), isFalse);
    expect(session.matchesPath('/files/Example.xlsx'), isTrue);
    expect(session.writablePath, '/files/Example.xlsx');
    expect(session.owns(document), isTrue);
  });

  test('replacing a file releases its scoped access exactly once', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final released = <String>[];
    messenger.setMockMethodCallHandler(StudioRecentFiles.channel, (call) async {
      expect(call.method, 'end');
      released.add(call.arguments as String);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(StudioRecentFiles.channel, null),
    );
    final session = StudioDocumentSession<Object>('Document1.docx');
    const scoped = StudioRecentAccess('/files/a.docx', 'scope');
    session.replace(
      'a.docx',
      sourceIdentity: scoped.path,
      writablePath: scoped.path,
      access: scoped,
    );
    session.recordSave(
      scoped.path,
      name: 'a.docx',
      sourceIdentity: scoped.path,
    );
    expect(session.hasAccess(scoped), isTrue);

    session.replace('Document1.docx');
    session.releaseAccess();

    expect(session.hasAccess(scoped), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(released, ['scope']);
  });

  testWidgets('dropping a file alias preserves edits in the open document', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('crisp-session-test');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File(paths.join(directory.path, 'original.docx'));
    final Uint8List bytes = WordSerializer().writeBytes(
      WmlDocument.empty(text: 'Original document'),
    );
    file.writeAsBytesSync(bytes);
    final alias = paths.join(directory.path, 'alias.docx');
    // A Windows symlink may require elevated privileges.
    if (!Platform.isWindows) {
      Link(alias).createSync(file.path);
    }

    final supported = StudioWindow.supported;
    StudioWindow.supported = false;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.menu, (_) async => null);
    var grants = 0;
    final released = <String>[];
    messenger.setMockMethodCallHandler(StudioRecentFiles.channel, (call) async {
      switch (call.method) {
        case 'begin':
          grants++;
          return {'path': file.path, 'token': 'drop-$grants'};
        case 'end':
          released.add(call.arguments as String);
        case 'bookmark':
          break;
      }
      return null;
    });
    final preferences = StudioRibbonPreferences(persist: false);
    await tester.binding.setSurfaceSize(const Size(1440, 1000));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      preferences.dispose();
      StudioWindow.supported = supported;
      messenger.setMockMethodCallHandler(SystemChannels.menu, null);
      messenger.setMockMethodCallHandler(StudioRecentFiles.channel, null);
      await tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: SuiteWorkspace(
          ribbonPreferences: preferences,
          settingsStore: StudioSettingsStore(
            backend: MemoryStudioSettingsBackend(),
          ),
          recentFiles: StudioRecentFiles(MemoryStudioSettingsBackend()),
        ),
      ),
    );
    await tester.pump();

    WordEditorController word() =>
        tester.widget<QudsWordEditor>(find.byType(QudsWordEditor)).controller;
    word().proofing.enabled = false;

    Future<void> drop(String path, {bool withBookmark = false}) async {
      final target = tester.widget<DropTarget>(find.byType(DropTarget).first);
      await tester.runAsync(() async {
        target.onDragDone!(
          DropDoneDetails(
            files: [
              DropItemFile(
                path,
                name: paths.basename(path),
                extraAppleBookmark: withBookmark
                    ? Uint8List.fromList([1])
                    : null,
              ),
            ],
            localPosition: Offset.zero,
            globalPosition: Offset.zero,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 25));
      });
    }

    await drop(file.path, withBookmark: true);
    for (var attempt = 0; attempt < 150; attempt++) {
      await tester.pump(const Duration(milliseconds: 20));
      final editors = find.byType(QudsWordEditor).evaluate();
      if (editors.length == 1 &&
          word().document.paragraphs.first.text == 'Original document') {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pump();
    expect(word().document.paragraphs.first.text, 'Original document');
    expect(grants, 1);
    expect(released, isEmpty);

    final controller = word();
    controller.selectAll();
    controller.insertText('Edited document');
    expect(controller.isDirty, isTrue);
    await tester.pump();

    final duplicate = Platform.isWindows
        ? paths.join(directory.path, '.', 'original.docx')
        : alias;
    await drop(duplicate);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(word(), same(controller));
    expect(controller.document.paragraphs.first.text, 'Edited document');
    expect(controller.isDirty, isTrue);

    final otherDirectory = Directory(paths.join(directory.path, 'other'))
      ..createSync();
    final other = File(paths.join(otherDirectory.path, 'original.docx'))
      ..writeAsBytesSync(bytes);
    await drop(other.path);
    for (var attempt = 0; attempt < 150; attempt++) {
      await tester.pump(const Duration(milliseconds: 20));
      if (find.byType(AlertDialog).evaluate().isNotEmpty) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(controller.document.paragraphs.first.text, 'Edited document');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(released, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(released, ['drop-1']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
