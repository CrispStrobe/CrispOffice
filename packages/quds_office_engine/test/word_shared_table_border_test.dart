import 'dart:io';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

typedef _Segment = ({
  double x1,
  double y1,
  double x2,
  double y2,
  double weight,
  String color,
});

WmlTableCell _cell(
  String text,
  WmlCellEdge edge,
  String style,
  String color,
  double width,
) {
  final visible = style != 'none' && style != 'nil';
  return WmlTableCell(
    blocks: [
      WmlParagraph(inlines: [WmlRun(text: text)]),
    ],
    fillColor: 'EEEEEE',
    borderLeft: edge == WmlCellEdge.left ? visible : null,
    borderRight: edge == WmlCellEdge.right ? visible : null,
    borderTop: edge == WmlCellEdge.top ? visible : null,
    borderBottom: edge == WmlCellEdge.bottom ? visible : null,
    borders: {edge: WmlCellBorder(style: style, color: color, width: width)},
  );
}

WmlDocument _document(
  WmlTableCell a,
  WmlTableCell b, {
  bool horizontalBoundary = false,
  bool rtl = false,
}) => WmlDocument(
  sections: [
    WmlSection(
      blocks: [
        WmlTable(
          properties: WmlTableProps(borders: false, rightToLeft: rtl),
          grid: horizontalBoundary ? [120] : [120, 120],
          rows: horizontalBoundary
              ? [
                  WmlTableRow(cells: [a]),
                  WmlTableRow(cells: [b]),
                ]
              : [
                  WmlTableRow(cells: [a, b]),
                ],
        ),
      ],
    ),
  ],
);

WmlTable _table(WmlDocument doc) =>
    doc.sections.single.blocks.whereType<WmlTable>().single;

List<_Segment> _segments(WmlDocument doc) => WordLayoutEngine(font: null)
    .layout(doc)
    .pages
    .expand((page) => page.frames)
    .expand((box) => box.tableBorderSegments())
    .toList();

