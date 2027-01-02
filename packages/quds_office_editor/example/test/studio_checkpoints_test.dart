import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_document_recovery.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late StudioDocumentRecovery recovery;
  late StudioCheckpoints slots;
  setUp(() {
    recovery = StudioDocumentRecovery(
      Directory.systemTemp.createTempSync('checkpoint-'),
    );
    slots = StudioCheckpoints();
  });
  tearDown(() => recovery.directory.deleteSync(recursive: true));

  test(
    'independent rolling checkpoints skip unchanged revisions across editors',
    () async {
      for (final ext in ['docx', 'xlsx', 'pptx', 'pdf']) {
        final id = Object();
        var calls = 0;
        for (final revision in [1, 1, 2]) {
          await slots.capture(
            id,
            revision,
            'sample.$ext',
            store: () async => recovery,
            current: () => true,
            encode: () async {
              calls++;
              return Uint8List.fromList([revision]);
            },
          );
        }
        expect(calls, 2);
      }
      final copies = await recovery.list();
      expect(copies, hasLength(4));
      for (final c in copies) {
        expect(await recovery.read(c), [2]);
        if (!Platform.isWindows) {
          final file = File('${recovery.directory.path}/${c.id}.recovery');
          expect(file.statSync().mode & 0x1ff, 0x180);
        }
      }
    },
  );
  test(
    'workbook, slide and PDF edits reopen without clearing dirty state',
    () async {
      final sheet = SheetEditorController(
        workbook: SmlWorkbook(
          sheets: [SmlWorksheet(name: 'Sheet1', sheetId: 1)],
        ),
      )..renameSheet('Budget');
      addTearDown(sheet.dispose);
      final slides = SlideEditorController(
        presentation: PmlPresentation(slides: [PmlSlide(id: 256, shapes: [])]),
      )..setSpeakerNotes('Draft notes');
      addTearDown(slides.dispose);
      final input = PdfDocument(title: 'Example')
        ..addPage(
          PdfPage(
            width: 300,
            height: 400,
            content: PdfCanvas(300, 400).toStream(),
          ),
        );
      final pdf = PdfEditorController.fromBytes(input.save())
        ..rotateCurrentPage(90);
      addTearDown(pdf.dispose);

      Future<Uint8List> snapshot(
        String name,
        Future<Uint8List> Function() encode,
      ) async {
        await slots.capture(
          Object(),
          1,
          name,
          store: () async => recovery,
          current: () => true,
          encode: encode,
        );
        final copy = (await recovery.list()).singleWhere((c) => c.name == name);
        return recovery.read(copy);
      }

      final xlsx = await snapshot('draft.xlsx', sheet.saveBytesAsync);
      final pptx = await snapshot('draft.pptx', slides.saveBytesAsync);
      final rotated = await snapshot('draft.pdf', pdf.saveBytesAsync);
      expect(SheetDeserializer().readBytes(xlsx).sheets.single.name, 'Budget');
      expect(
        SlideDeserializer().readBytes(pptx).slides.single.notes,
        contains('Draft notes'),
      );
      expect(PdfFile.open(rotated).pageAt(0).rotate, 90);
      expect(sheet.isDirty && slides.isDirty && pdf.isDirty, isTrue);
    },
  );

  test('a save during encoding retires only the automatic copy', () async {
    final id = Object();
    await recovery.write('manual.docx', Uint8List(1));
    final pending = Completer<Uint8List>();
    Future<void> capture(int revision) => slots.capture(
      id,
      revision,
      'auto.docx',
      store: () async => recovery,
      current: () => true,
      encode: () => revision == 1 ? Future.value(Uint8List(1)) : pending.future,
    );
    await capture(1);
    final next = capture(2);
    slots.retire(id);
    pending.complete(Uint8List(2));
    await next;
    expect((await recovery.list()).single.name, 'manual.docx');
  });
}
