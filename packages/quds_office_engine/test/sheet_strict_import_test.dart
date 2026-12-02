import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

const _strictX = '${OfficeNamespaces.strictBase}/spreadsheetml/main';
const _strictR = '${OfficeNamespaces.strictBase}/officeDocument/relationships';
const _workbookUri = '/xl/workbook.xml';
const _worksheetUri = '/xl/worksheets/sheet1.xml';

OpcPackage _strictWorkbook({required bool uses1904Dates}) {
  final package = SheetSerializer().write(
    SmlWorkbook(sheets: [SmlWorksheet(name: 'Dates', sheetId: 1)]),
  );
  for (final relationships in [
    package.packageRelationships,
    package.relationshipsFor(_workbookUri),
  ]) {
    for (final link in relationships.items) {
      if (!link.type.startsWith('${OfficeNamespaces.r}/')) continue;
      relationships.removeById(link.id);
      relationships.add(
        id: link.id,
        type: link.type.replaceFirst(OfficeNamespaces.r, _strictR),
        target: link.target,
      );
    }
  }
  final workbookPart = package.getPart(_workbookUri)!;
  workbookPart.writeText(
    workbookPart
        .readText()
        .replaceAll(OfficeNamespaces.x, _strictX)
        .replaceAll(OfficeNamespaces.r, _strictR)
        .replaceFirst(
          '<sheets>',
          '<workbookPr dateCompatibility="0" '
              'date1904="${uses1904Dates ? 1 : 0}"/><sheets>',
        ),
  );
  package.getPart(_worksheetUri)!.writeText('''
<worksheet xmlns="$_strictX" xmlns:r="$_strictR">
  <sheetData>
    <row r="1">
      <c r="A1" t="d"><v>2025-07-15T06:49:00.00000015366822150</v></c>
      <c r="B1" t="d"><v>2025-07-15</v></c>
      <c r="C1" t="d"><v>1900-02-28</v></c>
      <c r="D1" t="d"><v>1900-03-01</v></c>
      <c r="E1" t="inlineStr"><is><t>xmlns="$_strictX"</t></is></c>
      <c r="F1"><f>A1-B1</f><v>0</v></c>
    </row>
  </sheetData>
  <hyperlinks><hyperlink ref="E1" r:id="rId1"/></hyperlinks>
</worksheet>
''');
  package
      .relationshipsFor(_worksheetUri)
      .add(
        id: 'rId1',
        type: '$_strictR/hyperlink',
        target: 'https://example.test/strict',
        targetMode: RelationshipTargetMode.external,
      );
  return OpcPackage.openBytes(package.save());
}

void main() {
  test('reads and saves Strict relationships, text, dates, and formulas', () {
    final source = _strictWorkbook(uses1904Dates: false);
    expect(source.kind, OpcPackageKind.sheet);
    final imported = SheetDeserializer().read(source);
    final saved = SheetSerializer().write(imported);
    final workbook = XmlDocument.parse(
      saved.getPart(_workbookUri)!.readText(),
    ).root!;
    expect(workbook.namespaceUri, OfficeNamespaces.x);
    expect(workbook.childrenNamed('sheets'), hasLength(1));
    expect(
      workbook.firstChild('workbookPr')!.getAttribute('dateCompatibility'),
      isNull,
    );
    expect(
      saved.relationshipsFor(_workbookUri).byType(RelationshipTypes.worksheet),
      hasLength(1),
    );
    final sheet = SheetDeserializer().readBytes(saved.save()).firstSheet;
    expect(sheet.cellA1('A1').value, closeTo(45853 + 409 / 1440, 1e-10));
    expect(sheet.cellA1('B1').value, 45853);
    expect(sheet.cellA1('C1').value, 59);
    expect(sheet.cellA1('D1').value, 61);
    expect(sheet.cellA1('E1').value, 'xmlns="$_strictX"');
    expect(sheet.cellA1('F1').value, closeTo(409 / 1440, 1e-10));
    expect(
      saved.relationshipsFor(_worksheetUri).byId('rId1')?.type,
      RelationshipTypes.hyperlink,
    );
  });

  test('imports date cells using the workbook 1904 epoch', () {
    final source = _strictWorkbook(uses1904Dates: true);
    final book = SheetDeserializer().read(source);
    expect(book.uses1904Dates, isTrue);
    expect(book.firstSheet.cellA1('B1').value, 45853 - 1462);
  });
}
