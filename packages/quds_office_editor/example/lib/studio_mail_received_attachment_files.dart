import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:url_launcher/url_launcher.dart';

import 'studio_mail_archive_host.dart';
import 'studio_mail_attachment.dart';

/// Explicit export of immutable, decoded MIME parts to user-selected paths.
final class StudioMailReceivedAttachmentFiles {
  const StudioMailReceivedAttachmentFiles({
    this.chooseFile = _chooseFile,
    this.chooseFolder = _chooseFolder,
    this.openFile = _openFile,
  });

  final Future<String?> Function(String name) chooseFile;
  final Future<String?> Function() chooseFolder;
  final Future<bool> Function(String path) openFile;

  static const _openExtensions = {
    '.pdf',
    '.txt',
    '.csv',
    '.tsv',
    '.rtf',
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.heic',
    '.tif',
    '.tiff',
    '.docx',
    '.xlsx',
    '.pptx',
    '.odt',
    '.ods',
    '.odp',
    '.mp3',
    '.wav',
    '.m4a',
    '.mp4',
    '.mov',
  };

  static bool canOpen(MailAttachment attachment) => _openExtensions.contains(
    p.extension(attachment.displayName).toLowerCase(),
  );

  Future<bool?> save(
    MailAttachment attachment, {
    required bool Function() isCurrent,
    bool open = false,
  }) async {
    if (!isCurrent()) return null;
    if (open && !canOpen(attachment)) return false;
    final path = await chooseFile(_safeName(attachment, 1));
    if (path == null || !isCurrent()) return null;
    if (open &&
        p.extension(path).toLowerCase() !=
            p.extension(attachment.displayName).toLowerCase()) {
      return false;
    }
    // A save panel can grant access to just the chosen file on macOS.
    // Creating a staging directory beside it requires a folder grant.
    final file = File(path);
    var created = false;
    var finished = false;
    try {
      await file.create(exclusive: true);
      created = true;
      if (!isCurrent()) return null;
      await file.writeAsBytes(attachment.content.bytes, flush: true);
      if (!isCurrent()) return null;
      finished = true;
      return !open || await openFile(path);
    } on FileSystemException {
      return isCurrent() ? false : null;
    } finally {
      if (created && !finished) {
        try {
          if (await FileSystemEntity.type(path, followLinks: false) ==
              FileSystemEntityType.file) {
            await file.delete();
          }
        } on FileSystemException {
          // The operation has already reported its original failure.
        }
      }
    }
  }

  /// Save each complete part without replacing any file. Duplicate sender names
  /// and names already present in the destination receive numeric suffixes.
  Future<int?> saveAll(
    List<MailAttachment> attachments, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent()) return null;
    final directory = await chooseFolder();
    if (directory == null || !isCurrent()) return null;
    var saved = 0;
    for (final (index, attachment) in attachments.indexed) {
      final original = _safeName(attachment, index + 1);
      for (var attempt = 1; attempt <= 256; attempt++) {
        if (!isCurrent()) return null;
        final name = attempt == 1 ? original : _withSuffix(original, attempt);
        final result = await _write(
          attachment,
          p.join(directory, name),
          isCurrent,
        );
        if (result case MailSuccess<bool>(value: true)) {
          saved++;
          break;
        }
        if (result is! MailFailure<bool> ||
            result.problem.code != MailProblemCode.conflict) {
          break;
        }
      }
    }
    return isCurrent() ? saved : null;
  }

  static Future<MailResult<bool>> _write(
    MailAttachment attachment,
    String path,
    bool Function() isCurrent,
  ) =>
      NativeStudioMailArchiveFiles(
        isExportCurrent: isCurrent,
        chooseExportPath: (_) async => path,
      ).exportOriginal(
        attachment.displayName,
        attachment.content,
        cancellation: MailCancellationSource().token,
      );

  static String _safeName(MailAttachment attachment, int index) {
    final name = attachment.displayName;
    return StudioMailAttachment.isSupportedName(name) && !name.startsWith('.')
        ? name
        : 'attachment-$index';
  }

  static String _withSuffix(String original, int index) {
    final candidate = p.extension(original);
    final extension = utf8.encode(candidate).length <= 32 ? candidate : '';
    final suffix = ' ($index)$extension';
    final stem = original.substring(0, original.length - extension.length);
    final prefix = StringBuffer();
    var remaining =
        StudioMailAttachment.maxNameBytes - utf8.encode(suffix).length;
    for (final rune in stem.runes) {
      final character = String.fromCharCode(rune);
      remaining -= utf8.encode(character).length;
      if (remaining < 0) break;
      prefix.write(character);
    }
    return '$prefix$suffix';
  }

  static Future<String?> _chooseFile(String name) =>
      FilePicker.platform.saveFile(fileName: name);

  static Future<String?> _chooseFolder() =>
      FilePicker.platform.getDirectoryPath();

  static Future<bool> _openFile(String path) async {
    if (Platform.isMacOS) {
      final result = await Process.run('/usr/bin/open', [p.absolute(path)]);
      return result.exitCode == 0;
    }
    return launchUrl(
      Uri.file(p.absolute(path)),
      mode: LaunchMode.externalApplication,
    );
  }
}
