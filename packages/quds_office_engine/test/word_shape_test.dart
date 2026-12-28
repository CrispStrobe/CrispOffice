// Shapes in Word files: ellipses, arrows and boxes with colors of the theme.
import 'dart:convert';
import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

const _theme =
    '<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'name="T"><a:themeElements><a:clrScheme name="C">'
    '<a:dk1><a:sysClr val="windowText" lastClr="000000"/></a:dk1>'
    '<a:lt1><a:sysClr val="window" lastClr="FFFFFF"/></a:lt1>'
    '<a:dk2><a:srgbClr val="0E2841"/></a:dk2>'
    '<a:lt2><a:srgbClr val="E8E8E8"/></a:lt2>'
    '<a:accent1><a:srgbClr val="156082"/></a:accent1>'
    '<a:accent2><a:srgbClr val="E97132"/></a:accent2>'
    '</a:clrScheme><a:fmtScheme name="F"><a:lnStyleLst>'
    '<a:ln w="12700"/><a:ln w="19050"/><a:ln w="25400"/>'
    '</a:lnStyleLst></a:fmtScheme></a:themeElements></a:theme>';

String _style({int line = 2, int fill = 1, String font = 'lt1'}) =>
    '<wps:style><a:lnRef idx="$line"><a:schemeClr val="accent2"/></a:lnRef>'
    '<a:fillRef idx="$fill"><a:schemeClr val="accent1"/></a:fillRef>'
    '<a:effectRef idx="0"><a:schemeClr val="accent1"/></a:effectRef>'
    '<a:fontRef idx="minor"><a:schemeClr val="$font"/></a:fontRef>'
    '</wps:style>';

String _form(String preset, {String more = '', String place = ''}) =>
    '<wps:spPr><a:xfrm$place><a:off x="0" y="0"/>'
    '<a:ext cx="1905000" cy="952500"/></a:xfrm>'
    '<a:prstGeom prst="$preset"><a:avLst/></a:prstGeom>$more</wps:spPr>';

String _shape(
  String form, {
  String? style,
  String text = '<w:p><w:r><w:t>Inside</w:t></w:r></w:p>',
  String body = '<wps:bodyPr anchor="ctr"/>',
  bool connector = false,
}) =>
    '<w:r><mc:AlternateContent><mc:Choice Requires="wps"><w:drawing>'
    '<wp:anchor distT="0" distB="0" distL="0" distR="0" simplePos="0" '
    'relativeHeight="2" behindDoc="0" locked="0" layoutInCell="1" '
    'allowOverlap="1"><wp:simplePos x="0" y="0"/>'
    '<wp:positionH relativeFrom="column"><wp:posOffset>127000</wp:posOffset>'
    '</wp:positionH><wp:positionV relativeFrom="paragraph">'
    '<wp:posOffset>254000</wp:posOffset></wp:positionV>'
    '<wp:extent cx="1905000" cy="952500"/><wp:wrapNone/>'
    '<wp:docPr id="7" name="Oval 7" descr="What it means"/>'
    '<wp:cNvGraphicFramePr/><a:graphic><a:graphicData '
    'uri="http://schemas.microsoft.com/office/word/2010/wordprocessingShape">'
    '<wps:wsp>${connector ? '<wps:cNvCnPr/>' : '<wps:cNvSpPr/>'}'
    '$form${style ?? _style()}'
    '${text.isEmpty ? '' : '<wps:txbx><w:txbxContent>$text</w:txbxContent></wps:txbx>'}'
    '$body</wps:wsp></a:graphicData></a:graphic></wp:anchor></w:drawing>'
    '</mc:Choice></mc:AlternateContent></w:r>';

const _w = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const _names =
    'xmlns:w="$_w" '
    'xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" '
    'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape"';

