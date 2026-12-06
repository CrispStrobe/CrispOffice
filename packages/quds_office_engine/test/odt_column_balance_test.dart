import 'dart:io';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

WmlParagraph _p(String text) => WmlParagraph(
  properties: WmlParagraphProps(
    lineSpacingRule: WmlLineSpacingRule.exact,
    lineSpacing: 18,
    spacingBefore: 0,
    spacingAfter: 0,
  ),
  inlines: [WmlRun(text: text)],
);

WmlSection _section(
  List<WmlBlock> blocks, {
  bool continuous = true,
  bool? balance,
  List<WmlTextColumn> widths = const [],
}) => WmlSection(
  pageSize: const WmlPageSize(width: 480, height: 228),
  margins: const WmlPageMargins(left: 30, right: 30, top: 24, bottom: 24),
  breakKind: continuous
      ? WmlSectionBreakKind.continuous
      : WmlSectionBreakKind.nextPage,
  columnCount: balance == null ? 1 : 2,
  columnSpace: 20,
  balanceColumns: balance,
  textColumns: widths,
  blocks: blocks,
);

void _writeFixture(String name, WmlDocument document) {
  final prefix = Platform.environment['CRISP_WRITER_COLUMN_BALANCE_FIXTURE'];
  if (prefix == null) return;
  final font = SfntFont.parse(
    File(
      '../quds_office_editor/fonts/LiberationSans-Regular.ttf',
    ).readAsBytesSync(),
  );
  final stem = '$prefix-$name';
  File('$stem.odt').writeAsBytesSync(OdtDocumentWriter.writeBytes(document));
  File(
    '$stem-crisp.pdf',
  ).writeAsBytesSync(OfficePdfExport.word(document, font: font));
}

List<({String text, double x, double y})> _linePositions(LaidOutPage page) => [
  for (final line in page.lines) (text: line.text, x: line.x, y: line.y),
];

