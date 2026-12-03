import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/src/editor_pdf/pdf_raster.dart';
import 'package:quds_office_engine/pdf_file.dart';

void main() {
  for (final (label, width, height) in [('small', 4, 1), ('large', 800, 700)]) {
    testWidgets('$label raw PDF images retain RGB and premultiplied RGBA', (
      tester,
    ) async {
      await tester.runAsync(() async {
        for (final alpha in [false, true]) {
          final channels = alpha ? 4 : 3;
          final bytes = Uint8List(width * height * channels + 4);
          final rgb = alpha
              ? [160, 96, 32, 255, 160, 96, 32, 128, 160, 96, 32, 0]
              : [160, 96, 32, 80, 48, 16, 0, 0, 0];
          bytes.setRange(0, rgb.length, rgb);

          final image = await PdfRaster.decodeAsync(
            PdfDrawImage(
              x: 0,
              y: 0,
              width: 40,
              height: 40,
              bytes: bytes,
              pixelWidth: width,
              pixelHeight: height,
              hasAlpha: alpha,
            ),
          );
          try {
            final rgba = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            expect(image.width, width);
            expect(image.height, height);
            expect(Uint8List.sublistView(rgba, 0, 12), [
              160,
              96,
              32,
              255,
              80,
              48,
              16,
              alpha ? 128 : 255,
              0,
              0,
              0,
              alpha ? 0 : 255,
            ]);
            expect(bytes.sublist(0, rgb.length), rgb);
          } finally {
            image.dispose();
          }
        }
      });
    });
  }
}
