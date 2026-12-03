import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('workbook PDF fonts include the substitutes for pasted names', () async {
    await OfficeHostFonts.ensureRegistered();
    const pasted = '"Helvetica Neue"';
    final workbook = SmlWorkbook(
      styles: SmlStyleSheet.parse(
        '<styleSheet xmlns="${OfficeNamespaces.x}">'
        '<fonts count="1"><font><sz val="10"/>'
        '<name val="&quot;Helvetica Neue&quot;"/>'
        '</font></fonts></styleSheet>',
      ),
    );
    final fonts = StudioFiles.exportFontSetForWorkbook(
      workbook,
    ).forWorksheetPrint();
    final regular = fonts.resolve(0x57, family: pasted);
    final bold = fonts.resolve(0x57, family: pasted, weight: 700);
    expect(regular?.matches('Times New Roman'), isTrue);
    expect(bold?.matches('Helvetica'), isTrue);
    expect(bold?.weight, 700);
  });

  test(
    'workbook PDF fonts include names used only in worksheet drawings',
    () async {
      const family = 'Worksheet Drawing Font';
      final face = await rootBundle.load(
        'packages/quds_office_editor/fonts/LiberationMono-Regular.ttf',
      );
      await OfficeHostFonts.registerFamily(family: family, faces: [face]);
      final workbook = SmlWorkbook();
      final package = SheetSerializer().write(workbook);
      const sheetPath = '/xl/worksheets/sheet1.xml';
      final drawing = package.createPart(
        '/xl/drawings/drawing1.xml',
        OfficeContentTypes.spreadsheetDrawing,
      );
      drawing.writeText('''
      <xdr:wsDr xmlns:xdr="${OfficeNamespaces.xdr}" xmlns:a="${OfficeNamespaces.a}">
        <xdr:twoCellAnchor>
          <xdr:from><xdr:col>0</xdr:col><xdr:colOff>0</xdr:colOff>
            <xdr:row>0</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from>
          <xdr:to><xdr:col>2</xdr:col><xdr:colOff>0</xdr:colOff>
            <xdr:row>2</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to>
          <xdr:sp>
            <xdr:spPr><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr>
            <xdr:txBody>
              <a:bodyPr/><a:lstStyle/>
              <a:p><a:r><a:rPr><a:latin typeface="$family"/></a:rPr>
                <a:t>Drawing text</a:t>
              </a:r></a:p>
            </xdr:txBody>
          </xdr:sp>
          <xdr:clientData/>
        </xdr:twoCellAnchor>
      </xdr:wsDr>
    ''');
      final relationship = package
          .relationshipsFor(sheetPath)
          .add(
            type: RelationshipTypes.drawing,
            target: '../drawings/drawing1.xml',
          );
      workbook.firstSheet.sourceDrawingAttachment = (
        relationship: relationship,
        part: drawing,
        editable: false,
        pictureSource: null,
      );
      final fonts = StudioFiles.exportFontSetForWorkbook(workbook);
      expect(fonts.resolve(0x41, family: family)?.matches(family), isTrue);
    },
  );
}
