// Shapes in the form that Word 2003 and older ones write (w:pict with VML).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:quds_office_engine/src/slide/shapes/custom_paths.dart';
import 'package:test/test.dart';

const _names =
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:o="urn:schemas-microsoft-com:office:office" '
    'xmlns:v="urn:schemas-microsoft-com:vml"';

const _place =
    'position:absolute;margin-left:20pt;margin-top:30pt;width:100pt;height:50pt';

WmlDocument _read(String pict, {String before = ''}) {
  final package = OpcPackage.openBytes(
    WordSerializer().writeBytes(WmlDocument.empty(text: 'Text')),
  );
  package
      .getPart('/word/document.xml')!
      .writeText(
        '<w:document $_names><w:body>$before<w:p><w:r><w:pict>$pict</w:pict>'
        '</w:r><w:r><w:t>Text</w:t></w:r></w:p></w:body></w:document>',
      );
  return WordDeserializer().read(package);
}

WmlDocument _again(WmlDocument document) =>
    WordDeserializer().readBytes(WordSerializer().writeBytes(document));

String _saved(WmlDocument document) => OpcPackage.openBytes(
  WordSerializer().writeBytes(document),
).getPart('/word/document.xml')!.readText();

Iterable<WmlFrame> _frames(WmlDocument document) =>
    document.sections.single.blocks.whereType<WmlFrame>();

/// The page contents of a PDF file.
String _contents(Uint8List pdf) {
  final text = latin1.decode(pdf);
  return [
    for (final part in RegExp(
      r'stream\n([\s\S]*?)\n?endstream',
    ).allMatches(text))
      () {
        try {
          return latin1.decode(zlib.decode(latin1.encode(part[1]!)));
        } on FormatException {
          return part[1]!;
        }
      }(),
  ].join('\n');
}

