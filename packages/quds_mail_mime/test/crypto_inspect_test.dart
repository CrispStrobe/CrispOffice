import 'dart:convert';
import 'dart:typed_data';

import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_mime/quds_mail_mime.dart';
import 'package:test/test.dart';

Uint8List _eml(String raw) => Uint8List.fromList(utf8.encode(raw));

void main() {
  const codec = QudsMimeCodec();

  test('classifies S/MIME multipart/signed without fabricating verification', () {
    final result = codec.parse(
      _eml(
        'From: alice@example.test\r\n'
        'To: bob@example.test\r\n'
        'Subject: Signed\r\n'
        'MIME-Version: 1.0\r\n'
        'Content-Type: multipart/signed; protocol="application/pkcs7-signature"; micalg="sha-256"; boundary="sig1"\r\n'
        '\r\n'
        '--sig1\r\n'
        'Content-Type: text/plain; charset=utf-8\r\n'
        '\r\n'
        'Hello signed world.\r\n'
        '--sig1\r\n'
        'Content-Type: application/pkcs7-signature; name="smime.p7s"\r\n'
        'Content-Transfer-Encoding: base64\r\n'
        '\r\n'
        'MIIB\r\n'
        '--sig1--\r\n',
      ),
    );
    expect(result.message, isNotNull);
    final crypto = result.message!.cryptoStatus;
    expect(crypto.kind, MailCryptoKind.smimeSigned);
    expect(crypto.isSigned, isTrue);
    expect(crypto.isEncrypted, isFalse);
    expect(crypto.verified, isFalse);
    expect(crypto.micalg, 'sha-256');
  });

  test('classifies S/MIME application/pkcs7-mime encrypted vs signed-data', () {
    final enc = codec.parse(
      _eml(
        'From: alice@example.test\r\n'
        'To: bob@example.test\r\n'
        'Subject: Encrypted\r\n'
        'MIME-Version: 1.0\r\n'
        'Content-Type: application/pkcs7-mime; smime-type=enveloped-data; name="smime.p7m"\r\n'
        'Content-Transfer-Encoding: base64\r\n'
        '\r\n'
        'MIIB\r\n',
      ),
    );
    expect(enc.message!.cryptoStatus.kind, MailCryptoKind.smimeEncrypted);
    expect(enc.message!.cryptoStatus.isEncrypted, isTrue);
    expect(enc.message!.cryptoStatus.verified, isFalse);

    final opaqueSigned = codec.parse(
      _eml(
        'From: alice@example.test\r\n'
        'To: bob@example.test\r\n'
        'Subject: Opaque Signed\r\n'
        'MIME-Version: 1.0\r\n'
        'Content-Type: application/pkcs7-mime; smime-type=signed-data; name="smime.p7m"\r\n'
        'Content-Transfer-Encoding: base64\r\n'
        '\r\n'
        'MIIB\r\n',
      ),
    );
    expect(opaqueSigned.message!.cryptoStatus.kind, MailCryptoKind.smimeSigned);
    expect(opaqueSigned.message!.cryptoStatus.verified, isFalse);
  });

  test('classifies PGP/MIME signed and encrypted envelopes', () {
    final signed = codec.parse(
      _eml(
        'From: alice@example.test\r\n'
        'To: bob@example.test\r\n'
        'Subject: PGP Signed\r\n'
        'MIME-Version: 1.0\r\n'
        'Content-Type: multipart/signed; protocol="application/pgp-signature"; micalg="pgp-sha256"; boundary="pgp1"\r\n'
        '\r\n'
        '--pgp1\r\n'
        'Content-Type: text/plain; charset=utf-8\r\n'
        '\r\n'
        'PGP signed text.\r\n'
        '--pgp1\r\n'
        'Content-Type: application/pgp-signature; name="signature.asc"\r\n'
        '\r\n'
        '-----BEGIN PGP SIGNATURE-----\r\n'
        'AAAA\r\n'
        '-----END PGP SIGNATURE-----\r\n'
        '--pgp1--\r\n',
      ),
    );
    expect(signed.message!.cryptoStatus.kind, MailCryptoKind.pgpMimeSigned);
    expect(signed.message!.cryptoStatus.verified, isFalse);

    final encrypted = codec.parse(
      _eml(
        'From: alice@example.test\r\n'
        'To: bob@example.test\r\n'
        'Subject: PGP Encrypted\r\n'
        'MIME-Version: 1.0\r\n'
        'Content-Type: multipart/encrypted; protocol="application/pgp-encrypted"; boundary="pgp2"\r\n'
        '\r\n'
        '--pgp2\r\n'
        'Content-Type: application/pgp-encrypted\r\n'
        '\r\n'
        'Version: 1\r\n'
        '--pgp2\r\n'
        'Content-Type: application/octet-stream; name="encrypted.asc"\r\n'
        '\r\n'
        '-----BEGIN PGP MESSAGE-----\r\n'
        'BBBB\r\n'
        '-----END PGP MESSAGE-----\r\n'
        '--pgp2--\r\n',
      ),
    );
    expect(
      encrypted.message!.cryptoStatus.kind,
      MailCryptoKind.pgpMimeEncrypted,
    );
    expect(encrypted.message!.cryptoStatus.verified, isFalse);
  });

  test(
    'classifies inline OpenPGP blocks and ignores malformed/plain messages',
    () {
      final inlineSigned = codec.parse(
        _eml(
          'From: alice@example.test\r\n'
          'To: bob@example.test\r\n'
          'Subject: Inline Signed\r\n'
          'Content-Type: text/plain; charset=utf-8\r\n'
          '\r\n'
          '-----BEGIN PGP SIGNED MESSAGE-----\r\n'
          'Hash: SHA256\r\n'
          '\r\n'
          'Hello\r\n'
          '-----BEGIN PGP SIGNATURE-----\r\n'
          'CCCC\r\n'
          '-----END PGP SIGNATURE-----\r\n',
        ),
      );
      expect(
        inlineSigned.message!.cryptoStatus.kind,
        MailCryptoKind.pgpInlineSigned,
      );
      expect(inlineSigned.message!.cryptoStatus.verified, isFalse);

      final inlineEncrypted = codec.parse(
        _eml(
          'From: alice@example.test\r\n'
          'To: bob@example.test\r\n'
          'Subject: Inline Encrypted\r\n'
          'Content-Type: text/plain; charset=utf-8\r\n'
          '\r\n'
          '-----BEGIN PGP MESSAGE-----\r\n'
          'DDDD\r\n'
          '-----END PGP MESSAGE-----\r\n',
        ),
      );
      expect(
        inlineEncrypted.message!.cryptoStatus.kind,
        MailCryptoKind.pgpInlineEncrypted,
      );

      final truncated = codec.parse(
        _eml(
          'From: alice@example.test\r\n'
          'To: bob@example.test\r\n'
          'Subject: Truncated\r\n'
          'Content-Type: text/plain; charset=utf-8\r\n'
          '\r\n'
          '-----BEGIN PGP MESSAGE-----\r\n'
          'missing end block\r\n',
        ),
      );
      expect(truncated.message!.cryptoStatus.kind, MailCryptoKind.none);
    },
  );
}
