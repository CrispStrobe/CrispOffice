import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crisp_marker/crisp_marker.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_marker_dialog.dart';
import 'package:quds_office_studio/studio_marker_models.dart';
import 'package:quds_office_studio/studio_marker_store_io.dart';
import 'package:quds_office_studio/studio_ribbon_preferences.dart';
import 'package:quds_office_studio/studio_settings.dart';
import 'package:quds_office_studio/studio_strings.dart';
import 'package:quds_office_studio/studio_web_data_store.dart';
import 'package:quds_office_studio/studio_window.dart';
import 'package:quds_office_studio/suite_workspace.dart';

/// A tiny model with random weights that marks the letters a, b and c.
const _fixtures = '../../crisp_marker/test/fixtures';
final _file = File('$_fixtures/marker-gru.gguf').readAsBytesSync();
final _model = MarkerModel(
  id: 'marks-tiny',
  title: 'Tiny model',
  language: 'ar',
  bytes: _file.length,
  sha256: sha256.convert(_file).toString(),
  source: 'https://example.org/tiny.gguf',
  licence: 'MIT',
  credit: 'Nobody',
);
final ({String text, String marked}) _expected = () {
  final all =
      jsonDecode(File('$_fixtures/marker.json').readAsStringSync())
          as Map<String, dynamic>;
  final one = all['gru'] as Map<String, dynamic>;
  return (text: one['text'] as String, marked: one['marked'] as String);
}();

class _Memory implements StudioWebDataStore {
  final files = <String, Uint8List>{};
  bool full = false;

  @override
  Future<Uint8List?> read(String key) async => files[key];
  @override
  Future<bool> write(String key, Uint8List bytes) async {
    if (!full) files[key] = bytes;
    return !full;
  }

  @override
  Future<void> delete(String key) async => files.remove(key);
}

StudioMarkerModels _models(
  StudioWebDataStore store, {
  List<int>? body,
  int status = 200,
  int workers = 0,
}) => StudioMarkerModels(
  store: store,
  models: [_model],
  workers: workers,
  client: () => MockClient((request) async {
    expect('${request.url}', _model.source);
    return http.Response.bytes(body ?? _file, status);
  }),
);

String _after(String text, List<OfficeTextChange> changes) => applyChanges(
  text,
  [for (final c in changes) TextChange(c.start, c.end, c.text)],
);

