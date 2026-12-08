import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_engine/pdf_file.dart';
import 'package:quds_office_engine/quds_office_engine.dart'
    show PdfImageArchive;
import 'package:quds_office_studio/studio_pdf_tools.dart';

class _Picker extends FilePicker {
  _Picker({this.pick, this.destination});

  final Future<FilePickerResult?> Function()? pick;
  final String? destination;
  int pickCalls = 0;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    pickCalls++;
    expect(type, FileType.custom);
    expect(allowedExtensions, ['pdf']);
    expect(withData, isFalse);
    expect(allowMultiple, isTrue);
    return pick?.call();
  }

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async => destination;
}

Uint8List _pdf(List<double> widths) => PdfImageArchive.writePages([
  for (final width in widths)
    PdfImageArchive.encodePage(
      width: 1,
      height: 1,
      rgba: Uint8List.fromList([80, 120, 200, 255]),
      pageSize: (width: width, height: 500),
    ),
]);

List<double> _widths(Uint8List bytes) {
  final pdf = PdfFile.open(bytes);
  return [
    for (var index = 0; index < pdf.pageCount; index++)
      pdf.pageAt(index).mediaBox.width,
  ];
}

Future<void> _show(
  WidgetTester tester, {
  Uint8List? bytes,
  String name = 'Input.pdf',
  bool german = false,
  void Function(PdfToolOutput?)? onResult,
  Future<bool> Function()? confirmOpen,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: FilledButton(
            onPressed: () async {
              final result = await showDialog<PdfToolOutput>(
                context: context,
                builder: (_) => PdfToolsLabDialog(
                  accent: Colors.blue,
                  arabic: false,
                  german: german,
                  currentBytes: bytes,
                  currentName: name,
                  confirmOpen: confirmOpen,
                ),
              );
              onResult?.call(result);
            },
            child: const Text('Show tools'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Show tools'));
  await tester.pumpAndSettle();
}

Future<void> _worker(
  WidgetTester tester,
  Finder button,
  Finder expected,
) async {
  await tester.runAsync(() async {
    await tester.ensureVisible(button);
    await tester.tap(button);
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    do {
      await tester.pump(const Duration(milliseconds: 25));
      if (expected.evaluate().isNotEmpty) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    } while (DateTime.now().isBefore(deadline));
  });
  expect(expected, findsOneWidget);
  await tester.pumpAndSettle();
}

Finder _action(String name) => find.widgetWithText(FilledButton, name);

void main() {
  setUpAll(() => FilePicker.platform = FilePickerIO());
  testWidgets(
    'native imports use paths, report bad files and merge reordered ranges',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync('pdf-tool-merge-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final a = File('${directory.path}/First.pdf')
        ..writeAsBytesSync(_pdf([200, 220]));
      final bad = File('${directory.path}/Invalid.pdf')
        ..writeAsStringSync('invalid');
      final b = File('${directory.path}/Second.pdf')
        ..writeAsBytesSync(_pdf([320, 340]));
      final previous = FilePicker.platform;
      FilePicker.platform = _Picker(
        pick: () async => FilePickerResult([
          for (final file in [a, bad, b])
            PlatformFile(
              name: file.uri.pathSegments.last,
              size: file.lengthSync(),
              path: file.path,
            ),
        ]),
      );
      addTearDown(() => FilePicker.platform = previous);

      PdfToolOutput? result;
      await _show(tester, onResult: (value) => result = value);
      await _worker(
        tester,
        find.text('Add PDFs'),
        find.text('Could not add: Invalid.pdf'),
      );
      expect(find.text('First.pdf'), findsOneWidget);
      expect(find.text('Second.pdf'), findsOneWidget);

      final ranges = find.byType(TextField);
      await tester.enterText(ranges.at(0), '2');
      await tester.enterText(ranges.at(1), '1');
      await tester.tap(find.byTooltip('Input actions').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move earlier'));
      await tester.pumpAndSettle();
      await _worker(tester, _action('Merge'), find.text('merged.pdf'));

      await tester.tap(find.text('merged.pdf'));
      await tester.pumpAndSettle();
      expect(result?.name, 'merged.pdf');
      expect(_widths(result!.bytes), [320, 220]);
      expect(_widths(a.readAsBytesSync()), [200, 220]);
      expect(_widths(b.readAsBytesSync()), [320, 340]);
    },
  );

  testWidgets('invalid order clears stale results and can be corrected', (
    tester,
  ) async {
    PdfToolOutput? result;
    await _show(
      tester,
      bytes: _pdf([200, 210, 220]),
      onResult: (value) => result = value,
    );
    await _worker(tester, find.text('Use open PDF'), find.text('Input.pdf'));
    await _worker(tester, _action('Merge'), find.text('merged.pdf'));

    await tester.tap(find.text('Organize'));
    await tester.pumpAndSettle();
    final order = find.widgetWithText(TextField, 'Page order');
    await tester.enterText(order, '3, oops, 1');
    await tester.pumpAndSettle();
    expect(find.text('merged.pdf'), findsNothing);
    await _worker(
      tester,
      _action('Apply order'),
      find.text('Enter page numbers or ranges separated by commas.'),
    );
    expect(find.text('reordered.pdf'), findsNothing);

    await tester.enterText(order, '٣، ١–٢، ١');
    await _worker(tester, _action('Apply order'), find.text('reordered.pdf'));
    await tester.tap(find.text('reordered.pdf'));
    await tester.pumpAndSettle();
    expect(_widths(result!.bytes), [220, 200, 210, 200]);
  });

  testWidgets('stamping a rotated PDF keeps accented text and page rotation', (
    tester,
  ) async {
    final bytes = PdfToolbox.rotate(_pdf([200]), degrees: 90);
    PdfToolOutput? result;
    await _show(tester, bytes: bytes, onResult: (value) => result = value);
    await _worker(tester, find.text('Use open PDF'), find.text('Input.pdf'));
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    const label = 'Révisé (Étage)';
    final stamp = find.widgetWithText(TextField, 'Stamp (Latin)');
    await tester.ensureVisible(stamp);
    await tester.enterText(stamp, label);
    await _worker(tester, _action('Stamp'), find.text('stamped.pdf'));
    await tester.tap(find.text('stamped.pdf'));
    await tester.pumpAndSettle();
    final file = PdfFile.open(result!.bytes);
    expect(file.pageAt(0).rotate, 90);
    final list = file.displayList(0);
    expect(list.plainText, contains(label));
    expect(list.ops.whereType<PdfDrawImage>(), hasLength(1));
  });

  testWidgets(
    'split offers scrollable results and saves every file without replacing existing files',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(560, 530));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final directory = Directory.systemTemp.createTempSync('pdf-tool-split-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final existing = File('${directory.path}/Input-1.pdf')
        ..writeAsStringSync('existing');
      final previous = FilePicker.platform;
      FilePicker.platform = _Picker(destination: directory.path);
      addTearDown(() => FilePicker.platform = previous);

      final widths = List<double>.generate(
        14,
        (index) => 200 + index.toDouble(),
      );
      await _show(tester, bytes: _pdf(widths), german: true);
      expect(find.text('PDF-Werkzeuge'), findsOneWidget);
      await _worker(
        tester,
        find.text('Geöffnetes PDF verwenden'),
        find.text('Input.pdf'),
      );
      await tester.tap(find.text('Teilen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alle N Seiten'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eine Datei je Seite').last);
      await tester.pumpAndSettle();
      await _worker(
        tester,
        _action('Ausgewählte Datei teilen'),
        find.text('Ergebnisse (14)'),
      );
      expect(find.text('Input-14.pdf'), findsNothing);
      await _worker(
        tester,
        find.text('Alle speichern…'),
        find.textContaining('Gespeichert in'),
      );
      final folder = directory.listSync().whereType<Directory>().single;
      expect(folder.listSync(), hasLength(widths.length));
      for (var i = 0; i < widths.length; i++) {
        final result = File('${folder.path}/Input-${i + 1}.pdf');
        expect(_widths(result.readAsBytesSync()), [widths[i]]);
      }
      expect(existing.readAsStringSync(), 'existing');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('declining to open retains the completed result', (tester) async {
    var allowOpen = false;
    PdfToolOutput? result;
    await _show(
      tester,
      bytes: _pdf([320]),
      confirmOpen: () async => allowOpen,
      onResult: (value) => result = value,
    );
    await _worker(tester, find.text('Use open PDF'), find.text('Input.pdf'));
    await _worker(tester, _action('Merge'), find.text('merged.pdf'));
    await tester.tap(find.text('merged.pdf'));
    await tester.pumpAndSettle();
    expect(find.text('merged.pdf'), findsOneWidget);
    expect(result, isNull);

    allowOpen = true;
    await tester.tap(find.text('merged.pdf'));
    await tester.pumpAndSettle();
    expect(find.byType(PdfToolsLabDialog), findsNothing);
    expect(_widths(result!.bytes), [320]);
  });

  testWidgets('a dismissed picker cannot update a closed dialog', (
    tester,
  ) async {
    final pending = Completer<FilePickerResult?>();
    final picker = _Picker(pick: () => pending.future);
    final previous = FilePicker.platform;
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = previous);

    await _show(tester, bytes: _pdf([200]));
    await tester.tap(find.text('Add PDFs'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Use open PDF'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(PdfToolsLabDialog), findsNothing);
    pending.complete(
      FilePickerResult([
        PlatformFile(name: 'Late.pdf', size: 2, bytes: Uint8List(2)),
      ]),
    );
    await tester.pumpAndSettle();
    expect(picker.pickCalls, 1);
    expect(tester.takeException(), isNull);
  });
}
