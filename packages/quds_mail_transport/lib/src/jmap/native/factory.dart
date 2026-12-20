import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_mime/quds_mail_mime.dart';

import '../configuration.dart';
import 'provider.dart';

/// Creates a native JMAP (RFC 8620/8621) Mail provider over verified HTTPS.
MailJmapProvider createMailJmapProvider({
  required MailJmapConfiguration configuration,
  required MailCredentialStore credentialStore,
  MailCodec codec = const QudsMimeCodec(),
  MailJmapLimits limits = const MailJmapLimits(),
}) => NativeMailJmapProvider(
  configuration: configuration,
  credentialStore: credentialStore,
  codec: codec,
  limits: limits,
);
