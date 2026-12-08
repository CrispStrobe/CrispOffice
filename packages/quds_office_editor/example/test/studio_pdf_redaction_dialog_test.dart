import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  PdfFile? file,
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
                    file: file,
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

PdfFile _labeledFile() {
  final document = PdfDocument();
  for (final label in ['intro', 'review', 'appendix']) {
    document.addPage(
      PdfPage(width: 200, height: 140, content: Uint8List(0), label: label),
    );
  }
  return PdfFile.open(document.save());
}

Future<void> _submit(WidgetTester tester, String value) async {
  await tester.enterText(_key('page-field'), value);
  await tester.testTextInput.receiveAction(TextInputAction.go);
  await tester.pumpAndSettle();
}

Future<void> _markAction(WidgetTester tester, String action) async {
  await tester.tap(find.byTooltip('Mark actions'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('review finds labeled, physical and relative pages', (
    tester,
  ) async {
    final visited = <int>[];
    await _open(
      tester,
      file: _labeledFile(),
      readPage: (page) {
        visited.add(page);
        return _displayPage(page);
      },
      onExport: (_, _, _) async => false,
    );
    await _submit(tester, 'missing');
    expect(find.byTooltip('Page not found'), findsOneWidget);
    expect(
      tester.widget<TextField>(_key('page-field')).controller!.text,
      'missing',
    );
    await _submit(tester, ' appendix ');
    expect(find.byTooltip('Page not found'), findsNothing);
    await _submit(tester, '−٢');
    await _submit(tester, '٢');
    expect(visited, [0, 2, 0, 1]);
  });

  testWidgets('marked page navigation includes locked marks and page labels', (
    tester,
  ) async {
    final visited = <int>[];
    await _open(
      tester,
      file: _labeledFile(),
      existingMarks: [_sourceMark],
      initialMarks: const [
        PdfRedactRect(
          pageIndex: 2,
          rect: PdfRect(x: 2, y: 3, width: 4, height: 5),
        ),
        PdfRedactRect(
          pageIndex: 2,
          rect: PdfRect(x: 8, y: 9, width: 6, height: 7),
        ),
      ],
      readPage: (page) {
        visited.add(page);
        return _displayPage(page);
      },
      onExport: (_, _, _) async => false,
    );
    Future<void> jump(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
    }

    await jump(LogicalKeyboardKey.pageDown);
    await jump(LogicalKeyboardKey.pageDown);
    await jump(LogicalKeyboardKey.pageUp);
    expect(visited, [0, 1, 2, 1]);

    await tester.tap(find.byTooltip('Marked pages'));
    await tester.pumpAndSettle();
    final entry = find.ancestor(
      of: find.text('Page appendix (3)'),
      matching: find.byType(PopupMenuItem<int>),
    );
    expect(
      find.descendant(of: entry, matching: find.text('2')),
      findsOneWidget,
    );
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(visited.last, 2);
  });

  testWidgets('page clear, undo and redo keep source and other pages intact', (
    tester,
  ) async {
    const first = PdfRedactRect(
      pageIndex: 1,
      rect: PdfRect(x: 2, y: 3, width: 4, height: 5),
    );
    const second = PdfRedactRect(
      pageIndex: 1,
      rect: PdfRect(x: 8, y: 9, width: 4, height: 5),
    );
    const other = PdfRedactRect(
      pageIndex: 2,
      rect: PdfRect(x: 8, y: 9, width: 4, height: 5),
    );
    late List<PdfRedactRect> marks;
    await _open(
      tester,
      initialPage: 1,
      existingMarks: [_sourceMark],
      initialMarks: [first, other, second],
      onExport: (selection, _, _) async {
        marks = selection;
        return true;
      },
    );
    await tester.tap(_key('mark-2'));
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(_key('mark-2')).selected, isTrue);
    final highlight = find.descendant(
      of: _key('preview'),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).border?.dimensions
                    .resolve(TextDirection.ltr)
                    .left ==
                3,
      ),
    );
    expect(highlight, findsOneWidget);
    await _markAction(tester, 'Clear editable marks on page');
    expect(_key('mark-0'), findsNothing);
    expect(find.text('Source marks (1)'), findsOneWidget);
    await _command(tester, 'undo');
    expect(_key('mark-0'), findsOneWidget);
    expect(_key('mark-2'), findsOneWidget);
    await _markAction(tester, 'Redo');
    expect(_key('mark-0'), findsNothing);
    await _command(tester, 'export');
    await _command(tester, 'confirm');
    expect(marks, [other]);
  });

  testWidgets('export progress is monotonic and retired callbacks are inert', (
    tester,
  ) async {
    final finish = <Completer<bool>>[];
    final progress = <ValueChanged<int>>[];
    final isCurrent = <bool Function()>[];
    await _open(
      tester,
      existingMarks: [_sourceMark],
      onExport: (_, active, onPage) {
        isCurrent.add(active);
        progress.add(onPage);
        final result = Completer<bool>();
        finish.add(result);
        return result.future;
      },
    );
    Future<void> start() async {
      await _command(tester, 'export');
      await tester.tap(_key('confirm'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }

    await start();
    progress[0](2);
    progress[0](1);
    await tester.pump();
    expect(find.text('Pages processed 2 / 3'), findsOneWidget);
    finish[0].complete(false);
    await tester.pumpAndSettle();
    expect(isCurrent[0](), isFalse);

    await start();
    progress[0](3);
    await tester.pump();
    expect(isCurrent[0](), isFalse);
    expect(isCurrent[1](), isTrue);
    expect(find.text('Pages processed 0 / 3'), findsOneWidget);
    progress[1](1);
    await tester.pump();
    expect(find.text('Pages processed 1 / 3'), findsOneWidget);
    finish[1].complete(true);
    await tester.pumpAndSettle();
    expect(isCurrent[1](), isFalse);
  });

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
