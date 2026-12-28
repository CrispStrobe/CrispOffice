// Groups of shapes in Word files, and shapes in their headers and footers.
import 'dart:convert';
import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

const _names =
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" '
    'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
    'xmlns:wp14="http://schemas.microsoft.com/office/word/2010/wordprocessingDrawing" '
    'xmlns:d="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:wpg="http://schemas.microsoft.com/office/word/2010/wordprocessingGroup" '
    'xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape"';

String _shape(
  String preset, {
  required String at,
  String text = '',
  String fill = '<d:solidFill><d:srgbClr val="156082"/></d:solidFill>',
}) =>
    '<wps:wsp><wps:cNvPr id="9" name="Part"/><wps:cNvSpPr/><wps:spPr><d:xfrm>'
    '$at</d:xfrm><d:prstGeom prst="$preset"><d:avLst/></d:prstGeom>$fill'
    '<d:ln w="12700" cap="flat"><d:solidFill><d:srgbClr val="AA1122"/>'
    '</d:solidFill></d:ln></wps:spPr><wps:style>'
    '<d:lnRef idx="1"><d:schemeClr val="accent1"/></d:lnRef>'
    '<d:fillRef idx="1"><d:schemeClr val="accent1"/></d:fillRef>'
    '<d:effectRef idx="0"><d:schemeClr val="accent1"/></d:effectRef>'
    '<d:fontRef idx="minor"><d:srgbClr val="FFFFFF"/></d:fontRef></wps:style>'
    '${text.isEmpty ? '' : '<wps:txbx><w:txbxContent>$text</w:txbxContent></wps:txbx>'}'
    '<wps:bodyPr lIns="0" tIns="12700" rIns="0" bIns="0" anchor="ctr"/>'
    '</wps:wsp>';

String _at(int x, int y, int cx, int cy) =>
    '<d:off x="$x" y="$y"/><d:ext cx="$cx" cy="$cy"/>';

/// Two shapes and a picture, in units half the size of those of the page.
String _group({String turn = ''}) =>
    '<wpg:wgp><wpg:cNvGrpSpPr/><wpg:grpSpPr><d:xfrm$turn>'
    '${_at(0, 0, 2540000, 1270000)}<d:chOff x="1000" y="2000"/>'
    '<d:chExt cx="1270000" cy="635000"/></d:xfrm></wpg:grpSpPr>'
    '${_shape('ellipse', at: _at(1000, 2000, 635000, 317500), text: '<w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:rPr><w:b/></w:rPr><w:t>In the group</w:t></w:r></w:p>')}'
    '${_shape('rect', at: _at(636000, 319500, 635000, 317500))}'
    '<pic:pic><pic:nvPicPr><pic:cNvPr id="3" name="P"/><pic:cNvPicPr/>'
    '</pic:nvPicPr><pic:blipFill><d:blip r:embed="rIdPic"/><d:stretch>'
    '<d:fillRect/></d:stretch></pic:blipFill><pic:spPr><d:xfrm>'
    '${_at(636000, 2000, 127000, 127000)}</d:xfrm><d:prstGeom prst="rect">'
    '<d:avLst/></d:prstGeom></pic:spPr></pic:pic></wpg:wgp>';

String _drawing(
  String content, {
  String needs = 'wpg',
  String size = 'cx="2540000" cy="1270000"',
  String vertical =
      '<wp:positionV relativeFrom="paragraph"><wp:posOffset>254000'
      '</wp:posOffset></wp:positionV>',
  String more = '',
}) =>
    '<w:r><mc:AlternateContent><mc:Choice Requires="$needs"><w:drawing>'
    '<wp:anchor distT="0" distB="0" distL="0" distR="0" simplePos="0" '
    'relativeHeight="2" behindDoc="0" locked="0" layoutInCell="1" '
    'allowOverlap="1"><wp:simplePos x="0" y="0"/>'
    '<wp:positionH relativeFrom="page"><wp:posOffset>1270000</wp:posOffset>'
    '</wp:positionH>$vertical<wp:extent $size/><wp:wrapNone/>'
    '<wp:docPr id="7" name="Group 7"/><wp:cNvGraphicFramePr/><d:graphic>'
    '<d:graphicData uri="http://schemas.microsoft.com/office/word/2010/'
    '${needs == 'wpg' ? 'wordprocessingGroup' : 'wordprocessingShape'}">'
    '$content</d:graphicData></d:graphic>$more</wp:anchor></w:drawing>'
    '</mc:Choice></mc:AlternateContent></w:r>';

final _png = PngBytes.fromVisual(
  OfficeVisual(
    kind: OfficeVisualKind.chartColumn,
    points: [ChartPoint(label: 'a', value: 1)],
    width: 80,
    height: 60,
  ),
);