void main() {
  test(
    'balances continuous text and keeps surrounding blocks in place',
    () async {
      for (final balance in [true, false]) {
        final doc = WmlDocument(
          sections: [
            _section([_p('Before')], continuous: false),
            _section([
              _p('One\nTwo\nThree\nFour\nFive\nSix'),
            ], balance: balance),
            _section([_p('After')]),
          ],
        );
        final bytes = OdtDocumentWriter.writeBytes(doc);
        final opened = await OdtDocumentReader.readBytes(bytes);
        expect(opened.sections[1].balanceColumns, balance);
        expect(WmlClone.section(opened.sections[1]).balanceColumns, balance);
        final layout = WordLayoutEngine(font: null).layout(opened);
        final lines = layout.pages.single.lines;
        expect(lines.map((line) => line.text), [
          'Before',
          'One',
          'Two',
          'Three',
          'Four',
          'Five',
          'Six',
          'After',
        ]);
        expect(lines[1].x, 30);
        expect(lines[4].x, balance ? 250 : 30);
        expect(lines.last.x, 30);
        expect(lines.last.y, balance ? 96 : 150);

        _writeFixture(balance ? 'on' : 'off', opened);
      }
    },
  );

  test('unequal widths rewrap the balanced text and keep every word', () {
    final words = [for (var index = 0; index < 19; index++) 'Word00$index'];
    final doc = WmlDocument(
      sections: [
        _section(
          [_p(words.join(' '))],
          continuous: false,
          balance: true,
          widths: const [
            (relativeWidth: 280, startIndent: 0, endIndent: 20),
            (relativeWidth: 140, startIndent: 0, endIndent: 0),
          ],
        ),
      ],
    );
    final page = WordLayoutEngine(font: null).layout(doc).pages.single;
    final left = page.lines.where((line) => line.x == 30);
    final right = page.lines.where((line) => line.x == 310);
    expect(left.length, greaterThan(1));
    expect(right.length, greaterThan(1));
    expect((left.last.y - right.last.y).abs(), lessThanOrEqualTo(18));
    expect(
      left.first.text.split(' ').length,
      greaterThan(right.first.text.split(' ').length),
    );
    expect(
      page.lines.expand((line) => line.text.trim().split(RegExp(r'\s+'))),
      words,
    );
    _writeFixture('unequal', doc);
  });

  test('balancing respects Keep lines together and widow control', () {
    for (final text in ['One\nTwo\nThree', 'One\nTwo\nThree\nFour']) {
      final paragraph = _p(text)
        ..properties.keepTogether = text.endsWith('Four');
      final doc = WmlDocument(
        sections: [
          _section([paragraph], continuous: false, balance: true),
        ],
      );
      final lines = WordLayoutEngine(font: null).layout(doc).pages.single.lines;
      expect(lines.map((line) => line.x), everyElement(30));
      expect(lines.map((line) => line.text), text.split('\n'));
    }
  });

  test('an edit before a balanced section invalidates its old positions', () {
    final before = _p('Before');
    final after = _p('After');
    final doc = WmlDocument(
      sections: [
        _section([before], continuous: false),
        _section([_p('One\nTwo\nThree\nFour\nFive\nSix')], balance: true),
        _section([after]),
      ],
    );
    final engine = WordLayoutEngine(font: null);
    final original = engine.layout(doc, updateFields: false);
    (before.inlines.single as WmlRun).text = 'Before\nExtra';
    final edited = engine.layout(
      doc,
      updateFields: false,
      reuse: original,
      dirtyParagraphs: {before},
    );
    final full = WordLayoutEngine(font: null).layout(doc, updateFields: false);
    expect(wordLayoutFingerprint(edited), wordLayoutFingerprint(full));
    expect(edited.pages.single.lines.last.y, 114);
  });

  test('edits after a balanced section can still reuse page checkpoints', () {
    final after = _p('After');
    final doc = WmlDocument(
      sections: [
        _section(
          [_p('One\nTwo\nThree\nFour')],
          continuous: false,
          balance: true,
        ),
        _section([after, _p('End')]),
      ],
    );
    final engine = WordLayoutEngine(font: null);
    final original = engine.layout(doc, updateFields: false);
    final count = WordIncrementalLayoutStats.incremental;
    (after.inlines.single as WmlRun).text = 'Changed';
    final edited = engine.layout(
      doc,
      updateFields: false,
      reuse: original,
      dirtyParagraphs: {after},
    );
    expect(WordIncrementalLayoutStats.incremental, count + 1);
    expect(
      wordLayoutFingerprint(edited),
      wordLayoutFingerprint(
        WordLayoutEngine(font: null).layout(doc, updateFields: false),
      ),
    );
  });

  test('balances only the final page when it starts a paragraph', () {
    final paragraphs = [
      for (var index = 0; index < 25; index++) _p('Line$index'),
    ];
    final doc = WmlDocument(
      sections: [_section(paragraphs, continuous: false, balance: true)],
    );
    final balanced = WordLayoutEngine(font: null).layout(doc).pages;
    expect(balanced, hasLength(2));
    expect(balanced.first.lines, hasLength(20));
    expect(balanced.last.lines.map((line) => line.x), [30, 30, 30, 250, 250]);
    expect(
      balanced.expand((page) => page.lines).map((line) => line.text),
      paragraphs.map((paragraph) => paragraph.text),
    );
    _writeFixture('multipage', doc);
  });

  test('balances a continued paragraph and leaves its first page intact', () {
    final words = [for (var index = 0; index < 25; index++) 'Line$index'];
    final paragraph = _p(words.join('\n'));
    final doc = WmlDocument(
      sections: [
        _section([paragraph], continuous: false, balance: true),
        _section([_p('After')]),
      ],
    );
    final balanced = WordLayoutEngine(font: null).layout(doc).pages;
    expect(balanced, hasLength(2));
    expect(balanced.first.lines.map((line) => line.text), words.take(20));
    expect(balanced.last.lines.map((line) => line.text), [
      ...words.skip(20),
      'After',
    ]);
    expect(balanced.last.lines.map((line) => line.x), [
      30,
      30,
      30,
      250,
      250,
      30,
    ]);
    expect(balanced.last.lines.last.y, 78);
    expect(balanced.last.lines.first.isParagraphStart, isFalse);
    expect(balanced.last.lines.first.sourceParagraph, same(paragraph));
    _writeFixture('continuation', doc);

    doc.sections.first.balanceColumns = false;
    final sequential = WordLayoutEngine(font: null).layout(doc).pages;
    expect(_linePositions(balanced.first), _linePositions(sequential.first));
    expect(
      sequential.last.lines.take(5).map((line) => line.x),
      everyElement(30),
    );
  });

  test('a continued paragraph does not repeat its indent or spacing', () {
    final words = [for (var index = 0; index < 25; index++) 'Line$index'];
    final paragraph = _p(words.join('\r\n'));
    paragraph.properties
      ..indent = const WmlIndent(firstLine: 12)
      ..spacingBefore = 4
      ..shadingFill = 'F4E4C3';
    final doc = WmlDocument(
      sections: [
        _section([paragraph], continuous: false, balance: true),
      ],
    );
    final pages = WordLayoutEngine(font: null).layout(doc).pages;
    expect(pages, hasLength(2));
    expect(pages.first.lines.first.x, 42);
    expect(pages.first.lines.first.y, 28);
    final finalLines = pages.last.lines;
    expect(finalLines.map((line) => line.text), words.skip(19));
    expect(finalLines.map((line) => line.x), [30, 30, 30, 250, 250, 250]);
    expect(finalLines.first.y, 24);
    expect(finalLines[3].y, 24);
    expect(finalLines.every((line) => !line.isParagraphStart), isTrue);
    final shades = pages.last.frames.where(
      (frame) => frame.kind == LaidOutBoxKind.paragraphShade,
    );
    expect(shades.map((frame) => (frame.x, frame.y, frame.height)), [
      (30.0, 24.0, 54.0),
      (250.0, 24.0, 54.0),
    ]);
  });

  test('unequal continuation preserves source offsets and styled runs', () {
    final words = [
      for (var index = 0; index < 110; index++)
        'Word${index.toString().padLeft(3, '0')}',
    ];
    // Reflow crosses a run boundary on page two. The non-BMP character on
    // page one must still count as two UTF-16 units in the continued offsets.
    words[0] = '😀Word000';
    final prefix = '${words.take(99).join(' ')} ';
    final suffix = words.skip(99).join(' ');
    final paragraph = _p(prefix);
    paragraph.inlines.add(
      WmlRun(
        text: suffix,
        properties: WmlRunProps(color: 'A00000'),
      ),
    );
    final doc = WmlDocument(
      sections: [
        _section(
          [paragraph],
          continuous: false,
          balance: true,
          widths: const [
            (relativeWidth: 280, startIndent: 0, endIndent: 20),
            (relativeWidth: 140, startIndent: 0, endIndent: 0),
          ],
        ),
      ],
    );
    var fullRunMeasurements = 0;
    final pages = WordLayoutEngine(
      font: null,
      measureRun: (text, _, _, _) {
        if (text.length > 500) fullRunMeasurements++;
        return null;
      },
    ).layout(doc).pages;
    expect(
      fullRunMeasurements,
      2,
      reason: 'Shape once per layout and once for the shared trials',
    );
    expect(pages, hasLength(2));
    final last = pages.last.lines;
    expect(last.first.isParagraphStart, isFalse);
    final left = last.where((line) => line.x == 30);
    final right = last.where((line) => line.x == 310);
    expect(left.length, greaterThan(1));
    expect(right.length, greaterThan(1));
    expect((left.last.y - right.last.y).abs(), lessThanOrEqualTo(18));
    expect(
      pages
          .expand((page) => page.lines)
          .expand((line) => line.text.trim().split(RegExp(r'\s+'))),
      words,
    );
    for (final glyph in last.expand((line) => line.glyphs)) {
      final offset = glyph.glyph.logicalIndex;
      final codePoint = paragraph.text.codeUnitAt(offset);
      expect(glyph.glyph.codePoint, codePoint);
      expect(glyph.color == 'A00000', offset >= prefix.length);
    }

    doc.sections.single.balanceColumns = false;
    final sequential = WordLayoutEngine(
      font: null,
      measureRun: (_, _, _, _) => null,
    ).layout(doc).pages;
    expect(_linePositions(pages.first), _linePositions(sequential.first));
    expect(_linePositions(pages.last), isNot(_linePositions(sequential.last)));
  });

  test('authored column breaks remain in place with balancing enabled', () {
    final manual = _p('Manual')..properties.columnBreakBefore = true;
    final doc = WmlDocument(
      sections: [
        _section([_p('First'), manual], continuous: false, balance: true),
      ],
    );
    final lines = WordLayoutEngine(font: null).layout(doc).pages.single.lines;
    expect(lines.map((line) => line.x), [30, 250]);
  });
}
