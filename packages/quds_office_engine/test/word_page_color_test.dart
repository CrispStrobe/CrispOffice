// The color of the pages (w:background).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

const _names =
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:v="urn:schemas-microsoft-com:vml"';

WmlDocument _document(String background, {bool shown = true}) {
  final bytes = WordSerializer().writeBytes(
    WmlDocument.empty(text: 'Text')..pageColor = shown ? '000001' : null,
  );
  final package = OpcPackage.openBytes(bytes);
  package
      .getPart('/word/document.xml')!
      .writeText(
        '<w:document $_names>$background<w:body><w:p><w:r><w:t>Text</w:t></w:r>'
        '</w:p></w:body></w:document>',
      );
  return WordDeserializer().read(package);
}

String _xml(WmlDocument document, [String part = 'document']) =>
    OpcPackage.openBytes(
      WordSerializer().writeBytes(document),
    ).getPart('/word/$part.xml')!.readText();

/// The page contents of a PDF file.
String _contents(Uint8List pdf) {
  final text = latin1.decode(pdf);
  final result = StringBuffer();
  for (final part in RegExp(
    r'stream\n([\s\S]*?)\n?endstream',
  ).allMatches(text)) {
    try {
      result.write(latin1.decode(zlib.decode(latin1.encode(part[1]!))));
    } on FormatException {
      result.write(part[1]);
    }
  }
  return '$result';
}

void main() {
  test('is read, changed and written', () {
    final document = _document('<w:background w:color="ffffcc"/>');
    expect(document.pageColor, 'FFFFCC');
    final again = WordDeserializer().readBytes(
      WordSerializer().writeBytes(document),
    );
    expect(again.pageColor, 'FFFFCC');

    document.pageColor = 'E8F1FB';
    expect(_xml(document), contains('<w:background w:color="E8F1FB"/>'));
    document.pageColor = null;
    expect(_xml(document), isNot(contains('background')));

    final fresh = WmlDocument.empty(text: 'Text')..pageColor = 'F4ECD8';
    expect(_xml(fresh, 'settings'), contains('displayBackgroundShape'));
    expect(
      WordDeserializer()
          .readBytes(WordSerializer().writeBytes(fresh))
          .pageColor,
      'F4ECD8',
    );
  });

  test('keeps what Word does not show, and gradients', () {
    const gradient =
        '<w:background w:color="AABBCC"><v:background id="x"><v:fill '
        'type="gradient"/></v:background></w:background>';
    final hidden = _document(gradient, shown: false);
    expect(hidden.pageColor, isNull);
    expect(_xml(hidden), contains('type="gradient"'));
    final shown = _document(gradient);
    expect(shown.pageColor, 'AABBCC');
    expect(_xml(shown), contains('type="gradient"'));
    // A picture would point to a part that can be gone.
    final picture = _document(
      '<w:background w:color="AABBCC"><v:background id="x"><v:fill r:id="rId9" '
      'type="frame"/></v:background></w:background>',
    );
    expect(_xml(picture), isNot(contains('rId9')));
    expect(_xml(picture), contains('AABBCC'));
  });

  test('is in PDF and ODT files', () async {
    final document = WmlDocument.empty(text: 'Text')..pageColor = 'FF0000';
    expect(
      _contents(OfficePdfExport.word(document)),
      contains(RegExp(r'\b1(\.0+)? 0(\.0+)? 0(\.0+)? rg')),
    );
    final odt = OdtDocumentWriter.writeBytes(document);
    expect((await OdtDocumentReader.readBytes(odt)).pageColor, 'FF0000');
    expect((await OdtDocumentReader.openBytes(odt)).pageColor, 'FF0000');
  });
}
