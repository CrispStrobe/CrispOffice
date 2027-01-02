// Shapes and groups of shapes in ODT files.
import 'dart:convert';
import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

const _word =
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" '
    'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:wpg="http://schemas.microsoft.com/office/word/2010/wordprocessingGroup" '
    'xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape"';

final _png = PngBytes.fromVisual(
  OfficeVisual(
    kind: OfficeVisualKind.chartColumn,
    points: [ChartPoint(label: 'a', value: 1)],
    width: 80,
    height: 60,
  ),
);

String _shape(
  String preset, {
  String at = '<a:off x="0" y="0"/><a:ext cx="1905000" cy="952500"/>',
  String place = '',
  String guides = '',
  String text = '',
}) =>
    '<wps:wsp><wps:cNvPr id="9" name="Part"/><wps:cNvSpPr/><wps:spPr>'
    '<a:xfrm$place>$at</a:xfrm><a:prstGeom prst="$preset"><a:avLst>$guides'
    '</a:avLst></a:prstGeom><a:solidFill><a:srgbClr val="156082"/>'
    '</a:solidFill><a:ln w="12700"><a:solidFill><a:srgbClr val="AA1122"/>'
    '</a:solidFill></a:ln></wps:spPr>'
    '${text.isEmpty ? '' : '<wps:txbx><w:txbxContent>$text</w:txbxContent></wps:txbx>'}'
    '<wps:bodyPr lIns="25400" tIns="12700" rIns="25400" bIns="12700" '
    'anchor="ctr"/></wps:wsp>';

String _drawing(String content, {bool group = false, String wrap = 'None'}) =>
    '<w:r><mc:AlternateContent><mc:Choice Requires="wps"><w:drawing>'
    '<wp:anchor distT="0" distB="0" distL="114300" distR="114300" '
    'simplePos="0" relativeHeight="2" behindDoc="0" locked="0" '
    'layoutInCell="1" allowOverlap="1"><wp:simplePos x="0" y="0"/>'
    '<wp:positionH relativeFrom="column"><wp:posOffset>508000</wp:posOffset>'
    '</wp:positionH><wp:positionV relativeFrom="paragraph"><wp:posOffset>'
    '254000</wp:posOffset></wp:positionV><wp:extent cx="1905000" cy="952500"/>'
    '<wp:wrap$wrap${wrap == 'Square' ? ' wrapText="bothSides"' : ''}/>'
    '<wp:docPr id="7" name="Drawing 7" descr="Seen"/>'
    '<wp:cNvGraphicFramePr/><a:graphic><a:graphicData uri="http://schemas.'
    'microsoft.com/office/word/2010/wordprocessing${group ? 'Group' : 'Shape'}'
    '">$content</a:graphicData></a:graphic></wp:anchor></w:drawing>'
    '</mc:Choice></mc:AlternateContent></w:r>';

WmlDocument _docx(String runs) {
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
  package
      .relationshipsFor('/word/document.xml')
      .add(
        type: RelationshipTypes.image,
        target: 'media/one.png',
        id: 'rIdPic',
      );
  package
      .getPart('/word/document.xml')!
      .writeText(
        '<w:document $_word><w:body><w:p>$runs<w:r><w:t>Host</w:t></w:r></w:p>'
        '<w:sectPr><w:pgSz w:w="12240" w:h="15840"/>'
        '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" '
        'w:header="720" w:footer="720"/></w:sectPr></w:body></w:document>',
      );
  return WordDeserializer().read(package);
}

const _open =
    'xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
    'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
    'xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" '
    'xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" '
    'xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" '
    'xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" '
    'xmlns:xlink="http://www.w3.org/1999/xlink"';

Uint8List _odt(String body, {String styles = ''}) {
  final zip = ZipWriter()
    ..addFile(
      'mimetype',
      utf8.encode('application/vnd.oasis.opendocument.text'),
      store: true,
    )
    ..addFile(
      'content.xml',
      utf8.encode(
        '<office:document-content $_open><office:automatic-styles>$styles'
        '</office:automatic-styles><office:body><office:text>$body'
        '</office:text></office:body></office:document-content>',
      ),
    )
    ..addFile('Pictures/one.png', _png);
  return zip.close();
}

