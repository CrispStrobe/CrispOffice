import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_ui/quds_mail_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The mail reader supplies only explicit link activations to this policy.
final class StudioMailLinkPolicy implements MailExternalResourcePolicy {
  const StudioMailLinkPolicy();

  @override
  Future<MailResourceDecision> openLink(Uri target) async =>
      approvedMailLink(target.toString()) == null
      ? MailResourceDecision.deny
      : MailResourceDecision.allow;

  @override
  Future<MailResourceDecision> loadRemoteResource(Uri target) async =>
      MailResourceDecision.deny;
}

Future<void> openStudioMailLink(Uri target) async {
  if (!await launchUrl(target, mode: LaunchMode.externalApplication)) {
    throw StateError('The system has no handler for the mail link.');
  }
}
