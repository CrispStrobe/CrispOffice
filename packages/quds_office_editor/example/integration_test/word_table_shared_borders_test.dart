import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('native word canvas paints both partial strokes and the gap', (
    tester,
  ) async {
    WmlTableCell cell(String text, WmlCellEdge edge, WmlCellBorder border) {
      final visible = border.style != 'nil' && border.style != 'none';
      return WmlTableCell(
        blocks: [
          WmlParagraph(inlines: [WmlRun(text: text)]),
        ],
        fillColor: 'EEEEEE',
        borderTop: edge == WmlCellEdge.top ? visible : null,
        borderBottom: edge == WmlCellEdge.bottom ? visible : null,
        borders: {edge: border},
      );
    }

    final document = WmlDocument(
      sections: [
        WmlSection(
          blocks: [
            WmlTable(
              grid: [80, 80, 80],
              properties: WmlTableProps(borders: false),
              rows: [
                WmlTableRow(
                  cells: [
                    cell(
                      'Strong',
                      WmlCellEdge.bottom,
                      const WmlCellBorder(
                        style: 'single',
                        color: 'FF0000',
                        width: 2,
                      ),
                    ),
                    cell(
                      'Gap',
                      WmlCellEdge.bottom,
                      const WmlCellBorder(style: 'nil'),
                    ),
                    cell(
                      'Neutral',
                      WmlCellEdge.bottom,
                      const WmlCellBorder(style: 'none'),
                    ),
                  ],
                ),
                WmlTableRow(
                  cells: [
                    cell(
                      'Merged across the row',
                      WmlCellEdge.top,
                      const WmlCellBorder(
                        style: 'single',
                        color: '0000FF',
                        width: 2,
                      ),
                    )..gridSpan = 3,
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    );
    final controller = WordEditorController(
      document: WordDeserializer().readBytes(
        WordSerializer().writeBytes(document),
      ),
      config: const OfficeSurfaceConfig(showRulers: false),
    );
    addTearDown(controller.dispose);
    const surface = ValueKey('border-paint-test');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: surface,
            child: QudsWordEditor(
              controller: controller,
              enableLiveProofing: false,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(surface),
    );
    final paintedGap = await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final rgba = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        for (var y = 0; y < image.height; y++) {
          var redCount = 0;
          var blueCount = 0;
          var lastRed = -1;
          var firstBlue = image.width;
          for (var x = 0; x < image.width; x++) {
            final offset = (y * image.width + x) * 4;
            final red = rgba.getUint8(offset);
            final green = rgba.getUint8(offset + 1);
            final blue = rgba.getUint8(offset + 2);
            if (red > 180 && green < 80 && blue < 80) {
              redCount++;
              lastRed = x;
            } else if (blue > 180 && red < 80 && green < 80) {
              blueCount++;
              if (firstBlue == image.width) firstBlue = x;
            }
          }
          if (redCount > 20 && blueCount > 20 && firstBlue - lastRed > 30) {
            return true;
          }
        }
        return false;
      } finally {
        image.dispose();
      }
    });
    expect(paintedGap, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
