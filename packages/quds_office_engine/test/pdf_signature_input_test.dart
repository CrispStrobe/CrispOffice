import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:quds_office_engine/pdf_file.dart';
import 'package:test/test.dart';

Uint8List _fixture() =>
    File('test/fixtures/pdf_security/signed-current.pdf').readAsBytesSync();

void main() {
  test(
    'matches the ByteRange gap to physical Contents and removes padding',
    () {
      final bytes = _fixture();
      final input = PdfFile.open(bytes).signatureInputs().single;
      expect(input.status, PdfSignatureInputStatus.ready);
      expect(input.fieldName, 'Synthetic PDF signer');
      expect(input.cms!.first, 0x30);
      expect(bytes[input.gapStart], 0x3c);
      expect(bytes[input.gapEnd - 1], 0x3e);
      expect(
        input.cms!.length * 2,
        lessThan(input.gapEnd - input.gapStart - 2),
      );
    },
  );

  test('rejects a gap that includes even one adjacent PDF token', () {
    final bytes = _fixture();
    final starts = PdfFile.open(bytes).signatureInputs().single.gapStart;
    final token = starts.toString().padLeft(10, '0');
    final moved = (starts - 1).toString().padLeft(10, '0');
    final modified = latin1
        .decode(bytes)
        .replaceFirst('0000000000 $token', '0000000000 $moved');
    expect(
      PdfFile.open(latin1.encode(modified)).signatureInputs().single.status,
      PdfSignatureInputStatus.malformed,
    );
  });

  test('rejects non-hex characters and nonzero data after DER', () {
    final bytes = _fixture();
    final input = PdfFile.open(bytes).signatureInputs().single;
    bytes[input.gapEnd - 2] = 0x21;
    expect(
      PdfFile.open(bytes).signatureInputs().single.status,
      PdfSignatureInputStatus.malformed,
    );
    bytes[input.gapEnd - 2] = 0x31;
    expect(
      PdfFile.open(bytes).signatureInputs().single.status,
      PdfSignatureInputStatus.unsupported,
    );
  });

  test('a range shorter than the open file is never sent for verification', () {
    final appended = Uint8List.fromList([
      ..._fixture(),
      ...ascii.encode('% trailing bytes\n'),
    ]);
    final input = PdfFile.open(appended).signatureInputs().single;
    expect(input.status, PdfSignatureInputStatus.earlierRevision);
    expect(input.cms, isNull);
  });
}