/// Blue with a red line, [place]d as LibreOffice says it.
String _style(
  String name, {
  String place =
      'style:wrap="run-through" style:run-through="foreground" '
      'style:horizontal-pos="from-left" style:horizontal-rel="paragraph" '
      'style:vertical-pos="from-top" style:vertical-rel="paragraph"',
  String more = '',
}) =>
    '<style:style style:name="$name" style:family="graphic">'
    '<style:graphic-properties draw:fill="solid" draw:fill-color="#0000ff" '
    'draw:stroke="solid" svg:stroke-width="2pt" svg:stroke-color="#ff0000" '
    'fo:padding="0in" $place loext:decorative="false" xmlns:loext="urn:org:'
    'documentfoundation:names:experimental:office:xmlns:loext:1.0"/>$more'
    '</style:style>';

List<WmlFrame> _frames(WmlDocument document) =>
    document.sections.first.blocks.whereType<WmlFrame>().toList();

OfficeVisual _group(WmlDocument document) => [
  for (final block in document.sections.first.blocks)
    if (block is WmlVisual)
      block.visual
    else if (block is WmlParagraph)
      for (final run in block.inlines.whereType<WmlRun>())
        ?run.inlineVisual?.visual,
].single;

String _part(Uint8List bytes, String name) =>
    utf8.decode(ZipReader.fromBytes(bytes).read(name));

