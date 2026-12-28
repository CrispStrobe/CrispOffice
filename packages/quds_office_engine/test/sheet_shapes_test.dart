import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

const _xdr =
    'http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing';
const _a = 'http://schemas.openxmlformats.org/drawingml/2006/main';

String _anchor(
  (int, int) from,
  (int, int) to,
  String body, {
  String editAs = '',
}) =>
    '<xdr:twoCellAnchor$editAs xmlns:xdr="$_xdr" xmlns:a="$_a">'
    '<xdr:from><xdr:col>${from.$1}</xdr:col><xdr:colOff>9525</xdr:colOff>'
    '<xdr:row>${from.$2}</xdr:row><xdr:rowOff>9525</xdr:rowOff></xdr:from>'
    '<xdr:to><xdr:col>${to.$1}</xdr:col><xdr:colOff>0</xdr:colOff>'
    '<xdr:row>${to.$2}</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to>'
    '$body<xdr:clientData/></xdr:twoCellAnchor>';

String _shape(int id, String name, String preset, {String text = ''}) =>
    '<xdr:sp macro="" textlink=""><xdr:nvSpPr><xdr:cNvPr id="$id" '
    'name="$name"/><xdr:cNvSpPr/></xdr:nvSpPr><xdr:spPr><a:xfrm>'
    '<a:off x="0" y="0"/><a:ext cx="100" cy="100"/></a:xfrm>'
    '<a:prstGeom prst="$preset"><a:avLst/></a:prstGeom><a:solidFill>'
    '<a:srgbClr val="FFF2CC"/></a:solidFill></xdr:spPr><xdr:txBody>'
    '<a:bodyPr/><a:p><a:r><a:rPr lang="en-US"/><a:t>$text</a:t></a:r></a:p>'
    '</xdr:txBody></xdr:sp>';

/// A sheet with a chart, or without one, and with [anchors] on it.
Uint8List _file(List<String> anchors, {bool chart = true}) {
  final book = SmlWorkbook();
  final sheet = book.firstSheet;
  for (var row = 0; row < 3; row++) {
    sheet.cell(SmlCellRef(0, row)).value = 'k$row';
    sheet.cell(SmlCellRef(1, row)).value = row + 1.0;
  }
  sheet.drawings.add(
    SmlDrawing(
      visual: OfficeVisual(
        kind: OfficeVisualKind.chartColumn,
        points: OfficeVisual.sampleSteps(),
      ),
      sourceFromA1: 'B1',
      sourceToA1: 'B3',
    ),
  );
  final package = OpcPackage.openBytes(SheetSerializer().writeBytes(book));
  final part = _part(package);
  final text = part.readText();
  final end = text.lastIndexOf('</');
  final start = chart ? end : text.indexOf('>', text.indexOf('wsDr')) + 1;
  part.writeText(
    text.substring(0, start) + anchors.join() + text.substring(end),
  );
  return package.save();
}

SmlWorkbook _open(Uint8List bytes) => SheetDeserializer().readBytes(bytes);

PackagePart _part(OpcPackage package) => package.getPart(
  package.parts
      .singleWhere(
        (part) => part.contentType == OfficeContentTypes.spreadsheetDrawing,
      )
      .uri,
)!;

XmlElement _drawing(Uint8List bytes) =>
    XmlDocument.parse(_part(OpcPackage.openBytes(bytes)).readText()).root!;

List<String> _names(Uint8List bytes) => [
  for (final anchor in _drawing(bytes).childElements)
    anchor.childElements
            .map((child) => child.childElements.firstOrNull)
            .nonNulls
            .map((child) => child.firstChild('cNvPr')?.getAttribute('name'))
            .nonNulls
            .firstOrNull ??
        '',
];

String _place(Uint8List bytes, String name) {
  final anchor = _drawing(
    bytes,
  ).childElements.elementAt(_names(bytes).indexOf(name));
  String marker(String side) {
    final marker = anchor.firstChild(side)!;
    return [
      for (final part in ['col', 'row']) marker.firstChild(part)!.text,
    ].join(',');
  }

  return '${marker('from')} ${marker('to')}';
}

void main() {
  final shapes = [
    _anchor((0, 14), (2, 18), _shape(20, 'Note', 'rect', text: 'Look here')),
    _anchor(
      (3, 14),
      (5, 18),
      _shape(21, 'Star', 'star5'),
      editAs: ' editAs="oneCell"',
    ),
    _anchor(
      (6, 14),
      (8, 18),
      _shape(22, 'Fixed', 'ellipse'),
      editAs: ' editAs="absolute"',
    ),
  ];

  test('shapes stay beside a chart that is saved again', () {
    final book = _open(_file(shapes));
    expect(book.firstSheet.drawings, hasLength(1));
    final chart = book.firstSheet.drawings.single.visual.title;
    final saved = SheetSerializer().writeBytes(book);
    expect(_names(saved), hasLength(4));
    expect(_names(saved).skip(1), ['Note', 'Star', 'Fixed']);
    expect(_drawing(saved).text, contains('Look here'));

    book.firstSheet.drawings.single.offsetX += 5;
    final moved = SheetSerializer().writeBytes(book);
    expect(_names(moved).skip(1), ['Note', 'Star', 'Fixed']);

    // Every object has a number of its own.
    final ids = RegExp(r'cNvPr id="(\d+)"')
        .allMatches(_part(OpcPackage.openBytes(moved)).readText())
        .map((match) => match[1])
        .toList();
    expect(ids.toSet(), hasLength(ids.length));

    final again = _open(moved);
    expect(again.firstSheet.drawings.single.visual.title, chart);
    again.firstSheet.drawings.clear();
    expect(_names(SheetSerializer().writeBytes(again)), [
      'Note',
      'Star',
      'Fixed',
    ]);
  });

  for (final chart in [true, false]) {
    test('shapes move with their cells, ${chart ? 'with' : 'without'} '
        'a chart', () {
      final book = _open(_file(shapes, chart: chart));
      final sheet = book.firstSheet;
      Uint8List saved() => SheetSerializer().writeBytes(book);
      SmlStructureEdit insert(int at, int count, {bool rows = true}) =>
          SmlStructureEdit(book, sheet, rows: rows, at: at, count: count)
            ..apply();
      insert(2, 3);
      expect(_place(saved(), 'Note'), '0,17 2,21');
      expect(_place(saved(), 'Star'), '3,17 5,21');
      expect(_place(saved(), 'Fixed'), '6,14 8,18');
      // Within the shapes, only those that keep their size do so.
      final within = insert(19, 2);
      expect(_place(saved(), 'Note'), '0,17 2,23');
      expect(_place(saved(), 'Star'), '3,17 5,21');
      within.undo();
      expect(_place(saved(), 'Note'), '0,17 2,21');
      within.apply();
      insert(1, 1, rows: false);
      expect(_place(saved(), 'Note'), '0,17 3,23');
      expect(_place(saved(), 'Star'), '4,17 6,21');
      SmlStructureEdit(
        book,
        sheet,
        rows: true,
        at: 10,
        count: 10,
        delete: true,
      ).apply();
      expect(_place(saved(), 'Note'), '0,10 3,13');
    });
  }
}
