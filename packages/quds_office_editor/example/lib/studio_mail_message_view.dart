import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:quds_office_editor/quds_office_editor.dart'
    show PdfViewerController, QudsPdfViewer;
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_store/quds_mail_store.dart'
    show
        canExtractMailAttachmentText,
        extractMailAttachmentText,
        isMailPdfAttachment;
import 'package:quds_mail_ui/quds_mail_ui.dart';
import 'package:quds_office_engine/quds_office_engine.dart'
    show isSearchableOfficeDocument;

import 'studio_link_safety.dart';
import 'studio_mail_received_attachment_files.dart';
import 'studio_pdf_viewer_demo.dart';

/// The native reader wires attachment actions to immutable MIME parts.
class StudioMailMessageView extends StatefulWidget {
  const StudioMailMessageView({
    super.key,
    required this.controller,
    this.compact = false,
    this.textDirection,
    this.messageActions = const [],
    this.messageSubject,
    this.onLoadRemoteImage,
    this.onLoadRemoteImages,
    this.loadingRemoteImage,
    this.remoteImagesLoading = false,
    this.showLoadAllImages = false,
    this.attachmentFiles = const StudioMailReceivedAttachmentFiles(),
  });

  final MailReaderController controller;
  final bool compact;
  final TextDirection? textDirection;
  final List<MailReaderAction> messageActions;
  final String? messageSubject;
  final ValueChanged<Uri>? onLoadRemoteImage;
  final VoidCallback? onLoadRemoteImages;
  final Uri? loadingRemoteImage;
  final bool remoteImagesLoading;
  final bool showLoadAllImages;
  final StudioMailReceivedAttachmentFiles attachmentFiles;

  @override
  State<StudioMailMessageView> createState() => _StudioMailMessageViewState();
}

class _StudioMailMessageViewState extends State<StudioMailMessageView> {
  bool _attachmentActionPending = false;

  Future<void> _attachmentAction(
    Future<void> Function(bool Function() isCurrent) action,
  ) async {
    if (_attachmentActionPending) return;
    final reader = widget.controller;
    final message = reader.result.message;
    bool current() =>
        mounted &&
        identical(widget.controller, reader) &&
        !reader.isDisposed &&
        identical(reader.result.message, message);
    _attachmentActionPending = true;
    try {
      await action(current);
    } finally {
      _attachmentActionPending = false;
    }
  }

  void _report(String text) => ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(text)));

  Future<void> _save(
    MailAttachment attachment, {
    bool open = false,
  }) => _attachmentAction((current) async {
    if (open && _imagePreviewAvailable(attachment)) {
      final image = ResizeImage(
        MemoryImage(attachment.content.bytes),
        width: 1600,
        height: 1600,
        policy: ResizeImagePolicy.fit,
      );
      await _preview(
        attachment,
        InteractiveViewer(
          child: Center(
            child: Image(
              image: image,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  Text(widget.controller.labels.attachmentOpenFailed),
            ),
          ),
        ),
        current,
      );
      return;
    }
    if (open && _pdfPreviewAvailable(attachment)) {
      final controller = PdfViewerController();
      try {
        try {
          await controller.loadBytesAsync(attachment.content.bytes);
        } on Object {
          // A password-protected or unsupported PDF can still be exported.
        }
        if (!current()) return;
        if (controller.pageCount > 0) {
          await _preview(
            attachment,
            QudsPdfViewer(
              controller: controller,
              options: studioPdfViewerOptions(preventLinkNavigation: true),
            ),
            current,
          );
          return;
        }
      } finally {
        controller.dispose();
      }
    }
    if (open && _textPreviewAvailable(attachment)) {
      final type = attachment.mediaType.split(';').first.trim().toLowerCase();
      final text = await extractMailAttachmentText(
        type,
        attachment.displayName,
        attachment.content.bytes,
      );
      if (text != null && mounted && current()) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(attachment.displayName),
            content: SizedBox(
              width: 640,
              child: SingleChildScrollView(child: SelectableText(text)),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(MaterialLocalizations.of(context).closeButtonLabel),
              ),
            ],
          ),
        );
        return;
      }
    }
    final saved = await widget.attachmentFiles.save(
      attachment,
      isCurrent: current,
      open: open,
    );
    if (saved == null || !current()) return;
    final labels = widget.controller.labels;
    if (open && !saved) {
      _report(labels.attachmentOpenFailed);
    } else if (!open) {
      _report(labels.attachmentSaveResult(saved ? 1 : 0, 1));
    }
  });

  Future<void> _preview(
    MailAttachment attachment,
    Widget content,
    bool Function() current,
  ) async {
    if (!current()) return;
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: SizedBox(
          width: 920,
          height: 720,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        attachment.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonLabel,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(child: content),
            ],
          ),
        ),
      ),
    );
  }

  static bool _imagePreviewAvailable(MailAttachment attachment) {
    if (attachment.content.length > 8 * 1024 * 1024) return false;
    final type = attachment.mediaType.split(';').first.trim().toLowerCase();
    if (type == 'application/octet-stream') {
      return const {
        '.png',
        '.jpg',
        '.jpeg',
        '.gif',
        '.webp',
        '.bmp',
      }.contains(p.extension(attachment.displayName).toLowerCase());
    }
    return const {
      'image/png',
      'image/jpeg',
      'image/gif',
      'image/webp',
      'image/bmp',
    }.contains(type);
  }

  static bool _pdfPreviewAvailable(MailAttachment attachment) =>
      attachment.content.length <= 16 * 1024 * 1024 &&
      isMailPdfAttachment(attachment.mediaType, attachment.displayName);

  Future<void> _saveAll(List<MailAttachment> attachments) =>
      _attachmentAction((current) async {
        final saved = await widget.attachmentFiles.saveAll(
          attachments,
          isCurrent: current,
        );
        if (saved != null && current()) {
          _report(
            widget.controller.labels.attachmentSaveResult(
              saved,
              attachments.length,
            ),
          );
        }
      });

  static bool _textPreviewAvailable(MailAttachment attachment) {
    final type = attachment.mediaType.split(';').first.trim().toLowerCase();
    return attachment.content.length <= 256 * 1024 &&
        !isMailPdfAttachment(type, attachment.displayName) &&
        !isSearchableOfficeDocument(attachment.displayName) &&
        canExtractMailAttachmentText(type, attachment.displayName);
  }

  @override
  Widget build(BuildContext context) => MailMessageView(
    controller: widget.controller,
    compact: widget.compact,
    textDirection: widget.textDirection,
    richHtml: true,
    externalResources: const StudioMailLinkPolicy(),
    reviewLink: (target, label) =>
        reviewStudioMailLink(context, widget.controller, target, label),
    onOpenApprovedLink: launchStudioLink,
    messageActions: widget.messageActions,
    messageSubject: widget.messageSubject,
    onOpenAttachment: (attachment) => _save(attachment, open: true),
    canOpenAttachment: (attachment) =>
        _imagePreviewAvailable(attachment) ||
        _pdfPreviewAvailable(attachment) ||
        _textPreviewAvailable(attachment) ||
        StudioMailReceivedAttachmentFiles.canOpen(attachment),
    onSaveAttachment: _save,
    onSaveAllAttachments: _saveAll,
    onLoadRemoteImage: widget.onLoadRemoteImage,
    onLoadRemoteImages: widget.onLoadRemoteImages,
    loadingRemoteImage: widget.loadingRemoteImage,
    remoteImagesLoading: widget.remoteImagesLoading,
    showLoadAllImages: widget.showLoadAllImages,
  );
}