/// A document with [runs] in its paragraph, and these headers and footers.
WmlDocument _open({
  String runs = '',
  String? header,
  String? footer,
  String? firstFooter,
}) {
  final package = OpcPackage.openBytes(
    WordSerializer().writeBytes(
      WmlDocument(
        sections: [
          WmlSection(
            blocks: [
              WmlParagraph(inlines: [WmlRun(text: 'x')]),
            ],
          ),
        ],
      ),
    ),
  );
  package.createPart('/word/media/one.png', 'image/png', _png);
  final links = package.relationshipsFor('/word/document.xml');
  links.add(
    type: RelationshipTypes.image,
    target: 'media/one.png',
    id: 'rIdPic',
  );
  final references = StringBuffer();
  void story(String name, String element, String type, String? content) {
    if (content == null) return;
    package.createPart(
      '/word/$name.xml',
      element == 'hdr'
          ? OfficeContentTypes.wordHeader
          : OfficeContentTypes.wordFooter,
      utf8.encode('<w:$element $_names>$content</w:$element>'),
    );
    final link = links.add(
      type: element == 'hdr'
          ? RelationshipTypes.header
          : RelationshipTypes.footer,
      target: '$name.xml',
    );
    references.write(
      '<w:${element == 'hdr' ? 'header' : 'footer'}Reference '
      'w:type="$type" r:id="${link.id}"/>',
    );
  }

  story('h1', 'hdr', 'default', header);
  story('f1', 'ftr', 'default', footer);
  story('f2', 'ftr', 'first', firstFooter);
  package
      .getPart('/word/document.xml')!
      .writeText(
        '<w:document $_names><w:body><w:p>$runs<w:r><w:t>Host</w:t></w:r></w:p>'
        '<w:p><w:r><w:br w:type="page"/><w:t>Second</w:t></w:r></w:p>'
        '<w:sectPr>$references<w:pgSz w:w="12240" w:h="15840"/>'
        '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" '
        'w:header="720" w:footer="720"/>'
        '${firstFooter == null ? '' : '<w:titlePg/>'}</w:sectPr></w:body>'
        '</w:document>',
      );
  return WordDeserializer().read(package);
}

WmlDocument _again(WmlDocument document) =>
    WordDeserializer().readBytes(WordSerializer().writeBytes(document));

OfficeVisual _picture(WmlDocument document) => document.sections.single.blocks
    .whereType<WmlParagraph>()
    .expand((paragraph) => paragraph.inlines)
    .whereType<WmlRun>()
    .map((run) => run.inlineVisual)
    .nonNulls
    .single
    .visual;

String _part(Uint8List file, String name) =>
    utf8.decode(ZipReader.fromBytes(file).read(name));

List<LaidOutBox> _drawings(WmlDocument document, int page) => [
  for (final box in WordLayoutEngine(
    font: null,
  ).layout(document).pages[page].frames)
    if (box.visual?.drawing != null) box,
];

