import 'dart:convert';

import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

const _sheetUri = '/xl/worksheets/sheet1.xml';
const _drawingUri = '/xl/drawings/drawing1.xml';
const _imageUri = '/xl/media/image1.png';

String _anchor(int id) =>
    '''
<xdr:twoCellAnchor editAs="oneCell">
  <xdr:from><xdr:col>1</xdr:col><xdr:colOff>400</xdr:colOff>
    <xdr:row>0</xdr:row><xdr:rowOff>755</xdr:rowOff></xdr:from>
  <xdr:to><xdr:col>4</xdr:col><xdr:colOff>440</xdr:colOff>
    <xdr:row>4</xdr:row><xdr:rowOff>149956</xdr:rowOff></xdr:to>
  <xdr:pic>
    <xdr:nvPicPr>
      <xdr:cNvPr id="$id" name="Picture">
        <a:extLst><a:ext uri="{FF2B5EF4-FFF2-40B4-BE49-F238E27FC236}">
          <a16:creationId xmlns:a16="http://schemas.microsoft.com/office/drawing/2014/main"
            id="{00000000-0008-0000-0000-00000${id}000000}"/>
        </a:ext></a:extLst>
      </xdr:cNvPr>
      <xdr:cNvPicPr><a:picLocks noChangeAspect="1"/></xdr:cNvPicPr>
    </xdr:nvPicPr>
    <xdr:blipFill><a:blip r:embed="rIdImage"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill>
    <xdr:spPr>
      <a:xfrm><a:off x="9772649" y="755"/><a:ext cx="1372041" cy="673076"/></a:xfrm>
      <a:prstGeom prst="rect"><a:avLst/></a:prstGeom>
    </xdr:spPr>
  </xdr:pic>
  <xdr:clientData/>
</xdr:twoCellAnchor>''';

OpcPackage _picturePackage({bool twoPictures = false}) {
  final package = OpcPackage.create(OpcPackageKind.sheet);
  package.getPart(_sheetUri)!.writeText('''
<worksheet xmlns="${OfficeNamespaces.x}" xmlns:r="${OfficeNamespaces.r}">
  <sheetData>
    <row r="1"><c r="A1"><v>5</v></c></row>
  </sheetData>
  <drawing r:id="rIdDrawing"/>
</worksheet>''');
  package
      .relationshipsFor(_sheetUri)
      .add(
        type: RelationshipTypes.drawing,
        target: '../drawings/drawing1.xml',
        id: 'rIdDrawing',
      );
  package.createPart(
    _drawingUri,
    OfficeContentTypes.spreadsheetDrawing,
    utf8.encode('''
<xdr:wsDr xmlns:xdr="${OfficeNamespaces.xdr}" xmlns:a="${OfficeNamespaces.a}"
  xmlns:r="${OfficeNamespaces.r}">
  ${_anchor(3)}
  ${twoPictures ? _anchor(4) : ''}
</xdr:wsDr>'''),
  );
  package
      .relationshipsFor(_drawingUri)
      .add(
        type: RelationshipTypes.image,
        target: '../media/image1.png',
        id: 'rIdImage',
      );
  package.createPart(
    _imageUri,
    'image/png',
    PngBytes.rgb(width: 2, height: 2, plot: (x, y, color) => color[0] = 128),
  );
  return package;
}

SmlWorkbook _saveAndRead(SmlWorkbook book) =>
    SheetDeserializer().readBytes(SheetSerializer().writeBytes(book));

