import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_ui/quds_mail_ui.dart';
import 'package:quds_office_editor/quds_office_editor.dart' show QudsPdfViewer;
import 'package:quds_office_engine/quds_office_engine.dart'
    show PdfCanvas, PdfDocument, PdfPage;
import 'package:quds_office_studio/studio_mail_message_view.dart';
import 'package:quds_office_studio/studio_mail_received_attachment_files.dart';

void main() {
  testWidgets('received PDF loads into a read-only viewer from MIME bytes', (
    tester,
  ) async {
    final canvas = PdfCanvas(612, 792)
      ..showLatin(
        x: 24,
        y: 30,
        fontSize: 12,
        text: 'Read only',
        color: '000000',
      )
      ..endText();
    final pdf = PdfDocument()
      ..addPage(PdfPage(width: 612, height: 792, content: canvas.toStream()));
    final message = MailMessage(
      raw: MailBytes(utf8.encode('synthetic mail')),
      envelope: MailEnvelope(subject: 'PDF fixture'),
      body: const MailBody(plainText: 'Attached PDF'),
      attachments: [
        MailAttachment(
          partPath: '2',
          mediaType: 'application/octet-stream',
          displayName: 'report.pdf',
          content: MailBytes(pdf.save()),
        ),
      ],
    );
    final controller = MailReaderController(
      result: MailParseResult(
        status: MailParseStatus.complete,
        message: message,
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudioMailMessageView(
            controller: controller,
            attachmentFiles: StudioMailReceivedAttachmentFiles(
              chooseFile: (_) async =>
                  throw StateError('Expected in-app preview'),
            ),
          ),
        ),
      ),
    );
    final viewer = find.byType(QudsPdfViewer);
    await tester.runAsync(() async {
      await tester.tap(find.text('report.pdf'));
      for (
        var attempt = 0;
        attempt < 50 && viewer.evaluate().isEmpty;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    expect(viewer, findsOneWidget);
    expect(tester.widget<QudsPdfViewer>(viewer).controller.pageCount, 1);
    expect(
      tester.widget<QudsPdfViewer>(viewer).options.preventLinkNavigation,
      isTrue,
    );
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('generic PNG opens in the reader and exports original bytes', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('crisp-mail-preview-'),
    ))!;
    addTearDown(() => directory.delete(recursive: true));
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGMwaDjwHwAExAJwNooHGQAAAABJRU5ErkJggg==',
    );
    final message = MailMessage(
      raw: MailBytes(utf8.encode('synthetic mail')),
      envelope: MailEnvelope(subject: 'Photo'),
      body: const MailBody(plainText: 'Attached photo.'),
      attachments: [
        MailAttachment(
          partPath: '2',
          mediaType: 'application/octet-stream',
          displayName: 'photo.png',
          content: MailBytes(bytes),
        ),
      ],
    );
    final controller = MailReaderController(
      result: MailParseResult(
        status: MailParseStatus.complete,
        message: message,
      ),
    );
    addTearDown(controller.dispose);
    final exported = File(p.join(directory.path, 'photo.png'));
    var pickerCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudioMailMessageView(
            controller: controller,
            attachmentFiles: StudioMailReceivedAttachmentFiles(
              chooseFile: (name) async {
                pickerCalls++;
                expect(name, 'photo.png');
                return exported.path;
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('photo.png'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(pickerCalls, 0);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('mail-attachment-save-0')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(pickerCalls, 1);
    expect(await tester.runAsync(exported.readAsBytes), bytes);
  });
}
