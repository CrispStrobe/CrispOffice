import 'dart:async';
import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

WmlParagraph _paragraph(
  String text, {
  WmlParagraphBorders? borders,
  WmlIndent indent = const WmlIndent(),
  String? shade,
}) => WmlParagraph(
  properties: WmlParagraphProps(
    spacingAfter: 6,
    indent: indent,
    shadingFill: shade,
  )..borders = borders,
  inlines: [WmlRun(text: text)],
);

WmlParagraphBorder _line(
  double width, {
  double space = 1,
  String color = '123456',
  String style = 'single',
}) => (style: style, color: color, width: width, space: space);

WmlParagraphBorders _only({
  WmlParagraphBorder? top,
  WmlParagraphBorder? left,
  WmlParagraphBorder? bottom,
  WmlParagraphBorder? right,
  WmlParagraphBorder? between,
}) => (top: top, left: left, bottom: bottom, right: right, between: between);

WmlDocument _document(List<WmlParagraph> paragraphs) => WmlDocument(
  sections: [
    WmlSection(blocks: [...paragraphs]),
  ],
);

LaidOutPage _page(List<WmlParagraph> paragraphs) =>
    WordLayoutEngine(font: null).layout(_document(paragraphs)).pages.single;

List<WordParagraphBox> _boxes(LaidOutPage page) => [
  for (final (index, box) in page.frames.indexed)
    if (box.kind == LaidOutBoxKind.paragraphShade)
      page.frames.paragraphBoxAt(index),
];

void main() {
  test('a line below is one line, and takes its room', () {
    final plain = _page([_paragraph('One'), _paragraph('Two')]);
    final page = _page([
      _paragraph('One', borders: _only(bottom: _line(1.5, space: 2))),
      _paragraph('Two'),
    ]);
    final line = _boxes(page).single.lines.single;
    final text = page.lines.first;
    expect(line.color, '123456');
    expect(line.weight, 1.5);
    expect(line.y1, text.y + text.height + 2 + .75);
    expect(line.y2, line.y1);
    expect([line.x1, line.x2], [72, page.width - 72]);
    expect(page.lines.last.y, plain.lines.last.y + 3.5);
  });

  test('lines stand beside the text and follow its indent', () {
    final page = _page([
      _paragraph(
        'One',
        borders: _only(
          left: _line(3, space: 8),
          right: _line(1, space: 4, color: '00FF00'),
        ),
        indent: const WmlIndent(left: 36, hanging: 18, right: 20),
        shade: 'EEEEEE',
      ),
    ]);
    final box = _boxes(page).single;
    expect(box.fill, 'EEEEEE');
    final [left, right] = box.lines;
    expect(left.x1, 72 + 18 - 8 - 1.5);
    expect(right.x1, page.width - 72 - 20 + 4 + .5);
    expect([left.color, right.color], ['123456', '00FF00']);
    expect([left.y1, left.y2], [box.y, box.y + box.height]);
  });

  test('a color alone makes a box, and another one begins anew', () {
    final properties = WmlParagraphProps()
      ..borders = _only(bottom: _line(1, color: 'FF0000'));
    expect(properties.borderColor, 'FF0000');
    expect(properties.copy().borders, properties.borders);
    properties.borderColor = 'FF0000';
    expect(properties.borders, WordParagraphBorders.box('FF0000'));
    expect(
      _boxes(
        _page([
          WmlParagraph(
            properties: properties,
            inlines: [WmlRun(text: 'One')],
          ),
        ]),
      ).single.lines,
      hasLength(4),
    );
    properties.borderColor = null;
    expect(properties.borders, isNull);
  });

  test('neighbours with the same lines share one box', () {
    final box = WordParagraphBorders.box('000000');
    final page = _page([
      for (final text in ['One', 'Two', 'Three'])
        _paragraph(text, borders: box),
      _paragraph('Other', borders: WordParagraphBorders.box('FF0000')),
    ]);
    final boxes = _boxes(page);
    List<bool> horizontal(WordParagraphBox box) => [
      for (final line in box.lines) line.y1 == line.y2,
    ];
    expect(boxes.map((box) => horizontal(box).where((it) => it).length), [
      1,
      0,
      1,
      2,
    ]);
    // Nothing is between them but the space of the paragraphs.
    for (var at = 1; at < 3; at++) {
      expect(boxes[at].y, boxes[at - 1].y + boxes[at - 1].height);
      final (above, below) = (page.lines[at - 1], page.lines[at]);
      expect(below.y, closeTo(above.y + above.height + 6, 1e-9));
    }
    expect(boxes[3].y, greaterThan(boxes[2].y + boxes[2].height));

    final between = _only(
      left: box.left,
      between: _line(1, space: 2, color: '0000FF'),
    );
    final divided = _page([
      for (final text in ['One', 'Two']) _paragraph(text, borders: between),
    ]);
    final line = _boxes(divided).last.lines.last;
    expect(line.color, '0000FF');
    expect(line.y1, divided.lines.last.y - 2.5);
    expect(
      divided.lines.last.y,
      closeTo(divided.lines.first.y + divided.lines.first.height + 11, 1e-9),
    );
  });

  test('a box is laid out the same after changes of a neighbour', () {
    final box = WordParagraphBorders.box('000000');
    final paragraphs = [
      for (var at = 0; at < 6; at++) _paragraph('Text $at', borders: box),
    ];
    final document = _document(paragraphs);
    final engine = WordLayoutEngine(font: null);
    var laid = engine.layout(document);
    List<Object> looks(LaidOutDocument laid) => [
      for (final box in _boxes(laid.pages.single)) '$box',
    ];
    for (final (at, borders) in [(3, null), (3, box), (0, null), (5, null)]) {
      paragraphs[at].properties.borders = borders;
      laid = engine.layout(
        document,
        reuse: laid,
        dirtyParagraphs: {paragraphs[at]},
      );
      expect(
        looks(laid),
        looks(WordLayoutEngine(font: null).layout(document)),
        reason: 'paragraph $at',
      );
    }
  });

  final borders = _only(
    left: _line(3, space: 8, color: '888888'),
    bottom: _line(.75, space: 3, style: 'double', color: 'CC0000'),
  );
  for (final (format, write, read)
      in <
        (
          String,
          Uint8List Function(WmlDocument),
          FutureOr<WmlDocument> Function(Uint8List),
        )
      >[
        ('DOCX', WordSerializer().writeBytes, WordDeserializer().readBytes),
        ('ODT', OdtDocumentWriter.writeBytes, OdtDocumentReader.readBytes),
      ]) {
    test('$format keeps each line', () async {
      var document = _document([
        _paragraph('One', borders: borders, indent: const WmlIndent(left: 36)),
        _paragraph('Two', borders: WordParagraphBorders.box('00AA00')),
      ]);
      for (var cycle = 0; cycle < 2; cycle++) {
        document = await read(write(document));
        final [one, two] = document.paragraphs.toList();
        expect(one.properties.borders, borders);
        expect(one.properties.indent.left, 36);
        expect(two.properties.borders, WordParagraphBorders.box('00AA00'));
        expect(two.properties.indent.left, 0);
      }
    });
  }
}
