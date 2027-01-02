// Text boxes that have their place beside a paragraph, Word's default.
import 'dart:convert';
import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

const _sentence =
    'The committee reviewed the proposal and agreed that the timeline is '
    'realistic, provided that the funding arrives in time. ';

WmlParagraph _p(String text) => WmlParagraph(inlines: [WmlRun(text: text)]);

WmlFrame _box(
  String text, {
  double x = 0,
  double y = 0,
  double width = 120,
  double height = 40,
  WmlFrameWrap wrap = WmlFrameWrap.square,
  PictureWrap behind = PictureWrap.inFront,
  PictureWrapSide side = PictureWrapSide.bothSides,
  PictureHorizontalReference horizontal = PictureHorizontalReference.column,
  PictureVerticalReference vertical = PictureVerticalReference.paragraph,
  PictureHorizontalAlignment? align,
  PictureVerticalAlignment? alignVertical,
  double distance = 9,
}) => WmlFrame(
  x: x,
  y: y,
  width: width,
  height: height,
  wrap: wrap,
  fillColor: 'FFFF99',
  strokeColor: '000000',
  blocks: [_p(text)],
  place:
      PictureAdjust(
          wrap: switch (wrap) {
            WmlFrameWrap.none => behind,
            WmlFrameWrap.square => PictureWrap.square,
            WmlFrameWrap.topBottom => PictureWrap.topAndBottom,
          },
          wrapSide: side,
          horizontalReference: horizontal,
          verticalReference: vertical,
          horizontalAlignment: align,
          verticalAlignment: alignVertical,
        )
        ..wrapDistL = distance
        ..wrapDistR = distance,
);

WmlDocument _document(List<WmlBlock> blocks) =>
    WmlDocument(sections: [WmlSection(blocks: blocks)]);

LaidOutDocument _layout(WmlDocument document) =>
    WordLayoutEngine(font: null).layout(document, updateFields: false);

LaidOutBox _boxOf(LaidOutDocument laid, WmlFrame frame) => laid.pages
    .expand((page) => page.frames)
    .singleWhere((box) => identical(box.frame, frame));

List<LaidOutLine> _linesOf(LaidOutDocument laid, WmlParagraph paragraph) => [
  for (final page in laid.pages)
    for (final line in page.lines)
      if (identical(line.sourceParagraph, paragraph)) line,
];

String _xml(Uint8List docx) =>
    utf8.decode(ZipReader.fromBytes(docx).read('word/document.xml'));