void main() {
  test(
    'cell edits retain imported picture transforms and their shared image',
    () {
      final package = _picturePackage(twoPictures: true);
      final originalMarkup = package.getPart(_drawingUri)!.readBytes();
      final originalImage = package.getPart(_imageUri)!.readBytes();
      final book = SheetDeserializer().readBytes(package.save());
      final drawing = book.firstSheet.drawings.first;
      expect(drawing.twoCellEnd, (col: 4, row: 4, colEmu: 440, rowEmu: 149956));
      expect(drawing.visual.width, isNot(closeTo(1372041 / 12700, .001)));

      book.firstSheet.cell(SmlCellRef.parse('A1')).value = 42;
      final saved = _saveAndRead(book);
      final output = saved.package!;
      expect(saved.firstSheet.drawings, hasLength(2));
      expect(saved.firstSheet.cell(SmlCellRef.parse('A1')).value, 42);
      expect(output.getPart(_drawingUri)!.readBytes(), originalMarkup);
      expect(output.getPart(_imageUri)!.readBytes(), originalImage);
      final relationship = output.relationshipsFor(_drawingUri).items.single;
      expect(relationship.id, 'rIdImage');
      expect(relationship.target, '../media/image1.png');
      expect(
        output.parts.where((part) => part.uri.startsWith('/xl/media/')),
        hasLength(1),
      );
    },
  );

  test(
    'picture edits still serialize instead of retaining the native anchor',
    () {
      final book = SheetDeserializer().read(_picturePackage());
      final picture = book.firstSheet.drawings.single.visual;
      picture.width = 215;
      picture.picture.rotationDeg = 15;

      final saved = _saveAndRead(book);
      final drawing = saved.firstSheet.drawings.single;
      expect(drawing.twoCellEnd, isNull);
      expect(drawing.visual.width, 215);
      expect(drawing.visual.picture.rotationDeg, 15);
    },
  );

  test('an in-place change to the embedded bytes saves the new image', () {
    final book = SheetDeserializer().read(_picturePackage());
    final bytes = book.firstSheet.drawings.single.visual.imageBytes!;
    final replacement = PngBytes.rgb(
      width: 2,
      height: 2,
      plot: (x, y, color) => color[2] = 128,
    );
    expect(replacement, isNot(bytes));
    bytes.setAll(0, replacement);

    final saved = _saveAndRead(book);
    expect(saved.firstSheet.drawings.single.visual.imageBytes, replacement);
  });

  test(
    'reorders, additions and partial removals bypass the native drawing snapshot',
    () {
      final package = _picturePackage(twoPictures: true);
      final originalMarkup = package.getPart(_drawingUri)!.readText();
      final book = SheetDeserializer().read(package);
      final drawings = book.firstSheet.drawings;
      drawings.insert(0, drawings.removeLast());
      expect(
        _saveAndRead(book).package!.getPart(_drawingUri)!.readText(),
        isNot(originalMarkup),
      );

      drawings.add(SmlDrawing(visual: drawings.first.visual.copy()));
      expect(_saveAndRead(book).firstSheet.drawings, hasLength(3));
      final removed = SheetDeserializer().read(
        _picturePackage(twoPictures: true),
      );
      removed.firstSheet.drawings.removeLast();
      expect(_saveAndRead(removed).firstSheet.drawings, hasLength(1));
    },
  );

  test(
    'a mixed picture and chart drawing refreshes the native chart cache',
    () {
      final package = _picturePackage();
      final drawingPart = package.getPart(_drawingUri)!;
      drawingPart.writeText(
        drawingPart.readText().replaceFirst('</xdr:wsDr>', '''
  <xdr:oneCellAnchor xmlns:c="${OfficeNamespaces.c}">
    <xdr:from><xdr:col>5</xdr:col><xdr:colOff>0</xdr:colOff>
      <xdr:row>0</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from>
    <xdr:ext cx="3600000" cy="2160000"/>
    <xdr:graphicFrame><xdr:nvGraphicFramePr>
      <xdr:cNvPr id="5" name="Chart"/><xdr:cNvGraphicFramePr/>
    </xdr:nvGraphicFramePr>
    <xdr:xfrm><a:off x="0" y="0"/><a:ext cx="3600000" cy="2160000"/></xdr:xfrm>
    <a:graphic><a:graphicData uri="${OfficeNamespaces.c}"><c:chart r:id="rIdChart"/>
    </a:graphicData></a:graphic></xdr:graphicFrame>
    <xdr:clientData/>
  </xdr:oneCellAnchor>
</xdr:wsDr>'''),
      );
      package
          .relationshipsFor(_drawingUri)
          .add(
            id: 'rIdChart',
            type: RelationshipTypes.chart,
            target: '../charts/chart1.xml',
          );
      package.createPart(
        '/xl/charts/chart1.xml',
        OfficeContentTypes.drawingChart,
        utf8.encode(
          '''
<c:chartSpace xmlns:c="${OfficeNamespaces.c}"><c:chart><c:plotArea>
<c:barChart><c:barDir val="col"/><c:ser><c:idx val="0"/><c:order val="0"/>
<c:val><c:numRef><c:f>Sheet1!\$A\$1:\$A\$1</c:f>
  <c:numCache><c:ptCount val="1"/><c:pt idx="0"><c:v>5</c:v></c:pt></c:numCache>
</c:numRef></c:val></c:ser></c:barChart></c:plotArea></c:chart></c:chartSpace>''',
        ),
      );

      final book = SheetDeserializer().read(package);
      expect(book.firstSheet.drawings.map((item) => item.visual.isChart), [
        false,
        true,
      ]);
      book.firstSheet.cell(SmlCellRef.parse('A1')).value = 42;
      final saved = _saveAndRead(book);
      final nativeChart = saved.package!
          .getPart('/xl/charts/chart1.xml')!
          .readText();
      expect(nativeChart, contains('<c:v>42'));
    },
  );
}
