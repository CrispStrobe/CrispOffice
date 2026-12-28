// A group of shapes in a Word file is seen on the page.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

String _shape(String preset, int x, String color) =>
    '<wps:wsp><wps:cNvSpPr/><wps:spPr><a:xfrm><a:off x="$x" y="0"/>'
    '<a:ext cx="1270000" cy="1270000"/></a:xfrm><a:prstGeom prst="$preset">'
    '<a:avLst/></a:prstGeom><a:solidFill><a:srgbClr val="$color"/>'
    '</a:solidFill></wps:spPr><wps:bodyPr/></wps:wsp>';

final _document =
    '<w:document '
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" '
    'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'xmlns:wpg="http://schemas.microsoft.com/office/word/2010/wordprocessingGroup" '
    'xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape">'
    '<w:body><w:p><w:r><mc:AlternateContent><mc:Choice Requires="wpg">'
    '<w:drawing><wp:anchor distT="0" distB="0" distL="0" distR="0" '
    'simplePos="0" relativeHeight="2" behindDoc="0" locked="0" '
    'layoutInCell="1" allowOverlap="1"><wp:simplePos x="0" y="0"/>'
    '<wp:positionH relativeFrom="page"><wp:posOffset>1270000</wp:posOffset>'
    '</wp:positionH><wp:positionV relativeFrom="page">'
    '<wp:posOffset>1270000</wp:posOffset></wp:positionV>'
    '<wp:extent cx="2540000" cy="1270000"/><wp:wrapNone/>'
    '<wp:docPr id="7" name="Group 7"/><wp:cNvGraphicFramePr/><a:graphic>'
    '<a:graphicData uri="http://schemas.microsoft.com/office/word/2010/wordprocessingGroup">'
    '<wpg:wgp><wpg:cNvGrpSpPr/><wpg:grpSpPr><a:xfrm><a:off x="0" y="0"/>'
    '<a:ext cx="2540000" cy="1270000"/><a:chOff x="0" y="0"/>'
    '<a:chExt cx="2540000" cy="1270000"/></a:xfrm></wpg:grpSpPr>'
    '${_shape('ellipse', 0, '156082')}${_shape('rect', 1270000, 'E97132')}'
    '</wpg:wgp></a:graphicData></a:graphic></wp:anchor></w:drawing>'
    '</mc:Choice></mc:AlternateContent></w:r><w:r><w:t>Host</w:t></w:r></w:p>'
    '<w:sectPr><w:pgSz w:w="7200" w:h="7200"/><w:pgMar w:top="720" '
    'w:right="720" w:bottom="720" w:left="720"/></w:sectPr></w:body>'
    '</w:document>';

void main() {
  testWidgets('the shapes of a group are painted', (tester) async {
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 640);
    final package = OpcPackage.create(OpcPackageKind.word);
    package.getPart('/word/document.xml')!.writeText(_document);
    final document = WordDeserializer().read(package);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: const ValueKey('group-page'),
          child: WordCanvas(
            document: document,
            laidOut: WordLayoutEngine(font: null).layout(document),
            caret: CaretEngine(),
            config: OfficeSurfaceConfig(
              mode: OfficeInteractionMode.viewing,
              theme: OfficeTheme.light.copyWith(fontFamily: 'Arial'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('group-page')),
    );
    final canvas = tester.renderObject<RenderWordCanvas>(
      find.byType(WordCanvas),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      String at(double x, double y) {
        final point = canvas.windowForPagePoint(0, Offset(x, y));
        final start = (point.dy.floor() * image.width + point.dx.floor()) * 4;
        return [
          for (var i = 0; i < 3; i++)
            data.getUint8(start + i).toRadixString(16).padLeft(2, '0'),
        ].join().toUpperCase();
      }

      expect(at(150, 150), '156082');
      expect(at(250, 150), 'E97132');
      expect(at(203, 103), 'E97132');
      // Beside the ellipse is the page.
      expect(at(103, 103), 'FFFFFF');
      image.dispose();
    });
  });
}