void main() {
  group('layout', () {
    test('a box stands beside its paragraph, and its text beside the box', () {
      final host = _p(_sentence * 4);
      final frame = _box('Box', x: 150, y: 10);
      final laid = _layout(
        _document([_p(_sentence), _p(_sentence), host, frame, _p(_sentence)]),
      );
      final box = _boxOf(laid, frame);
      final lines = _linesOf(laid, host);
      expect(box.y, closeTo(lines.first.y + 10, 0.5));
      expect(box.x, closeTo(72 + 150, 0.5));
      // The text in the box is in the box.
      final inside = _linesOf(laid, frame.blocks.single as WmlParagraph).single;
      expect(inside.y, greaterThanOrEqualTo(box.y));
      expect(inside.x, greaterThan(box.x));
      // No line of the paragraph runs through the box.
      for (final line in lines) {
        if (line.y + line.height <= box.y || line.y >= box.y + box.height) {
          continue;
        }
        for (final glyph in line.glyphs) {
          if (glyph.glyph.codePoint == 0x20) continue;
          expect(
            glyph.x + glyph.advance <= box.x + 0.5 ||
                glyph.x >= box.x + box.width - 0.5,
            isTrue,
          );
        }
      }
    });

    test('a box goes with its paragraph to the next page', () {
      final host = _p('Host');
      final frame = _box('Box', x: 10, y: 4);
      final laid = _layout(
        _document([
          for (var i = 0; i < 70; i++) _p('Line $i'),
          host,
          frame,
          _p('End'),
        ]),
      );
      expect(laid.pages.length, greaterThan(1));
      final line = _linesOf(laid, host).single;
      expect(_boxOf(laid, frame).y, closeTo(line.y + 4, 0.5));
      expect(
        laid.pages.indexWhere((page) => page.lines.contains(line)),
        laid.pages.indexWhere(
          (page) => page.frames.any((box) => identical(box.frame, frame)),
        ),
      );
    });

    test('alignments count from the margins', () {
      final frame = _box(
        'Box',
        horizontal: PictureHorizontalReference.margin,
        vertical: PictureVerticalReference.margin,
        align: PictureHorizontalAlignment.right,
        alignVertical: PictureVerticalAlignment.bottom,
      );
      final document = _document([_p(_sentence), frame, _p(_sentence)]);
      final section = document.sections.single;
      final box = _boxOf(_layout(document), frame);
      expect(
        box.x + box.width,
        closeTo(section.pageSize.width - section.margins.right, 0.5),
      );
      expect(
        box.y + box.height,
        closeTo(section.pageSize.height - section.margins.bottom, 0.5),
      );
    });

    test('text of a cell goes beside the box of its paragraph', () {
      final host = _p(_sentence);
      final frame = _box('Box', x: 80, width: 60, height: 24);
      final laid = _layout(
        _document([
          WmlTable(
            grid: [220, 220],
            rows: [
              WmlTableRow(
                cells: [
                  WmlTableCell(blocks: [host, frame]),
                  WmlTableCell(blocks: [_p('Other')]),
                ],
              ),
            ],
          ),
          _p('End'),
        ]),
      );
      final box = _boxOf(laid, frame);
      final first = _linesOf(laid, host).first;
      expect(box.y, closeTo(first.y, 1));
      for (final glyph in first.glyphs) {
        if (glyph.glyph.codePoint == 0x20) continue;
        expect(
          glyph.x + glyph.advance <= box.x + 0.5 ||
              glyph.x >= box.x + box.width - 0.5,
          isTrue,
        );
      }
    });

    test('an edit gives the same pages as a new layout', () {
      final hosts = [for (var i = 0; i < 40; i++) _p('$i. $_sentence')];
      final document = _document([
        for (final (index, host) in hosts.indexed) ...[
          host,
          if (index % 5 == 2)
            _box('Box $index', x: 90, y: 6, height: 30.0 + index),
        ],
      ]);
      final engine = WordLayoutEngine(font: null);
      var laid = engine.layout(document, updateFields: false);
      for (final index in [2, 3, 20, 12, 39, 0]) {
        hosts[index].inlines.add(WmlRun(text: 'More text for $index. ' * 6));
        laid = engine.layout(
          document,
          updateFields: false,
          dirtyParagraphs: {hosts[index]},
          reuse: laid,
        );
        expect(
          wordLayoutFingerprint(laid),
          wordLayoutFingerprint(_layout(document)),
          reason: 'after paragraph $index',
        );
      }
    });

    test('text behind a filled box is not painted', () {
      final host = _p(_sentence * 3);
      final front = _box('Front', wrap: WmlFrameWrap.none, y: 5);
      final behind = _box(
        'Behind',
        x: 200,
        y: 5,
        wrap: WmlFrameWrap.none,
        behind: PictureWrap.behind,
      );
      final laid = _layout(_document([host, front, behind]));
      final covered = WordCoveredText(laid.pages.first);
      final line = _linesOf(laid, host).first;
      expect(covered.of(line).map((box) => box.frame), [front]);
      final own = _linesOf(laid, front.blocks.single as WmlParagraph).first;
      expect(covered.of(own), isEmpty);
    });
  });

  group('files', () {
    WmlDocument sample() => _document([
      _p('First'),
      _p('Host one'),
      _box('Square', x: 40, y: 12, side: PictureWrapSide.right),
      _box('Second box', x: 300, y: -4, wrap: WmlFrameWrap.topBottom),
      _p(''),
      _box(
        'Aligned',
        horizontal: PictureHorizontalReference.margin,
        vertical: PictureVerticalReference.margin,
        align: PictureHorizontalAlignment.center,
        alignVertical: PictureVerticalAlignment.bottom,
      ),
      _p('Host two'),
      _box(
        'Behind',
        x: 20,
        y: 3,
        wrap: WmlFrameWrap.none,
        behind: PictureWrap.behind,
        distance: 0,
      ),
      _p('Last'),
    ]);

    List<Object?> outline(WmlDocument document) => [
      for (final block in document.sections.single.blocks)
        if (block is WmlParagraph)
          block.text
        else if (block is WmlFrame)
          [
            WordTree.paragraphs(block.blocks).map((p) => p.text).join('|'),
            block.x.round(),
            block.y.round(),
            block.width.round(),
            block.height.round(),
            block.wrap,
            block.fillColor?.toUpperCase(),
            block.strokeColor?.toUpperCase(),
            block.place?.wrap,
            block.place?.wrapSide,
            block.place?.horizontalReference,
            block.place?.horizontalAlignment,
            block.place?.verticalReference,
            block.place?.verticalAlignment,
            block.place?.wrapDistL.round(),
          ],
    ];

    test('DOCX keeps the place and adds no paragraph', () {
      final before = sample();
      final bytes = WordSerializer().writeBytes(before);
      final after = WordDeserializer().readBytes(bytes);
      expect(outline(after), outline(before));
      // A second time gives the same.
      expect(
        outline(
          WordDeserializer().readBytes(WordSerializer().writeBytes(after)),
        ),
        outline(before),
      );
      final xml = _xml(bytes);
      expect(xml, contains('relativeFrom="paragraph"'));
      expect(xml, contains('relativeFrom="column"'));
      expect(xml, contains('wrapText="right"'));
      expect(xml, contains('behindDoc="1"'));
      // Every box is in the paragraph that it belongs to.
      expect(
        '<w:p>'.allMatches(xml).length + '<w:p '.allMatches(xml).length,
        // Five paragraphs, and those of four boxes, which stand twice.
        5 + 4 * 2,
      );
    });

    test('ODT keeps the place and adds no paragraph', () async {
      final before = sample();
      final bytes = OdtDocumentWriter.writeBytes(before);
      final after = await OdtDocumentReader.readBytes(bytes);
      expect(outline(after), outline(before));
      final content = utf8.decode(
        ZipReader.fromBytes(bytes).read('content.xml'),
      );
      expect(content, contains('style:vertical-rel="paragraph"'));
      expect(content, contains('fo:border="0.75pt solid #000000"'));
      expect(content, contains('draw:fill-color="#ffff99"'));
    });

    test('a box between list items leaves one list in ODT', () {
      WmlParagraph item(String text) => _p(text)
        ..properties.numId = 1
        ..properties.listLabel = '•';
      final bytes = OdtDocumentWriter.writeBytes(
        _document([item('One'), _box('Box', x: 200), item('Two')]),
      );
      final content = utf8.decode(
        ZipReader.fromBytes(bytes).read('content.xml'),
      );
      expect('<text:list '.allMatches(content), hasLength(1));
    });

    test('a box of a cell stays in its paragraph', () {
      final frame = _box('Box', x: 30, y: 4);
      final document = _document([
        WmlTable(
          grid: [220],
          rows: [
            WmlTableRow(
              cells: [
                WmlTableCell(blocks: [_p('Cell'), frame]),
              ],
            ),
          ],
        ),
        _p('End'),
      ]);
      final after = WordDeserializer().readBytes(
        WordSerializer().writeBytes(document),
      );
      final cell = after.sections.single.blocks
          .whereType<WmlTable>()
          .single
          .rows
          .single
          .cells
          .single;
      expect(cell.blocks, hasLength(2));
      expect((cell.blocks.first as WmlParagraph).text, 'Cell');
      final kept = cell.blocks.last as WmlFrame;
      expect((kept.x, kept.y), (30, 4));
      expect(kept.place?.verticalReference, PictureVerticalReference.paragraph);
    });
  });

  test('blocks go behind the boxes of a paragraph', () {
    final page = WmlFrame(blocks: [_p('Page')]);
    final blocks = [_p('A'), _box('1'), _box('2'), page, _p('B')];
    expect(WordTree.indexAfter(blocks, 0), 3);
    expect(WordTree.indexAfter(blocks, 1), 3);
    expect(WordTree.indexAfter(blocks, 4), 5);
    expect(WordTree.indexAfter([_p('A'), page], 0), 1);
  });
}
