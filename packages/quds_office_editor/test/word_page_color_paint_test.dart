// The color of the pages is seen, and can be changed and taken back.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

const _key = ValueKey('page');

Future<WordEditorController> _open(
  WidgetTester tester,
  OfficeTheme theme,
) async {
  await tester.binding.setSurfaceSize(const Size(900, 700));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final word = WordEditorController(
    document: WmlDocument.empty(text: 'Text')..pageColor = 'FFFFCC',
    config: OfficeSurfaceConfig(
      autofocus: false,
      theme: theme.copyWith(fontFamily: 'Arial'),
    ),
  );
  addTearDown(word.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: RepaintBoundary(
        key: _key,
        child: QudsWordEditor(controller: word, enableLiveProofing: false),
      ),
    ),
  );
  await tester.pump();
  return word;
}

/// The color near the upper left corner of the first page.
Future<String> _paper(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_key));
  final canvas = tester.renderObject<RenderWordCanvas>(find.byType(WordCanvas));
  final point = boundary.globalToLocal(
    canvas.localToGlobal(canvas.windowForPagePoint(0, const Offset(20, 20))),
  );
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final start = (point.dy.floor() * image.width + point.dx.floor()) * 4;
    image.dispose();
    return [
      for (var i = 0; i < 3; i++)
        data.getUint8(start + i).toRadixString(16).padLeft(2, '0'),
    ].join().toUpperCase();
  }))!;
}

void main() {
  testWidgets('pages have the color of the document', (tester) async {
    final word = await _open(tester, OfficeTheme.light);
    expect(await _paper(tester), 'FFFFCC');

    word.setPageColor('e8f1fb');
    await tester.pump();
    expect(await _paper(tester), 'E8F1FB');
    word.setPageColor('blue');
    expect(word.document.pageColor, 'E8F1FB');
    word.setPageColor(null);
    await tester.pump();
    expect(await _paper(tester), 'FFFFFF');

    word.undo();
    await tester.pump();
    expect(await _paper(tester), 'E8F1FB');
    word.undo();
    await tester.pump();
    expect(await _paper(tester), 'FFFFCC');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('dark pages stay dark', (tester) async {
    await _open(tester, OfficeTheme.dark);
    final dark = OfficeTheme.dark.pageBackground.toARGB32() & 0xFFFFFF;
    expect(
      await _paper(tester),
      dark.toRadixString(16).padLeft(6, '0').toUpperCase(),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
