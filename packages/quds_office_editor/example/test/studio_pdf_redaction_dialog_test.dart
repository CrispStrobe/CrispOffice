import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:quds_office_studio/studio_pdf_redaction_dialog.dart';

const _crop = PdfBox(llx: 25, lly: 40, urx: 225, ury: 180);
const _box = PdfBox(llx: 0, lly: 0, urx: 260, ury: 220);
const _sourceMark = PdfRedactRect(
  pageIndex: 1,
  rect: PdfRect(x: 12, y: 15, width: 25, height: 20),
);

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAABAAAAAMCAYAAABr5z2BAAAAGklEQVR4nGP8z8DQwEAB'
  'YKJE86gBowYMHgMAs80Blz3eb60AAAAASUVORK5CYII=',
);

PdfDisplayList _displayPage(int index, {int? rotate}) => PdfDisplayList(
  page: PdfPageInfo(
    index: index,
    mediaBox: _box,
    cropBox: _crop,
    rotate: rotate ?? (index == 1 ? 90 : 0),
  ),
);

Finder _key(String key) => find.byKey(ValueKey('pdf-redaction-$key'));

Future<void> _open(
  WidgetTester tester, {
  required StudioPdfRedactionExport onExport,
  ValueChanged<bool?>? onClose,
  FutureOr<PdfDisplayList> Function(int)? readPage,
  Future<Uint8List> Function(int)? readPreview,
  List<PdfRedactRect> existingMarks = const [],
  List<PdfRedactRect> initialMarks = const [],
  int initialPage = 0,
  int pageCount = 3,
  TextDirection direction = TextDirection.ltr,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () async {
              final result = await showDialog<bool>(
                context: context,
                builder: (_) => Directionality(
                  textDirection: direction,
                  child: StudioPdfRedactionDialog(
                    initialPage: initialPage,
                    pageCount: pageCount,
                    initialMarks: initialMarks,
                    existingMarks: existingMarks,
                    readPage: readPage ?? _displayPage,
                    readPreview: readPreview,
                    t: (en, de, ar) => direction == TextDirection.ltr ? en : ar,
                    onExport: onExport,
                  ),
                ),
              );
              onClose?.call(result);
            },
            child: const Text('Open redaction review'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open redaction review'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _command(WidgetTester tester, String key) async {
  await tester.tap(_key(key));
  await tester.pumpAndSettle();
}

void main() {
  for (final (rotation, from, to) in [
    (0, const Offset(50, 35), const Offset(155, 115)),
    (90, const Offset(25, 50), const Offset(105, 155)),
    (180, const Offset(45, 25), const Offset(150, 105)),
    (270, const Offset(35, 45), const Offset(115, 150)),
  ]) {
    testWidgets('draws crop-relative marks on a $rotation° page', (
      tester,
    ) async {
      final read = <int>[];
      late List<PdfRedactRect> submitted;
      await _open(
        tester,
        initialPage: 1,
        existingMarks: [_sourceMark],
        readPage: (index) {
          read.add(index);
          return _displayPage(index, rotate: rotation);
        },
        onExport: (marks, shouldContinue, onPage) async {
          submitted = marks;
          expect(shouldContinue(), isTrue);
          onPage(3);
          return true;
        },
      );
      expect(read, [1]);
      expect(find.text('Source marks (1)'), findsOneWidget);
      final render = tester.getRect(_key('preview'));
      final scale = render.width / (rotation % 180 == 0 ? 200 : 140);
      final gesture = await tester.startGesture(render.topLeft + from * scale);
      await gesture.moveTo(render.topLeft + to * scale);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_key('mark-0'), findsOneWidget);
      await _command(tester, 'remove-0');
      expect(_key('mark-0'), findsNothing);
      await _command(tester, 'undo');
      expect(_key('mark-0'), findsOneWidget);
      await _command(tester, 'next-page');
      expect(read, [1, 2]);
      expect(_key('mark-0'), findsNothing);
      await tester.tap(find.byTooltip('Marked pages').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Page 2'));
      await tester.pumpAndSettle();
      expect(read, [1, 2, 1]);
      expect(_key('mark-0'), findsOneWidget);
      await _command(tester, 'export');
      expect(find.text('Export redacted copy?'), findsOneWidget);
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(_key('mark-0'), findsOneWidget);
      await _command(tester, 'export');
      await _command(tester, 'confirm');
      expect(submitted, hasLength(1));
      expect(() => submitted.add(_sourceMark), throwsUnsupportedError);
      final mark = submitted.single;
      expect(mark.pageIndex, 1);
      expect(mark.rect.x, closeTo(50, 0.0001));
      expect(mark.rect.y, closeTo(35, 0.0001));
      expect(mark.rect.width, closeTo(105, 0.0001));
      expect(mark.rect.height, closeTo(80, 0.0001));
      expect(find.byType(StudioPdfRedactionDialog), findsNothing);
    });
  }

  testWidgets('stops progress and retries a source-mark-only export', (
    tester,
  ) async {
    final pending = Completer<bool>();
    bool? closed;
    late bool Function() shouldContinue;
    var calls = 0;
    await _open(
      tester,
      initialPage: 1,
      existingMarks: [_sourceMark],
      onClose: (value) => closed = value,
      onExport: (marks, canContinue, onPage) {
        expect(marks, isEmpty);
        shouldContinue = canContinue;
        calls++;
        onPage(1);
        return calls == 1 ? pending.future : Future.value(true);
      },
    );
    await _command(tester, 'export');
    await tester.tap(_key('confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Pages processed 1 / 3'), findsOneWidget);
    expect(shouldContinue(), isTrue);
    expect(tester.widget<IconButton>(_key('next-page')).onPressed, isNull);
    await tester.tap(_key('stop'));
    await tester.pump();
    expect(shouldContinue(), isFalse);
    pending.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('Export stopped.'), findsOneWidget);
    expect(closed, isNull);
    await _command(tester, 'export');
    await _command(tester, 'confirm');
    expect(closed, isTrue);
    expect(calls, 2);
  });

  testWidgets('native preview is required and stale pages cannot be marked', (
    tester,
  ) async {
    final stale = Completer<Uint8List>();
    final attempted = <int>[];
    late Completer<Uint8List> latest;
    await _open(
      tester,
      existingMarks: [_sourceMark],
      readPreview: (page) {
        attempted.add(page);
        if (page == 0) return stale.future;
        latest = Completer<Uint8List>();
        return latest.future;
      },
      onExport: (_, _, _) async => fail('The blocked export was invoked'),
    );
    expect(attempted, [0]);
    expect(_key('preview'), findsNothing);
    expect(tester.widget<FilledButton>(_key('export')).onPressed, isNull);
    await tester.tap(_key('next-page'));
    await tester.pump();
    await tester.tap(_key('next-page'));
    await tester.pump();
    stale.complete(_png);
    await tester.pump();
    expect(attempted, [0, 2]);
    expect(_key('preview'), findsNothing);
    latest.completeError(const FormatException('Native preview failed'));
    await tester.pumpAndSettle();
    expect(find.text('Preview unavailable.'), findsOneWidget);
    expect(tester.widget<FilledButton>(_key('export')).onPressed, isNull);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(attempted, [0, 2, 2]);
    await tester.runAsync(() async {
      latest.complete(_png);
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (find.byType(RawImage).evaluate().isEmpty &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsOneWidget);
    expect(_key('preview'), findsOneWidget);
    expect(tester.widget<FilledButton>(_key('export')).onPressed, isNotNull);
  });

  testWidgets('an Arabic review fits a compact viewport', (tester) async {
    await tester.binding.setSurfaceSize(const Size(330, 470));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _open(
      tester,
      direction: TextDirection.rtl,
      initialPage: 1,
      existingMarks: [_sourceMark],
      onExport: (_, _, _) async => false,
    );
    expect(find.text('حجب محتوى PDF'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _command(tester, 'export');
    expect(find.text('تصدير نسخة محجوبة؟'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
