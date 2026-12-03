import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:quds_office_engine/pdf_file.dart';
import 'package:test/test.dart';

Uint8List _fixture() =>
    File('test/fixtures/pdf_security/signed-current.pdf').readAsBytesSync();

Uint8List _incremental() =>
    File('test/fixtures/pdf_security/signed-incremental.pdf').readAsBytesSync();

Uint8List _append(
  Uint8List original,
  Map<int, String> objects, {
  bool link = true,
}) {
  final initial = latin1.decode(original);
  final previous = RegExp(r'startxref\s*(\d+)').allMatches(initial).last[1]!;
  final offsets = <int, int>{
    if (!link)
      for (final object in RegExp(
        r'^(\d+) 0 obj',
        multiLine: true,
      ).allMatches(initial))
        int.parse(object[1]!): object.start,
  };
  final buffer = StringBuffer(initial);
  for (final MapEntry(key: id, value: content) in objects.entries) {
    offsets[id] = buffer.length;
    buffer.write('$id 0 obj\n$content\nendobj\n');
  }
  final xref = buffer.length;
  final ids = offsets.keys.toList()..sort();
  buffer.writeln('xref');
  for (final id in ids) {
    buffer.write(
      '$id 1\n${offsets[id]!.toString().padLeft(10, '0')} 00000 n \n',
    );
  }
  final size = ids.last < 6 ? 7 : ids.last + 1;
  buffer.write(
    'trailer\n<</Size $size /Root 1 0 R ${link ? '/Prev $previous' : ''}>>'
    '\nstartxref\n$xref\n%%EOF\n',
  );
  return latin1.encode(buffer.toString());
}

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
      expect(input.signedEnd, bytes.length);
      expect(input.laterRevisions, 0);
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

  test('trailing bytes without an incremental revision remain unverified', () {
    final appended = Uint8List.fromList([
      ..._fixture(),
      ...ascii.encode('% trailing bytes\n'),
    ]);
    final input = PdfFile.open(appended).signatureInputs().single;
    expect(input.status, PdfSignatureInputStatus.earlierRevision);
    expect(input.cms, isNull);
  });

  test('validates the signed prefix before two subsequent revisions', () {
    final original = _fixture();
    final current = PdfFile.open(_incremental());
    final input = current.signatureInputs().single;
    final expected = PdfFile.open(original).signatureInputs().single;
    expect(current.info.title, 'Unsigned later metadata');
    expect(input.status, PdfSignatureInputStatus.ready);
    expect(input.signedEnd, original.length);
    expect(input.laterRevisions, 2);
    expect(input.cms, expected.cms);
    expect(
      (input.gapStart, input.gapEnd),
      (expected.gapStart, expected.gapEnd),
    );
  });

  test('links the signed prefix through a later cross-reference stream', () {
    final original = _fixture();
    final previous = RegExp(
      r'startxref\s*(\d+)',
    ).allMatches(latin1.decode(original)).last[1]!;
    final xrefOffset = original.length;
    final row = ByteData(7)
      ..setUint8(0, 1)
      ..setUint32(1, xrefOffset);
    final file = PdfFile.open(
      Uint8List.fromList([
        ...original,
        ...ascii.encode(
          '7 0 obj\n<</Type/XRef /Size 8 /Index[7 1] /W[1 4 2] '
          '/Prev $previous /Root 1 0 R /Length 7>>\nstream\n',
        ),
        ...row.buffer.asUint8List(),
        ...ascii.encode('\nendstream\nendobj\nstartxref\n$xrefOffset\n%%EOF\n'),
      ]),
    );
    final signature = file.signatureInputs().single;
    expect(signature.status, PdfSignatureInputStatus.ready);
    expect(signature.signedEnd, original.length);
    expect(signature.laterRevisions, 1);
  });

  test('an unlinked historical xref cannot establish a signed revision', () {
    final file = PdfFile.open(
      _append(_fixture(), {7: '<</Title(Replacement)>>'}, link: false),
    );
    expect(
      file.signatureInputs().single.status,
      PdfSignatureInputStatus.earlierRevision,
    );
  });

  test('uses the historical field name when an update renames the field', () {
    final file = PdfFile.open(
      _append(_fixture(), {
        5: '<</Type/Annot /Subtype/Widget /FT/Sig /T(Later field title) /V 6 0 R /Rect[20 60 160 90] /P 3 0 R /F 4>>',
      }),
    );
    expect(file.form.fields.single.name, 'Later field title');
    final signature = file.signatureInputs().single;
    expect(signature.status, PdfSignatureInputStatus.ready);
    expect(signature.fieldName, 'Synthetic PDF signer');
    expect(signature.laterRevisions, 1);
  });

  test('a newly introduced field cannot inherit verification of earlier bytes', () {
    final file = PdfFile.open(
      _append(_fixture(), {
        1: '<</Type/Catalog /Pages 2 0 R /AcroForm<</Fields[8 0 R] /SigFlags 3>>>>',
        8: '<</Type/Annot /Subtype/Widget /FT/Sig /T(Added field) /V 6 0 R /Rect[20 60 160 90] /P 3 0 R /F 4>>',
      }),
    );
    expect(file.form.fields.single.name, 'Added field');
    final signature = file.signatureInputs().single;
    expect(signature.status, PdfSignatureInputStatus.earlierRevision);
    expect(signature.cms, isNull);
  });

  test('two signatures use their own signed endpoints in one document', () {
    final bytes = File(
      'test/fixtures/pdf_security/signed-twice.pdf',
    ).readAsBytesSync();
    final signatures = PdfFile.open(bytes).signatureInputs();
    expect(
      signatures.map((input) => input.status),
      everyElement(PdfSignatureInputStatus.ready),
    );
    expect(signatures.map((input) => input.fieldName), [
      'Synthetic PDF signer',
      'Synthetic PDF second signer',
    ]);
    expect(signatures.map((input) => input.signedEnd), [
      _fixture().length,
      bytes.length,
    ]);
    expect(signatures.map((input) => input.laterRevisions), [3, 0]);
  });
}
