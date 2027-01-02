// Where text from right to left begins, and lines without a height.
import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

const _names =
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape"';

WmlDocument _document(String body, {String styles = ''}) {
  final package = OpcPackage.openBytes(
    WordSerializer().writeBytes(WmlDocument.empty()),
  );
  package
      .getPart('/word/document.xml')!
      .writeText('<w:document $_names><w:body>$body</w:body></w:document>');
  package
      .getPart('/word/styles.xml')!
      .writeText('<w:styles $_names>$styles</w:styles>');
  return WordDeserializer().read(package);
}

WmlDocument _again(WmlDocument document) =>
    WordDeserializer().readBytes(WordSerializer().writeBytes(document));

String _paragraph(String properties) =>
    '<w:p><w:pPr>$properties</w:pPr><w:r><w:t>שלום</w:t></w:r></w:p>';

void main() {
  test('text from right to left begins on the right', () {
    final document = _document(
      [
        _paragraph('<w:bidi/>'),
        _paragraph('<w:bidi/><w:jc w:val="right"/>'),
        _paragraph('<w:pStyle w:val="Hebrew"/>'),
        _paragraph('<w:pStyle w:val="Hebrew"/><w:bidi w:val="0"/>'),
        _paragraph('<w:pStyle w:val="Middle"/><w:bidi/>'),
        _paragraph(''),
      ].join(),
      styles:
          '<w:style w:type="paragraph" w:default="1" w:styleId="Normal">'
          '<w:name w:val="Normal"/></w:style><w:style w:type="paragraph" '
          'w:styleId="Hebrew"><w:name w:val="Hebrew"/><w:pPr><w:bidi/></w:pPr>'
          '</w:style><w:style w:type="paragraph" w:styleId="Middle"><w:name '
          'w:val="Middle"/><w:pPr><w:jc w:val="center"/></w:pPr></w:style>',
    );
    for (final read in [document, _again(document)]) {
      expect(
        [for (final one in read.paragraphs) one.properties.justification],
        [
          WmlJustification.right,
          WmlJustification.left,
          WmlJustification.right,
          WmlJustification.left,
          WmlJustification.center,
          WmlJustification.left,
        ],
      );
    }
    // Nothing is said about it in the file that was not there before.
    final first = WordSerializer().writeBytes(document);
    final xml = OpcPackage.openBytes(
      first,
    ).getPart('/word/document.xml')!.readText();
    expect('<w:jc '.allMatches(xml), hasLength(1));
  });

  test('a level line stays level', () {
    String line(int width, int height) =>
        '<w:p><w:r><w:drawing><wp:anchor distT="0" distB="0" distL="0" '
        'distR="0" simplePos="0" relativeHeight="1" behindDoc="0" locked="0" '
        'layoutInCell="1" allowOverlap="1"><wp:simplePos x="0" y="0"/>'
        '<wp:positionH relativeFrom="column"><wp:posOffset>0</wp:posOffset>'
        '</wp:positionH><wp:positionV relativeFrom="paragraph"><wp:posOffset>0'
        '</wp:posOffset></wp:positionV><wp:extent cx="$width" cy="$height"/>'
        '<wp:wrapNone/><wp:docPr id="1" name="Line"/><wp:cNvGraphicFramePr/>'
        '<a:graphic><a:graphicData uri="http://schemas.microsoft.com/office/'
        'word/2010/wordprocessingShape"><wps:wsp><wps:cNvCnPr/><wps:spPr>'
        '<a:xfrm><a:off x="0" y="0"/><a:ext cx="$width" cy="$height"/>'
        '</a:xfrm><a:prstGeom prst="line"><a:avLst/></a:prstGeom><a:ln '
        'w="12700"><a:solidFill><a:srgbClr val="000000"/></a:solidFill></a:ln>'
        '</wps:spPr><wps:bodyPr/></wps:wsp></a:graphicData></a:graphic>'
        '</wp:anchor></w:drawing></w:r></w:p>';
    final document = _document(line(1270000, 0) + line(0, 635000));
    for (final read in [document, _again(document)]) {
      expect(
        [
          for (final block in read.sections.single.blocks)
            if (block is WmlFrame) ...[block.width, block.height],
        ],
        [100, 0, 0, 50],
      );
    }
    expect(WordLayoutEngine(font: null).layout(document).pages, isNotEmpty);
    expect(OfficePdfExport.word(document), isNotEmpty);
  });
}
