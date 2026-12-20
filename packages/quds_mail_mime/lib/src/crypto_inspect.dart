part of 'codec.dart';

extension _CryptoInspector on _Reader {
  /// Classifies S/MIME and OpenPGP envelopes from the scanned MIME structure
  /// and optional plain-text body. Never fabricates cryptographic verification
  /// (`verified` is always `false`).
  MailCryptoStatus inspectCrypto(_Part root, {String? plainText}) {
    final mimeResult = _inspectPart(root);
    if (mimeResult != null) return mimeResult;
    if (plainText != null && plainText.isNotEmpty) {
      return _inspectInlinePgp(plainText, root.path);
    }
    return MailCryptoStatus.none;
  }

  MailCryptoStatus? _inspectPart(_Part part) {
    final ct = part.headers.getHeaderContentType();
    final media = part.mediaType;
    final params = ct?.parameters ?? const <String, String>{};
    final protocol = params['protocol']?.trim().toLowerCase();
    final micalg = params['micalg']?.trim();
    final smimeType = params['smime-type']?.trim().toLowerCase();

    if (media == 'multipart/signed') {
      final hasSmimeSig =
          protocol == 'application/pkcs7-signature' ||
          protocol == 'application/x-pkcs7-signature' ||
          part.children.any(
            (c) =>
                c.mediaType == 'application/pkcs7-signature' ||
                c.mediaType == 'application/x-pkcs7-signature',
          );
      if (hasSmimeSig && part.children.length >= 2) {
        return MailCryptoStatus(
          kind: MailCryptoKind.smimeSigned,
          verified: false,
          protocol: protocol ?? 'application/pkcs7-signature',
          micalg: micalg,
          partPath: part.path,
        );
      }
      final hasPgpSig =
          protocol == 'application/pgp-signature' ||
          part.children.any((c) => c.mediaType == 'application/pgp-signature');
      if (hasPgpSig && part.children.length >= 2) {
        return MailCryptoStatus(
          kind: MailCryptoKind.pgpMimeSigned,
          verified: false,
          protocol: protocol ?? 'application/pgp-signature',
          micalg: micalg,
          partPath: part.path,
        );
      }
    }

    if (media == 'multipart/encrypted') {
      final hasPgpEnc =
          protocol == 'application/pgp-encrypted' ||
          part.children.any((c) => c.mediaType == 'application/pgp-encrypted');
      if (hasPgpEnc && part.children.length >= 2) {
        return MailCryptoStatus(
          kind: MailCryptoKind.pgpMimeEncrypted,
          verified: false,
          protocol: protocol ?? 'application/pgp-encrypted',
          partPath: part.path,
        );
      }
    }

    if (media == 'application/pkcs7-mime' ||
        media == 'application/x-pkcs7-mime') {
      final isSigned = smimeType == 'signed-data';
      return MailCryptoStatus(
        kind: isSigned
            ? MailCryptoKind.smimeSigned
            : MailCryptoKind.smimeEncrypted,
        verified: false,
        protocol: media,
        partPath: part.path,
      );
    }

    for (final child in part.children) {
      final nested = _inspectPart(child);
      if (nested != null) return nested;
    }
    return null;
  }

  static MailCryptoStatus _inspectInlinePgp(String text, String partPath) {
    final encBegin = text.indexOf('-----BEGIN PGP MESSAGE-----');
    final encEnd = text.indexOf('-----END PGP MESSAGE-----');
    if (encBegin >= 0 && encEnd > encBegin) {
      return MailCryptoStatus(
        kind: MailCryptoKind.pgpInlineEncrypted,
        verified: false,
        protocol: 'application/pgp',
        partPath: partPath,
      );
    }
    final sigHead = text.indexOf('-----BEGIN PGP SIGNED MESSAGE-----');
    final sigBegin = text.indexOf('-----BEGIN PGP SIGNATURE-----');
    final sigEnd = text.indexOf('-----END PGP SIGNATURE-----');
    if (sigHead >= 0 && sigBegin > sigHead && sigEnd > sigBegin) {
      return MailCryptoStatus(
        kind: MailCryptoKind.pgpInlineSigned,
        verified: false,
        protocol: 'application/pgp',
        partPath: partPath,
      );
    }
    return MailCryptoStatus.none;
  }
}
