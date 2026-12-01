import 'package:flutter/material.dart';
import 'package:quds_mail_ui/quds_mail_ui.dart';

import 'studio_mail_message_view.dart';
import 'studio_mail_remote_images.dart';

/// Handles explicitly loaded images in saved and provider-backed readers.
class StudioMailRemoteMessageView extends StatefulWidget {
  const StudioMailRemoteMessageView({
    super.key,
    required this.controller,
    this.imageLoaderFactory,
    this.messageActions = const [],
    this.messageSubject,
    this.compact = false,
  });

  final MailReaderController controller;
  final List<MailReaderAction> messageActions;
  final String? messageSubject;
  final bool compact;
  final StudioMailRemoteImageLoader Function()? imageLoaderFactory;

  @override
  State<StudioMailRemoteMessageView> createState() =>
      _StudioMailRemoteMessageViewState();
}

class _StudioMailRemoteMessageViewState
    extends State<StudioMailRemoteMessageView> {
  StudioMailRemoteImageLoader? _pending;
  Uri? _loadingRemoteImage;

  @override
  void didUpdateWidget(StudioMailRemoteMessageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.controller, oldWidget.controller)) {
      _pending?.cancel();
      _pending = null;
      _loadingRemoteImage = null;
    }
  }

  @override
  void dispose() {
    _pending?.cancel();
    super.dispose();
  }

  Future<void> _load([Uri? only]) async {
    final reader = widget.controller;
    if (_pending != null ||
        reader.isDisposed ||
        reader.presentation.remoteImageUrls.isEmpty) {
      return;
    }
    final loader =
        widget.imageLoaderFactory?.call() ?? StudioMailRemoteImageLoader();
    bool current() =>
        mounted &&
        identical(_pending, loader) &&
        identical(widget.controller, reader) &&
        !reader.isDisposed;
    setState(() {
      _pending = loader;
      _loadingRemoteImage = only;
    });
    try {
      final loaded = await loader.loadInto(
        reader,
        isCurrent: current,
        only: only,
      );
      if (mounted && only == null && current() && reader.preferHtml) {
        showStudioMailImageResult(context, reader, loaded);
      }
    } finally {
      if (current()) {
        setState(() {
          _pending = null;
          _loadingRemoteImage = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => StudioMailMessageView(
    controller: widget.controller,
    compact: widget.compact,
    messageActions: widget.messageActions,
    messageSubject: widget.messageSubject,
    onLoadRemoteImages: _load,
    onLoadRemoteImage: _load,
    loadingRemoteImage: _loadingRemoteImage,
    showLoadAllImages: true,
    remoteImagesLoading: _pending != null,
  );
}
