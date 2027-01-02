import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
);

void main() {
  testWidgets('text goes on after a picture in its line', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 300);
    addTearDown(tester.view.reset);
    WmlParagraph paragraph() => WmlParagraph(
      inlines: [
        WmlRun(text: 'Words '),
        WmlRun(
          text: '\uFFFC',
          inlineVisual: WmlVisual(
            visual: OfficeVisual(
              kind: OfficeVisualKind.picture,
              // Not decoded in this test, so nothing may be painted here.
              imageBytes: _png,
              width: 90,
              height: 20,
            ),
          ),
        ),
        WmlRun(text: ' tail'),
      ],
    );
    final document = WmlDocument(
      sections: [
        WmlSection(header: [paragraph()], blocks: [paragraph()]),
      ],
    );
    final laid = WordLayoutEngine(font: null).layout(document);
    final page = laid.pages.single;
    const key = ValueKey('page');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: WordCanvas(
            document: document,
            laidOut: laid,
            caret: CaretEngine(),
            config: const OfficeSurfaceConfig(
              mode: OfficeInteractionMode.viewing,
              theme: OfficeTheme.light,
            ),
          ),
        ),
      ),
    );
    final canvas = tester.renderObject<RenderWordCanvas>(
      find.byType(WordCanvas),
    );
    for (final line in [page.header.single, page.lines.single]) {
      final at = line.glyphs.indexWhere(PaintRunText.isPicture);
      final picture = line.glyphs[at];
      expect(picture.advance, 90);
      expect(line.glyphs[at + 1].x, closeTo(picture.x + 90, .01));
      final inked = await tester.runAsync(() async {
        final image = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(key))
            .toImage();
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final from = canvas.windowForPagePoint(
          0,
          Offset(picture.x + 2, line.y + 2),
        );
        final to = canvas.windowForPagePoint(
          0,
          Offset(picture.x + 88, line.y + line.height - 2),
        );
        var dark = 0;
        for (var y = from.dy.ceil(); y < to.dy; y++) {
          for (var x = from.dx.ceil(); x < to.dx; x++) {
            if (data.getUint8((y * image.width + x) * 4) < 128) dark++;
          }
        }
        image.dispose();
        return dark;
      });
      expect(inked, 0);
    }
  });
}