void main() {
  for (final workers in [0, 2]) {
    test('marks all texts in their order, with $workers isolates', () async {
      final models = _models(_Memory(), workers: workers);
      addTearDown(models.dispose);
      await models.install(_model, (_, _) {});
      final texts = [
        for (var i = 0; i < 200; i++) ...[_expected.text, 'no 1', ''],
      ];
      final shares = <double>[];
      final changes = await models.changes(_model, texts, [
        for (final text in texts) (start: 0, end: text.length),
      ], progress: shares.add);
      expect(changes, hasLength(texts.length));
      for (var i = 0; i < texts.length; i += 3) {
        expect(_after(texts[i], changes[i]), _expected.marked);
        expect(changes[i + 1], isEmpty);
      }
      expect(shares.length, greaterThan(1));
      expect(shares.last, 1);
    });
  }

  test('a file other than the published one is refused', () async {
    final damaged = Uint8List.fromList(_file)..last ^= 1;
    for (final models in [
      _models(_Memory(), body: damaged),
      _models(_Memory(), body: _file.sublist(1)),
      _models(_Memory(), body: [..._file, 0]),
      _models(_Memory(), status: 404),
    ]) {
      await expectLater(models.install(_model, (_, _) {}), throwsStateError);
      expect(models.installed(_model), isFalse);
      expect(models.busy, isFalse);
    }
    // Neither is one that was damaged later.
    final store = _Memory();
    final models = _models(store);
    await models.install(_model, (_, _) {});
    store.files[_model.id] = damaged;
    await expectLater(
      models.changes(_model, ['abc'], [(start: 0, end: 3)]),
      throwsStateError,
    );
    expect(models.installed(_model), isFalse);
  });

  test('a download without room is used for this session', () async {
    final store = _Memory()..full = true;
    final models = _models(store);
    await models.install(_model, (_, _) {});
    final text = _expected.text;
    final changes = await models.changes(
      _model,
      [text],
      [(start: 0, end: text.length)],
    );
    expect(_after(text, changes.single), _expected.marked);
    await models.remove(_model);
    expect(models.installed(_model), isFalse);
  });

  test('downloads and runs can be cancelled', () async {
    final models = _models(_Memory());
    await expectLater(
      models.install(_model, (_, _) => models.cancel()),
      throwsA(isA<StudioMarkerCancelled>()),
    );
    expect(models.installed(_model), isFalse);
    await models.install(_model, (_, _) {});
    await expectLater(
      models.changes(
        _model,
        ['abc'],
        [(start: 0, end: 3)],
        cancelled: () => true,
      ),
      throwsA(isA<StudioMarkerCancelled>()),
    );
  });

  test('files stay on the disk', () async {
    final folder = Directory.systemTemp.createTempSync('marks-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final store = FileStudioDataStore(Directory('${folder.path}/new'));
    expect(await store.read(_model.id), isNull);
    await store.delete(_model.id);
    await _models(store).install(_model, (_, _) {});
    final later = _models(store);
    await later.refresh();
    expect(later.installed(_model), isTrue);
    expect(Directory('${folder.path}/new').listSync(), hasLength(1));
    await later.remove(_model);
    expect(Directory('${folder.path}/new').listSync(), isEmpty);
    expect(() => store.read('../x'), throwsArgumentError);
  });

  test('every language has its own text', () {
    for (final model in markerModels) {
      for (final text in [
        (StudioMarkerStrings s) => s.title(model),
        (StudioMarkerStrings s) => s.about(model),
      ]) {
        expect({
          for (final l in StudioLanguage.values) text(StudioMarkerStrings(l)),
        }, hasLength(StudioLanguage.values.length));
      }
    }
  });

  testWidgets('the Studio asks, downloads, marks and takes it back', (
    tester,
  ) async {
    final previous = StudioWindow.supported;
    StudioWindow.supported = false;
    final preferences = StudioRibbonPreferences(persist: false);
    final models = _models(_Memory());
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      preferences.dispose();
      models.dispose();
      StudioWindow.supported = previous;
      await tester.binding.setSurfaceSize(null);
    });
    const text = 'ab ca. bcab x aab';
    await tester.pumpWidget(
      MaterialApp(
        home: SuiteWorkspace(
          initialWord: (
            name: 'Tiny.docx',
            document: WmlDocument.empty(text: text),
          ),
          ribbonPreferences: preferences,
          settingsStore: StudioSettingsStore(
            backend: MemoryStudioSettingsBackend(),
          ),
          markerModels: models,
        ),
      ),
    );
    Future<void> frames() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
    }

    Future<void> choose() async {
      await tester.tap(
        find.byKey(const ValueKey('ribbon-menu-word-insert-add-marks')),
      );
      await frames();
      await tester.tap(
        find.text(const StudioMarkerStrings(StudioLanguage.en).title(_model)),
      );
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await frames();
      }
    }

    await frames();
    final word = tester
        .widget<QudsWordEditor>(find.byType(QudsWordEditor))
        .controller;
    String now() => word.document.paragraphs.map((p) => p.text).join('\n');
    await tester.tap(find.text('Insert').first);
    await frames();
    await tester.ensureVisible(
      find.byKey(const ValueKey('ribbon-menu-word-insert-add-marks')),
    );
    await frames();

    // Nothing is loaded before the user agrees.
    await choose();
    expect(find.textContaining(_model.source), findsOne);
    expect(models.installed(_model), isFalse);
    await tester.tap(find.byKey(const ValueKey('studio-marker-cancel')));
    await frames();
    expect(now(), text);

    await choose();
    await tester.tap(find.byKey(const ValueKey('studio-marker-download')));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await frames();
    }
    expect(models.installed(_model), isTrue);
    final marked = applyChanges(text, Marker.read(_file).changes(text));
    expect(marked, isNot(text));
    expect(now(), marked);
    expect(find.textContaining('Please check'), findsOne);
    word.undo();
    expect(now(), text);

    // The second time it starts at once.
    await choose();
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await frames();
    }
    expect(now(), marked);
  });
}