void main() {
  group('from Word files', () {
    test('shapes keep their form, place and text', () async {
      final odt = OdtDocumentWriter.writeBytes(
        _docx(
          _drawing(
                _shape(
                  'star5',
                  text:
                      '<w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:rPr>'
                      '<w:b/></w:rPr><w:t>In it</w:t></w:r></w:p>',
                ),
              ) +
              _drawing(
                _shape(
                  'rightArrow',
                  place: ' rot="1800000" flipV="1"',
                  guides:
                      '<a:gd name="adj1" fmla="val 30000"/>'
                      '<a:gd name="adj2" fmla="val 60000"/>',
                ),
                wrap: 'Square',
              ),
        ),
      );
      final xml = _part(odt, 'content.xml');
      expect(xml, contains('draw:type="ooxml-star5"'));
      expect(xml, contains('draw:modifiers="30000 60000"'));
      expect(xml, isNot(contains('draw:text-box')));

      final back = await OdtDocumentReader.readBytes(odt);
      final [star, arrow] = _frames(back);
      expect(star.shape!.preset, 'star5');
      expect(star.width, closeTo(150, .1));
      expect(star.height, closeTo(75, .1));
      expect([star.x, star.y], [closeTo(40, .1), closeTo(20, .1)]);
      expect(star.place!.verticalReference, PictureVerticalReference.paragraph);
      expect(star.insetLeft, closeTo(2, .1));
      expect(star.textAlignment, WmlCellVerticalAlignment.center);
      expect(star.fillColor, '156082');
      expect(star.strokeColor, 'AA1122');
      final paragraph = star.blocks.single as WmlParagraph;
      expect(paragraph.text, 'In it');
      expect(paragraph.properties.justification, WmlJustification.center);
      expect((paragraph.inlines.single as WmlRun).properties.bold, isTrue);

      expect(arrow.shape!.preset, 'rightArrow');
      expect(arrow.shape!.guides, {'adj1': 30000, 'adj2': 60000});
      expect(arrow.wrap, WmlFrameWrap.square);
      expect(arrow.place!.wrapDistL, closeTo(9, .1));
      expect([arrow.x, arrow.y], [closeTo(40, .1), closeTo(20, .1)]);
      expect(arrow.width, closeTo(150, .1));
      final look = arrow.drawn!.transform;
      expect(look.rotationDegrees, closeTo(30, .1));
      expect(look.flipV, isTrue);

      final saved = _part(
        WordSerializer().writeBytes(back),
        'word/document.xml',
      );
      expect(saved, contains('prst="star5"'));
      expect(saved, contains('prst="rightArrow"'));
    });

    test('groups stay together, with their text and pictures', () async {
      final content =
          '<wpg:wgp><wpg:cNvGrpSpPr/><wpg:grpSpPr><a:xfrm>'
          '<a:off x="0" y="0"/><a:ext cx="1905000" cy="952500"/>'
          '<a:chOff x="0" y="0"/><a:chExt cx="3810000" cy="1905000"/>'
          '</a:xfrm></wpg:grpSpPr>'
          '${_shape('ellipse', at: '<a:off x="0" y="0"/><a:ext cx="1905000" cy="1905000"/>', text: '<w:p><w:pPr><w:spacing w:after="80"/></w:pPr><w:r><w:rPr><w:i/></w:rPr><w:t>One of two</w:t></w:r></w:p>')}'
          '${_shape('triangle', at: '<a:off x="1905000" y="952500"/><a:ext cx="1905000" cy="952500"/>')}'
          '<pic:pic><pic:nvPicPr><pic:cNvPr id="3" name="P"/><pic:cNvPicPr/>'
          '</pic:nvPicPr><pic:blipFill><a:blip r:embed="rIdPic"/><a:stretch>'
          '<a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm>'
          '<a:off x="1905000" y="0"/><a:ext cx="381000" cy="381000"/></a:xfrm>'
          '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
          '</wpg:wgp>';
      final odt = OdtDocumentWriter.writeBytes(
        _docx(_drawing(content, group: true)),
      );
      final xml = _part(odt, 'content.xml');
      expect(xml, contains('<draw:g '));
      expect(
        xml,
        isNot(contains(RegExp('<text:[^>]*>Drawing 7<'))),
        reason: xml,
      );

      final back = await OdtDocumentReader.readBytes(odt);
      final visual = _group(back);
      expect(visual.width, closeTo(150, .1));
      expect(visual.height, closeTo(75, .1));
      expect(
        [visual.offsetX, visual.offsetY],
        [closeTo(40, .1), closeTo(20, .1)],
      );
      expect(visual.picture.altDescription, 'Seen');
      final [round, triangle, picture] = visual.drawing!.shapes;
      expect(round.preset, PmlShapePreset.ellipse);
      expect(round.text, 'One of two');
      expect(round.richText.single.runs.single.italic, isTrue);
      expect(round.richText.single.spaceAfterPt, closeTo(4, .1));
      expect(triangle.preset, PmlShapePreset.triangle);
      expect(picture.visual!.imageBytes, _png);

      final docx = WordSerializer().writeBytes(back);
      expect(_part(docx, 'word/document.xml'), contains('<wpg:wgp'));
      final again = _group(WordDeserializer().readBytes(docx));
      expect(again.drawing!.shapes, hasLength(3));
      expect(again.drawing!.shapes.first.text, 'One of two');
      expect(again.drawing!.shapes.last.visual!.imageBytes, _png);
    });

    test('files without shapes name nothing of LibreOffice', () {
      final odt = OdtDocumentWriter.writeBytes(_docx(''));
      expect(_part(odt, 'content.xml'), isNot(contains('loext')));
      expect(_part(odt, 'styles.xml'), isNot(contains('loext')));
    });
  });

  group('from LibreOffice', () {
    test('drawn shapes are read with their text', () async {
      final document = await OdtDocumentReader.readBytes(
        _odt(
          '<text:p>Before '
          '<text:span text:style-name="T"><draw:custom-shape '
          'text:anchor-type="char" draw:z-index="4" draw:name="Shape1" '
          'draw:style-name="gr1" draw:text-style-name="P" svg:width="2in" '
          'svg:height="1in" svg:x="0.5in" svg:y="0.25in"><svg:title/>'
          '<svg:desc>What it is</svg:desc><text:p text:style-name="P">Two '
          '<text:s/>words</text:p><draw:enhanced-geometry svg:viewBox='
          '"0 0 21600 21600" draw:type="isosceles-triangle" draw:modifiers='
          '"10800" draw:enhanced-path="M ?f0 0 L 21600 21600 0 21600 Z N">'
          '<draw:equation draw:name="f0" draw:formula="\$0 "/>'
          '</draw:enhanced-geometry></draw:custom-shape></text:span>after'
          '<draw:line text:anchor-type="paragraph" draw:z-index="1" '
          'draw:style-name="gr1" svg:x1="2in" svg:y1="1in" svg:x2="1in" '
          'svg:y2="1.5in"/></text:p>',
          styles:
              '<style:style style:name="T" style:family="text"/>'
              '<style:style style:name="P" style:family="paragraph">'
              '<style:paragraph-properties fo:text-align="center"/>'
              '</style:style>'
              '${_style('gr1', more: '<style:text-properties fo:font-size="20pt"/>')}',
        ),
      );
      final paragraph = document.sections.first.blocks.first as WmlParagraph;
      expect(paragraph.text, 'Before after');
      final [triangle, line] = _frames(document);
      expect(triangle.shape!.description, 'What it is');
      expect(triangle.shape!.look.path, isNotEmpty);
      expect(triangle.fillColor, '0000FF');
      expect([triangle.x, triangle.y], [closeTo(36, .1), closeTo(18, .1)]);
      expect([triangle.width, triangle.height], [144, 72]);
      final text = triangle.blocks.single as WmlParagraph;
      expect(text.text, 'Two  words');
      expect(text.properties.justification, WmlJustification.center);
      expect(
        text.inlines.whereType<WmlRun>().first.properties.fontSizePoints,
        20,
      );
      expect(line.shape!.connector, isTrue);
      expect(line.hasTextBox, isFalse);
      expect(line.drawn!.transform.flipH, isTrue);
      expect([line.x, line.y], [closeTo(72, .1), closeTo(72, .1)]);
    });

    test('groups in the line are pictures there', () async {
      final document = await OdtDocumentReader.readBytes(
        _odt(
          '<text:p>A<draw:g text:anchor-type="as-char" draw:style-name="gr1" '
          'draw:name="Both"><draw:rect draw:style-name="gr1" svg:x="0in" '
          'svg:y="0in" svg:width="1in" svg:height="1in"><text:p>R</text:p>'
          '</draw:rect><draw:g><draw:ellipse draw:style-name="gr1" '
          'svg:x="2in" svg:y="0.5in" svg:width="1in" svg:height="1in"/>'
          '<draw:frame draw:style-name="gr1" svg:x="1in" svg:y="0in" '
          'svg:width="0.5in" svg:height="0.5in"><draw:image xlink:href='
          '"Pictures/one.png" xlink:type="simple"/></draw:frame></draw:g>'
          '</draw:g>B</text:p>',
          styles: _style('gr1'),
        ),
      );
      final paragraph = document.sections.first.blocks.single as WmlParagraph;
      expect(paragraph.text, 'A\uFFFCB');
      final visual = _group(document);
      expect(visual.picture.wrap, PictureWrap.inline);
      expect([visual.width, visual.height], [closeTo(216, .1), 108]);
      final shapes = visual.drawing!.shapes;
      expect(shapes.map((shape) => shape.text), ['R', '', '']);
      expect(shapes.last.visual!.imageBytes, _png);
    });

    test('shapes on the first page stand on it', () async {
      final document = await OdtDocumentReader.readBytes(
        _odt(
          '<draw:ellipse text:anchor-type="page" text:anchor-page-number="1" '
          'draw:style-name="gr1" svg:x="1in" svg:y="2in" svg:width="1in" '
          'svg:height="1in"/><text:p>Text</text:p>',
          styles: _style('gr1'),
        ),
      );
      final frame = _frames(document).single;
      expect(frame.anchor, WmlFrameAnchor.page);
      expect([frame.x, frame.y], [closeTo(72, .1), closeTo(144, .1)]);
      expect(frame.shape!.preset, 'ellipse');
    });

    test('text that a shape can not have is not lost silently', () async {
      for (final content in [
        '<text:p><text:note text:note-class="footnote"><text:note-citation>1'
            '</text:note-citation><text:note-body><text:p>N</text:p>'
            '</text:note-body></text:note></text:p>',
        '<text:p><text:page-number>1</text:page-number></text:p>',
      ]) {
        await expectLater(
          OdtDocumentReader.readBytes(
            _odt(
              '<text:p><draw:rect text:anchor-type="paragraph" '
              'draw:style-name="gr1" svg:x="1in" svg:y="2in" svg:width="1in" '
              'svg:height="1in">$content</draw:rect></text:p>',
              styles: _style('gr1'),
            ),
          ),
          throwsUnsupportedError,
        );
      }
    });
  });
}