void main() {
  test('a group is one picture of its shapes', () {
    final visual = _picture(_open(runs: _drawing(_group())));
    expect((visual.width, visual.height), (200, 100));
    expect(visual.imageBytes, isNull);
    final drawing = visual.drawing!;
    expect((drawing.width, drawing.height), (200, 100));
    final [ellipse, rectangle, picture] = drawing.shapes;
    expect(ellipse.preset, PmlShapePreset.ellipse);
    expect(ellipse.transform.xPoints, 0);
    expect(ellipse.transform.widthPoints, 100);
    expect(rectangle.transform.xPoints, 100);
    expect(rectangle.transform.yPoints, 50);
    expect(rectangle.fillColor, '156082');
    expect(rectangle.strokeColor, 'AA1122');
    expect(picture.visual!.imageBytes, _png);
    // The text has its own looks, and the color of the shape.
    expect(ellipse.text, 'In the group');
    expect(ellipse.displayTextAnchor, PmlTextAnchor.center);
    final paragraph = ellipse.richText.single;
    expect(paragraph.align, PmlTextAlign.center);
    expect(paragraph.runs.single.bold, isTrue);
    expect(paragraph.runs.single.color, 'FFFFFF');
    // Within the ellipse, below what the shape itself keeps free.
    expect(ellipse.textInsets.left, closeTo(100 * (1 - .7071) / 2, .1));
    expect(ellipse.textInsets.top, closeTo(50 * (1 - .7071) / 2 + 1, .1));
  });

  test('a group is saved as it was, with its pictures', () {
    var document = _open(runs: _drawing(_group()));
    for (var round = 0; round < 3; round++) {
      final file = WordSerializer().writeBytes(document);
      final xml = _part(file, 'word/document.xml');
      expect(xml, contains('Requires="wpg"'));
      expect(xml, contains('In the group'));
      expect('<wps:wsp'.allMatches(xml), hasLength(2));
      expect(
        xml,
        isNot(
          contains(
            'graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"',
          ),
        ),
      );
      XmlDocument.parse(xml);
      document = WordDeserializer().readBytes(file);
      final drawing = _picture(document).drawing!;
      expect(drawing.shapes, hasLength(3));
      expect(drawing.shapes.last.visual!.imageBytes, _png);
    }
  });

  test('a group can be made larger and turned', () {
    final document = _open(runs: _drawing(_group(turn: ' rot="1800000"')));
    final visual = _picture(document);
    expect(visual.picture.rotationDeg, 30);
    // Only the picture is turned, not its shapes once more.
    expect(visual.drawing!.shapes.first.transform.rot, 0);
    visual
      ..width = 400
      ..height = 100
      ..picture.rotationDeg = 90;
    final again = _picture(_again(document));
    expect((again.width, again.height), (400, 100));
    expect(again.picture.rotationDeg, 90);
    final drawing = again.drawing!;
    expect(drawing.width, 400);
    expect(drawing.shapes[1].transform.xPoints, 200);
    expect(drawing.shapes[1].transform.widthPoints, 200);
  });

  test('the shapes fill the size of their picture', () {
    final drawing = _picture(_open(runs: _drawing(_group()))).drawing!;
    final box = drawing.at(10, 20, 400, 50).elementAt(1).box;
    expect(box, (left: 210, top: 45, width: 200, height: 25));
  });

  test('a printed page has the shapes and the text of a group', () {
    final file = OfficePdfExport.word(_open(runs: _drawing(_group())));
    expect(PdfExtract.documentText(PdfFile.open(file)), contains('In the group'));
  });

  test('a copy of a document keeps the group', () {
    final source = _open(runs: _drawing(_group()));
    final copy = WmlDocument(
      sections: [WmlClone.section(source.sections.single)],
      package: source.package,
    );
    expect(_picture(copy).drawing!.shapes, hasLength(3));
    expect(_picture(_again(copy)).drawing!.shapes, hasLength(3));
  });

  test('a line in a header stands where the file has it', () {
    // A line from the top to the bottom margin, in the middle of the page.
    final header =
        '<w:p>${_drawing(
          _shape('line', at: _at(0, 0, 25400, 1270000), fill: ''),
          needs: 'wps',
          size: 'cx="25400" cy="1270000"',
          vertical: '<wp:positionV relativeFrom="page"><wp:align>center</wp:align></wp:positionV>',
          more: '<wp14:sizeRelH relativeFrom="margin"><wp14:pctWidth>0'
              '</wp14:pctWidth></wp14:sizeRelH><wp14:sizeRelV '
              'relativeFrom="margin"><wp14:pctHeight>100000</wp14:pctHeight>'
              '</wp14:sizeRelV>',
        )}<w:r><w:t>Head</w:t></w:r></w:p>';
    var document = _open(header: header);
    final plain = WordLayoutEngine(
      font: null,
    ).layout(_open(header: '<w:p><w:r><w:t>Head</w:t></w:r></w:p>'));
    for (var round = 0; round < 3; round++) {
      final box = _drawings(document, 0).single;
      expect((box.x, box.y), (100, 72));
      expect((box.width, box.height), (2, 648));
      expect(document.sections.single.header.single.text, 'Head');
      // It does not push the text down.
      expect(
        WordLayoutEngine(font: null).layout(document).pages.first.lines.first.y,
        plain.pages.first.lines.first.y,
      );
      final file = WordSerializer().writeBytes(document);
      final xml = _part(file, 'word/header1.xml');
      expect(xml, contains('<wp14:pctHeight>100000</wp14:pctHeight>'));
      expect('<w:p>'.allMatches(xml), hasLength(1));
      XmlDocument.parse(xml);
      document = WordDeserializer().readBytes(file);
    }
  });

  test('a shape in a footer has the number of its page', () {
    String field(String type) =>
        '<w:r><w:fldChar w:fldCharType="$type"/></w:r>';
    final text =
        '<w:p><w:r><w:t xml:space="preserve">Page </w:t></w:r>'
        '${field('begin')}<w:r><w:instrText xml:space="preserve"> PAGE   \\* '
        'MERGEFORMAT </w:instrText></w:r>${field('separate')}'
        '<w:r><w:t>1</w:t></w:r><w:r><w:t>2</w:t></w:r>${field('end')}</w:p>';
    final document = _open(
      footer:
          '<w:p>${_drawing(
            _shape('rect', at: _at(0, 0, 1270000, 254000), text: text),
            needs: 'wps',
            size: 'cx="1270000" cy="254000"',
          )}</w:p>',
      firstFooter: '<w:p><w:r><w:t>First</w:t></w:r></w:p>',
    );
    // The first page has another footer, without the shape.
    expect(_drawings(document, 0), isEmpty);
    final box = _drawings(document, 1).single;
    expect(box.visual!.drawing!.shapes.single.text, 'Page 2');
    expect(
      document
          .sections
          .single
          .footerVisuals
          .single
          .visual
          .drawing!
          .shapes
          .single
          .text,
      'Page 1',
    );
  });
}
