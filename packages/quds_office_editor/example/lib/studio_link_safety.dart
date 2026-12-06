import 'package:crisp_link_safety_flutter/crisp_link_safety_flutter.dart';
import 'package:flutter/material.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_ui/quds_mail_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'studio_mail_reader_labels.dart';

/// Mail may dispatch only explicit web-link taps. Remote resources still use
/// the reader's independent, opt-in image loader.
final class StudioMailLinkPolicy implements MailExternalResourcePolicy {
  const StudioMailLinkPolicy();

  @override
  Future<MailResourceDecision> openLink(Uri target) async =>
      approvedMailLink(target.toString()) != null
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

Future<Uri?> reviewStudioMailLink(
  BuildContext context,
  MailReaderController controller,
  Uri target,
  String? displayedText,
) async {
  if (target.isScheme('mailto')) return target;
  final labels = controller.labels;
  return LinkSafetyGuard.approve(
    context,
    target.toString(),
    displayedText: displayedText,
    languageCode: labels is StudioMailReaderLabels
        ? labels.language.name
        : null,
  );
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
    return MailMessageView(
      controller: controller,
      compact: compact,
      richHtml: true,
      textDirection: textDirection,
      externalResources: const StudioMailLinkPolicy(),
      reviewLink: (target, label) =>
          reviewStudioMailLink(context, controller, target, label),
      onOpenApprovedLink: openLink,
      onLoadRemoteImages: onLoadRemoteImages,
      remoteImagesLoading: remoteImagesLoading,
    );
  }
}
