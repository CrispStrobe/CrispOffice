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

  test('authored column breaks and multi-page sections keep their order', () {
    final manual = _p('Manual')..properties.columnBreakBefore = true;
    final doc = WmlDocument(
      sections: [
        _section([_p('First'), manual], continuous: false, balance: true),
      ],
    );
    final lines = WordLayoutEngine(font: null).layout(doc).pages.single.lines;
    expect(lines.map((line) => line.x), [30, 250]);

    final text = List.generate(35, (index) => 'Line$index').join('\n');
    doc.sections.single.blocks
      ..clear()
      ..add(_p(text));
    final actual = wordLayoutFingerprint(
      WordLayoutEngine(font: null).layout(doc),
    );
    doc.sections.single.balanceColumns = false;
    final sequential = wordLayoutFingerprint(
      WordLayoutEngine(font: null).layout(doc),
    );
    expect(actual, sequential);
  });
}