void main() {
  test('a rectangle has its place, its colors and its line', () {
    final document = _read(
      '<v:rect style="$_place" fillcolor="#ffcc00" strokecolor="red" '
      'strokeweight="2pt"><v:stroke dashstyle="dash"/></v:rect>',
    );
    for (final one in [document, _again(document)]) {
      final frame = _frames(one).single;
      expect([frame.width, frame.height], [100, 50]);
      expect([frame.x, frame.y], [20, 30]);
      expect([frame.fillColor, frame.strokeColor], ['FFCC00', 'FF0000']);
      expect(frame.shape!.preset, 'rect');
    }
    expect(_saved(document), contains('<a:prstDash val="dash"/>'));
  });

  test('ellipses, round corners and lines are those of today', () {
    for (final (pict, preset) in const [
      ('<v:oval style="$_place"/>', 'ellipse'),
      ('<v:roundrect style="$_place" arcsize="10923f"/>', 'roundRect'),
      ('<v:line style="position:absolute" from="0,0" to="90pt,40pt"/>', 'line'),
    ]) {
      final frame = _frames(_read(pict)).single;
      expect(frame.shape!.preset, preset, reason: pict);
    }
    // A level line has no height.
    final level = _frames(
      _read('<v:line style="position:absolute" from="5pt,9pt" to="90pt,9pt"/>'),
    ).single;
    expect([level.width, level.height], [85, 0]);
  });

  test('text in a shape can be read and changed', () {
    final document = _read(
      '<v:shape style="$_place" path="m0,0l21600,0,21600,21600,0,21600xe" '
      'coordsize="21600,21600" fillcolor="#ccffcc">'
      '<v:textbox inset="1pt,2pt,3pt,4pt"><w:txbxContent><w:p><w:r><w:rPr>'
      '<w:b/></w:rPr><w:t>Inside</w:t></w:r></w:p></w:txbxContent></v:textbox>'
      '</v:shape>',
    );
    final inside = _frames(document).single.blocks.single as WmlParagraph;
    expect(inside.text, 'Inside');
    (inside.inlines.single as WmlRun).text = 'Changed';
    final again = _frames(_again(document)).single;
    expect((again.blocks.single as WmlParagraph).text, 'Changed');
    expect(
      ((again.blocks.single as WmlParagraph).inlines.single as WmlRun)
          .properties
          .bold,
      isTrue,
    );
  });

  test('a template gives the outline, with its formulas', () {
    // A notch whose depth is the adjustment.
    const type =
        '<v:shapetype id="_x0000_t999" coordsize="21600,21600" adj="5400" '
        'path="m0,0l21600,0@1,10800,21600,21600,0,21600xe"><v:formulas>'
        '<v:f eqn="val #0"/><v:f eqn="sum width 0 @0"/></v:formulas>'
        '</v:shapetype>';
    String outline(String shape) => RegExp(
      '<a:pathLst>.*</a:pathLst>',
    ).firstMatch(_saved(_read('$type$shape')))![0]!;
    final own = outline('<v:shape type="#_x0000_t999" style="$_place"/>');
    final other = outline(
      '<v:shape type="#_x0000_t999" style="$_place" adj="10800"/>',
    );
    expect(own, contains('x="16200" y="10800"'));
    expect(other, contains('x="10800" y="10800"'));
  });

  test('a group is one picture of its shapes', () {
    final document = _read(
      '<v:group style="$_place" coordorigin="0,0" coordsize="1000,500">'
      '<v:rect style="position:absolute;left:0;top:0;width:400;height:500" '
      'fillcolor="#112233"/>'
      '<v:oval style="position:absolute;left:600;top:0;width:400;height:500" '
      'fillcolor="#445566"><v:textbox>'
      '<w:txbxContent><w:p><w:r><w:t>In it</w:t></w:r></w:p></w:txbxContent>'
      '</v:textbox></v:oval></v:group>',
    );
    final shapes = document.visuals.single.visual.drawing!.shapes;
    expect(shapes.map((shape) => shape.fillColor), ['112233', '445566']);
    expect(shapes.last.text, 'In it');
    expect(_saved(document), contains('<wpg:wgp'));
  });

  test('what would lose something stays as it is', () {
    for (final pict in const [
      '<v:rect style="width:0;height:1.5pt" o:hr="t" o:hralign="center"/>',
      '<v:shape style="$_place"><v:textpath on="t" string="Art"/></v:shape>',
      '<v:shape style="$_place" path="m0,0qq9,9xe"/>',
    ]) {
      final document = _read(pict);
      expect(_frames(document), isEmpty, reason: pict);
      final saved = _saved(document);
      expect(saved, contains('<w:pict'), reason: pict);
      expect(saved, isNot(contains('<w:drawing')), reason: pict);
    }
  });

  test('a text box stays as it is only if its text goes on in another', () {
    String box(String id, String next, String text) =>
        '<v:rect id="$id" style="$_place"><v:textbox '
        'style="mso-next-textbox:#$next"><w:txbxContent><w:p><w:r>'
        '<w:t>$text</w:t></w:r></w:p></w:txbxContent></v:textbox></v:rect>';
    // Word names the box itself if there is no other.
    expect(_frames(_read(box('a', 'a', 'Alone'))), hasLength(1));
    final chain = _read(
      box('b', 'c', 'Second'),
      before:
          '<w:p><w:r><w:pict>${box('a', 'b', 'First')}</w:pict></w:r></w:p>',
    );
    expect(_frames(chain), isEmpty);
    expect('<w:pict'.allMatches(_saved(chain)), hasLength(2));
  });

  test('parts without area or line are drawn so', () {
    // A filled box without a line, and a line without an area.
    final document = _read(
      '<v:shape style="$_place" coordsize="100,100" fillcolor="#ff0000" '
      'strokecolor="#0000ff" '
      'path="m0,0l100,0,100,100,0,100xnse m0,50l50,0,100,50nfe"/>',
    );
    final path = readCustomPathOf(_saved(document));
    expect(path.where((point) => point.bare && !point.close), hasLength(4));
    expect(path.where((point) => point.close), hasLength(1));
    final pdf = _contents(OfficePdfExport.word(document));
    expect('1 0 0 rg'.allMatches(pdf), isNotEmpty);
    expect('0 0 1 RG'.allMatches(pdf), isNotEmpty);
  });
}

List<PmlPathPoint> readCustomPathOf(String xml) {
  final geometry = RegExp('<a:custGeom>.*?</a:custGeom>').firstMatch(xml)![0]!;
  final element = XmlDocument.parse(
    '<x xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
    '$geometry</x>',
  ).root!.childElements.single;
  return readCustomPath(element, 1270000, 635000)!.points;
}
