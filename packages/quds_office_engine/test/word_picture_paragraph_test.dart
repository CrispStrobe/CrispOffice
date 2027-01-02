import 'dart:convert';
import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
);

WmlParagraph _p(String text) => WmlParagraph(
  properties: WmlParagraphProps(spacingAfter: 0, lineSpacing: 1),
  inlines: [WmlRun(text: text)],
);

WmlVisual _picture({WmlParagraphProps? properties}) => WmlVisual(
  visual: OfficeVisual(
    kind: OfficeVisualKind.picture,
    imageBytes: _png,
    width: 60,
    height: 30,
  ),
  paragraphProperties: properties,
);

WmlDocument _document(List<WmlBlock> blocks) =>
    WmlDocument(sections: [WmlSection(blocks: blocks)]);

/// The room above and below the picture between two lines of text.
(double, double) _room(WmlDocument document) {
  final page = WordLayoutEngine(font: null).layout(document).pages.single;
  final box = page.frames.singleWhere((box) => box.visual != null);
  final [before, after] = page.lines;
  return (box.y - before.y - before.height, after.y - box.y - box.height);
}

/// [document] as a file whose picture has a paragraph without properties, and
/// whose paragraphs are spaced by the style for all of them.
WmlDocument _bare(WmlDocument document, {String spacing = ''}) {
  final package = OpcPackage.openBytes(
    Uint8List.fromList(WordSerializer().writeBytes(document)),
  );
  void edit(String path, String Function(String) change) {
    final part = package.getPart(path)!;
    part.writeText(change(part.readText()));
  }

  edit('/word/document.xml', (xml) {
    const own = '<w:pPr><w:spacing w:before="160" w:after="150"/></w:pPr>';
    expect(xml, contains(own));
    return xml.replaceAll(own, '');
  });
  edit('/word/styles.xml', (xml) {
    final start = xml.indexOf('<w:docDefaults>');
    final end = xml.indexOf('</w:docDefaults>');
    final defaults =
        '<w:docDefaults><w:pPrDefault><w:pPr>$spacing</w:pPr></w:pPrDefault>';
    return start < 0
        ? xml.replaceFirst(
            RegExp('(<w:styles[^>]*>)'),
            '${RegExp('<w:styles[^>]*>').stringMatch(xml)}'
            '$defaults</w:docDefaults>',
          )
        : xml.replaceRange(start, end, defaults);
  });
  return WordDeserializer().read(package);
}

void main() {
  final blocks = [_p('One'), _picture(), _p('Two')];

  test('a picture put in keeps its room when the file is opened again', () {
    final document = _document(blocks);
    final room = _room(document);
    expect(room.$1, closeTo(8, .01));
    expect(room.$2, closeTo(10, .01));
    var read = document;
    for (var save = 0; save < 2; save++) {
      read = WordDeserializer().readBytes(WordSerializer().writeBytes(read));
      expect(read.sections.single.blocks[1], isA<WmlVisual>());
      expect(_room(read), room);
    }
  });

  test('the style of all paragraphs spaces a picture that says nothing', () {
    final read = _bare(
      _document(blocks),
      spacing: '<w:spacing w:before="80" w:after="240"/>',
    );
    final picture = read.sections.single.blocks[1] as WmlVisual;
    expect(picture.paragraphProperties!.spacingBefore, 4);
    expect(picture.paragraphProperties!.spacingAfter, 12);
    final room = _room(read);
    expect(room.$1, closeTo(4, .01));
    // The picture stands on the line of the text, with the room below that.
    expect(room.$2, inInclusiveRange(13, 20));

    // It stays as the file had it.
    final again = WordDeserializer().readBytes(
      WordSerializer().writeBytes(read),
    );
    expect(_room(again), room);
  });

  test('a picture has no room of its own where the file gives none', () {
    final room = _room(_bare(_document(blocks)));
    expect(room.$1, closeTo(0, .01));
    expect(room.$2, inInclusiveRange(0, 6));
  });

  test('a cell is as high as the picture in it', () {
    final document = _document([
      WmlTable(
        grid: [100],
        rows: [
          WmlTableRow(
            cells: [
              WmlTableCell(blocks: [_picture()]),
            ],
          ),
        ],
      ),
    ]);
    final page = WordLayoutEngine(
      font: null,
    ).layout(_bare(document)).pages.single;
    final picture = page.frames.singleWhere((box) => box.visual != null);
    final cell = page.frames.firstWhere(
      (box) => box.kind == LaidOutBoxKind.tableCell,
    );
    final insets = WmlTableProps().cellInsets;
    expect(picture.y - cell.y, closeTo(insets.top, .01));
    expect(cell.height - insets.vertical, inInclusiveRange(30, 36));
  });

  test('a copy keeps the room', () {
    final picture = _picture(
      properties: WmlParagraphProps(spacingBefore: 5, spacingAfter: 6),
    );
    final copy = WmlClone.visual(picture);
    expect(copy.paragraphProperties!.spacingBefore, 5);
    copy.paragraphProperties!.spacingBefore = 1;
    expect(picture.paragraphProperties!.spacingBefore, 5);
  });
}