/// A file with [runs] in the second paragraph.
Uint8List _file(String runs) {
  final blank = ZipReader.fromBytes(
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
  final file = ZipWriter();
  for (final entry in blank.entries) {
    if (entry.fileName == 'word/theme/theme1.xml') continue;
    file.addFile(
      entry.fileName,
      entry.fileName == 'word/document.xml'
          ? utf8.encode(
              '<w:document $_names><w:body><w:p><w:r><w:t>Before</w:t></w:r>'
              '</w:p><w:p>$runs<w:r><w:t>Host</w:t></w:r></w:p>'
              '<w:sectPr><w:pgSz w:w="12240" w:h="15840"/><w:pgMar w:top="1440" '
              'w:right="1440" w:bottom="1440" w:left="1440"/></w:sectPr>'
              '</w:body></w:document>',
            )
          : blank.read(entry.fileName),
    );
  }
  file.addFile('word/theme/theme1.xml', utf8.encode(_theme));
  return file.close();
}

WmlFrame _frameOf(WmlDocument document) =>
    document.sections.single.blocks.whereType<WmlFrame>().single;

(WmlDocument, WmlFrame) _read(String runs) {
  final document = WordDeserializer().readBytes(_file(runs));
  return (document, _frameOf(document));
}

String _xmlOf(WmlDocument document) => utf8.decode(
  ZipReader.fromBytes(
    WordSerializer().writeBytes(document),
  ).read('word/document.xml'),
);

void main() {
  test('an ellipse has its form, and the colors of the theme', () {
    final (_, frame) = _read(_shape(_form('ellipse')));
    expect(frame.fillColor, '156082');
    expect(frame.strokeColor, 'E97132');
    final drawn = frame.drawn!;
    expect(drawn.preset, PmlShapePreset.ellipse);
    expect(drawn.fillColor, '156082');
    expect(drawn.strokeWidth, 1.5);
    // Its text is white, as nothing else is said.
    final text = frame.blocks.single as WmlParagraph;
    expect((text.inlines.single as WmlRun).properties.color, 'FFFFFF');
  });

  test('a shape is saved as it was', () {
    final (document, _) = _read(_shape(_form('ellipse')));
    final xml = _xmlOf(document);
    expect(xml, contains('prst="ellipse"'));
    expect(xml, contains('<a:schemeClr val="accent1"'));
    expect(xml, contains('name="Oval 7"'));
    expect(xml, contains('descr="What it means"'));
    // The color of its text is still not said.
    expect(xml, isNot(contains('w:val="FFFFFF"')));
    expect(xml, contains('<v:oval '));
    final again = _frameOf(
      WordDeserializer().readBytes(WordSerializer().writeBytes(document)),
    );
    expect(again.drawn!.preset, PmlShapePreset.ellipse);
    expect(again.fillColor, '156082');
  });

  test('a shape can get other colors and another size', () {
    final (document, frame) = _read(_shape(_form('ellipse')));
    frame
      ..fillColor = 'FFCC00'
      ..strokeColor = null
      ..width = 300;
    expect(frame.drawn!.fillColor, 'FFCC00');
    expect(frame.drawn!.strokeColor, isEmpty);
    final saved = _frameOf(
      WordDeserializer().readBytes(WordSerializer().writeBytes(document)),
    );
    expect(saved.fillColor, 'FFCC00');
    expect(saved.strokeColor, isNull);
    expect(saved.width, 300);
    expect(saved.drawn!.preset, PmlShapePreset.ellipse);
  });

  test('a line keeps its arrow and its direction', () {
    final (document, frame) = _read(
      _shape(
        _form(
          'straightConnector1',
          more: '<a:ln><a:tailEnd type="triangle"/></a:ln>',
          place: ' flipV="1"',
        ),
        style: _style(fill: 0, font: 'tx1'),
        text: '',
        body: '<wps:bodyPr/>',
        connector: true,
      ),
    );
    for (final frame in [
      frame,
      _frameOf(
        WordDeserializer().readBytes(WordSerializer().writeBytes(document)),
      ),
    ]) {
      expect(frame.hasTextBox, isFalse);
      expect(frame.drawn!.preset, PmlShapePreset.connector);
      expect(frame.drawn!.lineEnd, PmlLineEnd.triangle);
      expect(frame.drawn!.transform.flipV, isTrue);
      expect(frame.drawn!.strokeColor, 'E97132');
    }
    expect(_xmlOf(document), contains('<wps:cNvCnPr'));
  });

  test('a rectangle with colors of the theme is a box', () {
    final (_, frame) = _read(_shape(_form('rect')));
    expect(frame.drawn, isNull);
    expect(frame.fillColor, '156082');
    expect(frame.lineStyle.widthPoints, 1.5);
  });

  test('text stands in the middle, and inside of the form', () {
    LaidOutLine line(LaidOutDocument laid, WmlFrame frame) =>
        laid.pages.single.lines.singleWhere(
          (line) => identical(line.sourceParagraph, frame.blocks.single),
        );
    LaidOutBox box(LaidOutDocument laid) =>
        laid.pages.single.frames.singleWhere((box) => box.frame != null);
    for (final (anchor, share) in [('t', 0.0), ('ctr', 0.5), ('b', 1.0)]) {
      final (document, frame) = _read(
        _shape(
          _form('ellipse'),
          body:
              '<wps:bodyPr lIns="0" tIns="0" rIns="0" bIns="0" '
              'anchor="$anchor"/>',
        ),
      );
      final laid = WordLayoutEngine(font: null).layout(document);
      final (at, text) = (box(laid), line(laid, frame));
      const edge = .14645;
      expect(text.x, closeTo(at.x + edge * at.width, .5));
      final free = at.height * (1 - 2 * edge) - text.height;
      expect(
        text.y,
        closeTo(at.y + edge * at.height + share * free, 1),
        reason: anchor,
      );
    }
  });

  test('a filled form hides only the text behind it', () {
    final (document, frame) = _read(_shape(_form('ellipse')));
    final page = WordLayoutEngine(font: null).layout(document).pages.single;
    final box = page.frames.singleWhere((box) => box.frame == frame);
    final outline = WordCoveredText.outlineOf(box).single;
    expect(outline, hasLength(greaterThan(20)));
    for (final (x, y) in outline) {
      final across = (x - box.x) / box.width * 2 - 1;
      final down = (y - box.y) / box.height * 2 - 1;
      expect(across * across + down * down, closeTo(1, .01));
    }
  });

  test('a turned form is turned', () {
    final (_, frame) = _read(_shape(_form('rect', place: ' rot="5400000"')));
    final outline = WmlShape.outline(frame.drawn!, 0, 0, 100, 40).single;
    final across = [for (final (x, _) in outline) x]..sort();
    expect(across.first, closeTo(30, .01));
    expect(across.last, closeTo(70, .01));
  });
}