void main() {
  test('stronger shared border paints once above both cell fills', () {
    final a = _cell('Alpha', WmlCellEdge.right, 'single', 'FF0000', 2);
    final b = _cell('Beta', WmlCellEdge.left, 'single', '0000FF', 0.5);
    final doc = _document(a, b);
    final laid = WordLayoutEngine(font: null).layout(doc);
    final boxes = laid.pages.single.frames.where((box) => box.table != null);
    expect(boxes.first.tableBorderSegments(), isEmpty);
    final segment = boxes.last.tableBorderSegments().single;
    expect(segment.color, 'FF0000');
    expect(segment.weight, 2);
    expect(segment.x1, boxes.last.x);
    expect(a.borders[WmlCellEdge.right]?.color, 'FF0000');
    expect(b.borders[WmlCellEdge.left]?.color, '0000FF');

    final docx = WordSerializer().writeBytes(doc);
    expect(
      _segments(WordDeserializer().readBytes(docx)).single.color,
      'FF0000',
    );
    if (Platform.environment['CRISP_WRITER_SHARED_BORDER_DIR']
        case final dir?) {
      File('$dir/shared-border.docx').writeAsBytesSync(docx);
      File(
        '$dir/crisp-shared-border.pdf',
      ).writeAsBytesSync(OfficePdfExport.word(doc, laidOut: laid));
    }
  });

  test('style weight and precedence win on a horizontal shared border', () {
    final doc = _document(
      _cell('Upper', WmlCellEdge.bottom, 'single', '0000FF', 3),
      _cell('Lower', WmlCellEdge.top, 'double', 'FF0000', 1),
      horizontalBoundary: true,
    );
    final segments = _segments(doc);
    expect(segments, hasLength(2));
    expect(segments.map((segment) => segment.color), everyElement('FF0000'));
    expect(segments.map((segment) => segment.x2 - segment.x1), [120, 120]);
  });

  test('identical dashed weights use the darker color in an RTL row', () {
    final doc = _document(
      _cell('Leading', WmlCellEdge.left, 'dashed', 'FFFFFF', 2),
      _cell('Trailing', WmlCellEdge.right, 'dashed', '000000', 0.5),
      rtl: true,
    );
    final segments = _segments(
      WordDeserializer().readBytes(WordSerializer().writeBytes(doc)),
    );
    expect(segments, isNotEmpty);
    expect(segments.map((segment) => segment.color), everyElement('000000'));
    expect(segments.map((segment) => segment.x1).toSet(), hasLength(1));
  });

  for (final neutral in ['none', 'nil']) {
    test('$neutral remains distinct after DOCX save and reopen', () {
      final doc = _document(
        _cell('Alpha', WmlCellEdge.right, 'single', 'FF0000', 2),
        _cell('Beta', WmlCellEdge.left, neutral, '000000', 1),
      );
      final saved = WordDeserializer().readBytes(
        WordSerializer().writeBytes(doc),
      );
      expect(
        _table(saved).rows.single.cells.last.borders[WmlCellEdge.left]?.style,
        neutral,
      );
      expect(
        _segments(saved).map((segment) => segment.color),
        neutral == 'none' ? ['FF0000'] : isEmpty,
      );
    });
  }

  test('positive native spacing keeps the two strokes independent', () {
    final doc = _document(
      _cell('Alpha', WmlCellEdge.right, 'single', 'FF0000', 2),
      _cell('Beta', WmlCellEdge.left, 'single', '0000FF', 0.5),
    );
    final package = OpcPackage.openBytes(WordSerializer().writeBytes(doc));
    final part = package.getPart('/word/document.xml')!;
    final xml = part.readText();
    const spacing = '<w:tblCellSpacing w:w="40" w:type="dxa"/>';
    for (final change in [
      xml.replaceFirst('</w:tblPr>', '$spacing</w:tblPr>'),
      xml.replaceFirst('<w:tr>', '<w:tr><w:trPr>$spacing</w:trPr>'),
      xml.replaceFirst('<w:tr>', '<w:tr><w:tblPrEx>$spacing</w:tblPrEx>'),
    ]) {
      part.writeText(change);
      final imported = WordDeserializer().read(package);
      final original = _table(imported);
      final cloned = WmlClone.table(original);
      final saved = WordDeserializer().readBytes(
        WordSerializer().writeBytes(imported),
      );
      final reopened = _table(saved);
      for (final table in [original, cloned, reopened]) {
        expect(
          [
            table.properties.cellSpacingTwips,
            table.rows.single.cellSpacingTwips,
            table.rows.single.tableSpacingExceptionTwips,
          ].whereType<int>(),
          [40],
        );
      }
      expect(_segments(saved).map((segment) => segment.color), [
        'FF0000',
        '0000FF',
      ]);
    }
  });

  test('direct zero overrides positive row and inherited table spacing', () {
    final doc = _document(
      _cell('Alpha', WmlCellEdge.right, 'single', 'FF0000', 2),
      _cell('Beta', WmlCellEdge.left, 'single', '0000FF', 0.5),
    );
    final table = _table(doc);
    table.properties.cellSpacingTwips = 150;
    table.rows.single
      ..tableSpacingExceptionTwips = 40
      ..cellSpacingTwips = 0;
    final reopened = WordDeserializer().readBytes(
      WordSerializer().writeBytes(doc),
    );
    expect(_segments(reopened).single.color, 'FF0000');
    expect(_table(reopened).rows.single.cellSpacingTwips, 0);
  });

  test(
    'a native parent style supplies spacing without adding a direct override',
    () {
      final doc = _document(
        _cell('Alpha', WmlCellEdge.right, 'single', 'FF0000', 2),
        _cell('Beta', WmlCellEdge.left, 'single', '0000FF', 0.5),
      );
      _table(doc).properties.styleId = 'Child';
      final package = OpcPackage.openBytes(WordSerializer().writeBytes(doc));
      final part =
          package.getPart('/word/styles.xml') ??
          package.createPart('/word/styles.xml', OfficeContentTypes.wordStyles);
      final relationships = package.relationshipsFor('/word/document.xml');
      if (relationships.byType(RelationshipTypes.styles).isEmpty) {
        relationships.add(type: RelationshipTypes.styles, target: 'styles.xml');
      }
      part.writeText(
        '<w:styles xmlns:w="${OfficeNamespaces.w}">'
        '<w:style w:type="table" w:styleId="Parent"><w:tblPr>'
        '<w:tblCellSpacing w:type="dxa" w:w="40"/>'
        '</w:tblPr></w:style><w:style w:type="table" w:styleId="Child">'
        '<w:basedOn w:val="Parent"/></w:style></w:styles>',
      );
      final opened = WordDeserializer().read(package);
      final reopened = WordDeserializer().readBytes(
        WordSerializer().writeBytes(opened),
      );
      expect(_table(reopened).properties.cellSpacingTwips, isNull);
      expect(_table(reopened).properties.styleCellSpacingTwips, 40);
      expect(_segments(reopened).map((segment) => segment.color), [
        'FF0000',
        '0000FF',
      ]);
    },
  );
}
