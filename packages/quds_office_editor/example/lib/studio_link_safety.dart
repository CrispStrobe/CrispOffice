import 'package:crisp_link_safety_flutter/crisp_link_safety_flutter.dart';
import 'package:flutter/material.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_ui/quds_mail_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'studio_mail_reader_labels.dart';

/// Mail may dispatch only explicit web-link taps. Remote resources still use
/// the reader's independent, opt-in image loader.
final class _StudioMailLinkPolicy implements MailExternalResourcePolicy {
  const _StudioMailLinkPolicy();

  @override
  Future<MailResourceDecision> openLink(Uri target) async =>
      target.isScheme('https') || target.isScheme('http')
      ? MailResourceDecision.allow
      : MailResourceDecision.deny;

  @override
  Future<MailResourceDecision> loadRemoteResource(Uri target) async =>
      MailResourceDecision.deny;
}

Future<void> launchStudioLink(Uri checked) async {
  final opened = await launchUrl(checked, mode: LaunchMode.externalApplication);
  if (!opened) throw StateError('No application could open this link.');
}

class StudioGuardedMailView extends StatelessWidget {
  const StudioGuardedMailView({
    super.key,
    required this.controller,
    this.compact = false,
    this.textDirection,
    this.onLoadRemoteImages,
    this.remoteImagesLoading = false,
    this.openLink = launchStudioLink,
  });

  final MailReaderController controller;
  final bool compact;
  final TextDirection? textDirection;
  final VoidCallback? onLoadRemoteImages;
  final bool remoteImagesLoading;
  final Future<void> Function(Uri) openLink;

  @override
  Widget build(BuildContext context) {
    final labels = controller.labels;
    return MailMessageView(
      controller: controller,
      compact: compact,
      richHtml: true,
      textDirection: textDirection,
      externalResources: const _StudioMailLinkPolicy(),
      reviewLink: (target, label) => LinkSafetyGuard.approve(
        context,
        target.toString(),
        displayedText: label,
        languageCode: labels is StudioMailReaderLabels
            ? labels.language.name
            : null,
      ),
      onOpenApprovedLink: openLink,
      onLoadRemoteImages: onLoadRemoteImages,
      remoteImagesLoading: remoteImagesLoading,
    );
  }
}
