import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_office_studio/studio_mail_received_attachment_files.dart';

MailAttachment _part(String name, int payload) => MailAttachment(
  partPath: '2',
  mediaType: 'text/plain',
  displayName: name,
  content: MailBytes(Uint8List.fromList([payload])),
);

void main() {
  test(
    'Save All retains exact bytes, resolves duplicate names and never clobbers',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'crisp-mail-save-',
      );
      addTearDown(() => directory.delete(recursive: true));
      File file(String name) => File(p.join(directory.path, name));
      await file('report.txt').writeAsBytes([9]);
      final files = StudioMailReceivedAttachmentFiles(
        chooseFolder: () async => directory.path,
      );
      expect(
        await files.saveAll([
          _part('report.txt', 1),
          _part('report.txt', 2),
          _part('../outer.txt', 3),
        ], isCurrent: () => true),
        3,
      );
      expect(await file('report.txt').readAsBytes(), [9]);
      expect(await file('report (2).txt').readAsBytes(), [1]);
      expect(await file('report (3).txt').readAsBytes(), [2]);
      expect(await file('attachment-3').readAsBytes(), [3]);
      expect(directory.listSync(), hasLength(4));
    },
  );

  test(
    'Open uses the chosen file only after export and refuses a changed extension',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'crisp-mail-open-',
      );
      addTearDown(() => directory.delete(recursive: true));
      var chosen = p.join(directory.path, 'chosen.txt');
      final opened = <String>[];
      final files = StudioMailReceivedAttachmentFiles(
        chooseFile: (name) async {
          expect(name, 'original.txt');
          return chosen;
        },
        openFile: (path) async {
          expect(await File(path).readAsBytes(), [3]);
          opened.add(path);
          return true;
        },
      );
      final source = _part('original.txt', 3);
      expect(
        await files.save(source, isCurrent: () => true, open: true),
        isTrue,
      );
      expect(opened, [chosen]);
      chosen = p.join(directory.path, 'wrong.command');
      expect(
        await files.save(source, isCurrent: () => true, open: true),
        isFalse,
      );
      expect(opened, hasLength(1));
      expect(await File(chosen).exists(), isFalse);
    },
  );

  test(
    'moving to another message while the picker is open leaves no file',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'crisp-mail-cancel-',
      );
      addTearDown(() => directory.delete(recursive: true));
      var current = true;
      final path = p.join(directory.path, 'report.txt');
      final files = StudioMailReceivedAttachmentFiles(
        chooseFile: (_) async {
          current = false;
          return path;
        },
      );
      expect(
        await files.save(_part('report.txt', 1), isCurrent: () => current),
        isNull,
      );
      expect(await File(path).exists(), isFalse);
    },
  );
}
