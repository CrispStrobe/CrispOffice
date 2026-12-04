import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:quds_office_studio/studio_pdf_redacted_copy.dart';

const _channel = MethodChannel('com.crispoffice/pdf_archive');
const _page0 = PdfPageInfo(
  index: 0,
  mediaBox: PdfBox(llx: 0, lly: 0, urx: 20, ury: 30),
  cropBox: PdfBox(llx: 10, lly: 20, urx: 14, ury: 26),
);
const _page1 = PdfPageInfo(
  index: 1,
  mediaBox: PdfBox(llx: 0, lly: 0, urx: 20, ury: 30),
  cropBox: PdfBox(llx: 8, lly: 10, urx: 12, ury: 16),
  rotate: 90,
);
const _mark = PdfRedactRect(
  pageIndex: 0,
  rect: PdfRect(x: 1, y: 1, width: 2, height: 2),
);

final _portrait = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAIAAABrW6giAAAAG3RFWHRDb21tZW50'
  'AFBOR19NRVRBREFUQV9TRUNSRVRY3stsAAAAF0lEQVR4nGPg83wPRwwgDAbYOCjK'
  'sHMAjfcZeV0O6H0AAAAASUVORK5CYII=',
);
final _landscape = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAYAAAAECAIAAAAiZtkUAAAAG3RFWHRDb21tZW50'
  'AFBOR19NRVRBREFUQV9TRUNSRVRY3stsAAAAFUlEQVR4nGPg83yPhhhAGAwICaEh'
  'AKdtGXkOumycAAAAAElFTkSuQmCC',
);
final _userUnit = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAwAAAAICAIAAABChommAAAAG3RFWHRDb21tZW50'
  'AFBOR19NRVRBREFUQV9TRUNSRVRY3stsAAAAGUlEQVR4nGPg83xPEDGAMBhQQxFR'
  '1g02RQC5K3UppK/PggAAAABJRU5ErkJggg==',
);
final _transparent = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAG3RFWHRDb21tZW50'
  'AFBOR19NRVRBREFUQV9TRUNSRVRY3stsAAAAGUlEQVR4nGPg83z/HxkzgAkowC2A'
  'oQWvAABOvC1lIQ57FQAAAABJRU5ErkJggg==',
);

Map<String, Object> _reply({
  PdfPageInfo page = _page0,
  int pageCount = 1,
  int masks = 1,
  double userUnit = 1,
  Uint8List? png,
}) => {
  'png': png ?? (page.rotate == 0 ? _portrait : _landscape),
  'width': page.width * userUnit,
  'height': page.height * userUnit,
  'pageCount': pageCount,
  'maskCount': masks,
  'geometry': {
    'cropX': page.cropBox.llx,
    'cropY': page.cropBox.lly,
    'cropWidth': page.cropBox.width,
    'cropHeight': page.cropBox.height,
    'rotation': page.rotate,
  },
};

Matcher _failure(StudioPdfRedactionFailure reason) =>
    isA<StudioPdfRedactionException>().having(
      (error) => error.reason,
      'reason',
      reason,
    );

Uint8List _source(int pages) {
  final doc = PdfDocument(
    title: 'SOURCE_TITLE_SECRET',
    author: 'SOURCE_AUTHOR_SECRET',
  );
  for (var index = 0; index < pages; index++) {
    doc.addPage(
      PdfPage(
        width: 20,
        height: 30,
        content: Uint8List.fromList(
          ascii.encode('BT /F1 8 Tf (SOURCE_TEXT_SECRET) Tj ET'),
        ),
        label: 'SOURCE_LABEL_SECRET',
        links: const [
          PdfLinkAnnot(
            x: 1,
            y: 1,
            width: 2,
            height: 2,
            uri: 'https://example.test/SOURCE_LINK_SECRET',
          ),
        ],
      ),
    );
  }
  doc.outlines.add(
    const PdfOutlineItem(title: 'SOURCE_BOOKMARK_SECRET', pageIndex: 0),
  );
  return doc.save(options: const PdfSaveOptions(pdfA: true));
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('builds a fresh opaque image-only PDF across pages', () async {
    final source = _source(2);
    final visits = <int>[];
    final progress = <int>[];
    String? staged;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      expect(call.method, 'renderRedactedPage');
      final args = call.arguments as Map;
      final path = args['path'] as String;
      staged ??= path;
      expect(path, staged);
      expect(await File(path).readAsBytes(), source);
      final parent = File(path).parent;
      if (!Platform.isWindows) expect((await parent.stat()).mode & 0x3f, 0);
      expect(args['dpi'], 72);
      final index = args['pageIndex'] as int;
      visits.add(index);
      expect(
        args['regions'],
        index == 0
            ? [
                {'x': 1.0, 'y': 1.0, 'width': 2.0, 'height': 2.0},
              ]
            : isEmpty,
      );
      return _reply(
        pageCount: 2,
        page: index == 0 ? _page0 : _page1,
        masks: index == 0 ? 1 : 2,
      );
    });

    final bytes = (await studioBuildRedactedPdfCopy(
      readBytes: () async => source,
      pageCount: 2,
      regions: const [_mark],
      expectedPages: const [_page0, _page1],
      shouldContinue: () => true,
      onPage: progress.add,
      dpi: 72,
    ))!;
    expect(visits, [0, 1]);
    expect(progress, [1, 2]);
    expect(File(staged!).parent.existsSync(), isFalse);

    final pdf = PdfFile.open(bytes);
    expect(pdf.pageCount, 2);
    expect(pdf.info.title, 'Redacted document');
    expect(pdf.info.author, isEmpty);
    expect(pdf.info.xmp, isEmpty);
    expect(pdf.pdfAProfile, isNull);
    expect(pdf.outline, isNull);
    expect(pdf.structTree, isNull);
    expect(pdf.form.fields, isEmpty);
    expect(pdf.embeddedFiles, isEmpty);
    expect(latin1.decode(bytes), isNot(contains('SOURCE_')));
    expect(latin1.decode(bytes), isNot(contains('PNG_METADATA_SECRET')));
    for (final (index, dimensions) in [(4, 6), (6, 4)].indexed) {
      final page = pdf.displayList(index);
      expect(page.failed, isFalse);
      expect(page.page.label, isEmpty);
      expect(page.page.rotate, 0);
      expect(page.page.width, dimensions.$1);
      expect(page.page.height, dimensions.$2);
      expect(page.runs, isEmpty);
      expect(pdf.annotsOn(index), isEmpty);
      final image = page.ops.whereType<PdfDrawImage>().single;
      expect(image.hasAlpha, isFalse);
      expect(image.bytes.take(3), [14, 73, 239]);
      expect(image.bytes.skip((dimensions.$1 + 1) * 3).take(3), [0, 0, 0]);
    }

    final path = Platform.environment['CRISP_STUDIO_REDACTION_MOCK_OUTPUT'];
    if (path != null) File(path).writeAsBytesSync(bytes);
  });

  test('returns a native preview with rotated UserUnit geometry', () async {
    final source = _source(2);
    String? staged;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      final args = call.arguments as Map;
      expect(args['pageIndex'], 1);
      expect(args['regions'], isEmpty);
      staged = args['path'] as String;
      return _reply(
        page: _page1,
        pageCount: 2,
        masks: 0,
        userUnit: 2,
        png: _userUnit,
      );
    });
    final result = await studioPreviewRedactionPage(
      source: source,
      expectedPages: const [_page0, _page1],
      pageIndex: 1,
      dpi: 72,
    );
    expect(result, _userUnit);
    expect(File(staged!).parent.existsSync(), isFalse);
  });

  test('cancellation stops before loading or after the first page', () async {
    var reads = 0;
    var active = false;
    final progress = <int>[];
    final visits = <int>[];
    String? staged;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      final args = call.arguments as Map;
      staged = args['path'] as String;
      visits.add(args['pageIndex'] as int);
      return _reply(pageCount: 2);
    });

    Future<Uint8List?> build() => studioBuildRedactedPdfCopy(
      readBytes: () async {
        reads++;
        return _source(2);
      },
      pageCount: 2,
      regions: const [_mark],
      expectedPages: const [_page0, _page1],
      shouldContinue: () => active,
      onPage: (page) {
        progress.add(page);
        active = false;
      },
      dpi: 72,
    );

    expect(await build(), isNull);
    expect(reads, 0);
    expect(visits, isEmpty);
    active = true;
    expect(await build(), isNull);
    expect(reads, 1);
    expect(visits, [0]);
    expect(progress, [1]);
    expect(File(staged!).parent.existsSync(), isFalse);
  });

  test('requires an actual explicit or source annotation mask', () async {
    String? staged;
    var maskCount = 0;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      final args = call.arguments as Map;
      expect(args['regions'], isEmpty);
      staged = args['path'] as String;
      return _reply(masks: maskCount);
    });
    Future<Uint8List?> build() => studioBuildRedactedPdfCopy(
      readBytes: () async => _source(1),
      pageCount: 1,
      regions: const [],
      shouldContinue: () => true,
      onPage: (_) {},
      dpi: 72,
    );
    await expectLater(
      build(),
      throwsA(_failure(StudioPdfRedactionFailure.noRegions)),
    );
    expect(File(staged!).parent.existsSync(), isFalse);
    maskCount = 1;
    expect(await build(), isNotNull);
    expect(File(staged!).parent.existsSync(), isFalse);
  });

  test('rejects invalid plans before reading source bytes', () async {
    var reads = 0;
    Future<Uint8List?> build(
      int count,
      List<PdfRedactRect> marks, {
      List<PdfPageInfo>? expected,
    }) => studioBuildRedactedPdfCopy(
      readBytes: () async {
        reads++;
        return _source(1);
      },
      pageCount: count,
      regions: marks,
      expectedPages: expected,
      shouldContinue: () => true,
      onPage: (_) {},
    );
    await expectLater(
      build(
        1,
        const [
          PdfRedactRect(
            pageIndex: 0,
            rect: PdfRect(x: 3, y: 1, width: 2, height: 2),
          ),
        ],
        expected: const [_page0],
      ),
      throwsA(_failure(StudioPdfRedactionFailure.invalidPlan)),
    );
    await expectLater(
      build(1, const [
        PdfRedactRect(
          pageIndex: 1,
          rect: PdfRect(x: 1, y: 1, width: 2, height: 2),
        ),
      ]),
      throwsA(_failure(StudioPdfRedactionFailure.invalidPlan)),
    );
    await expectLater(
      build(1025, const []),
      throwsA(_failure(StudioPdfRedactionFailure.limitExceeded)),
    );
    expect(reads, 0);
  });

  test(
    'fails closed on protocol mismatches and a transparent raster',
    () async {
      final duplicateHeader = Uint8List.fromList([
        ..._portrait.take(33),
        ..._portrait.skip(8),
      ]);
      final invalid = [
        _reply(pageCount: 2),
        _reply(masks: 0),
        _reply(page: _page1),
        _reply(png: _landscape),
        _reply(png: duplicateHeader),
        _reply()..['textLines'] = ['SOURCE_TEXT_SECRET'],
        _reply()..['width'] = 300,
        _reply(png: _transparent),
      ];

      for (final reply in invalid) {
        String? staged;
        messenger.setMockMethodCallHandler(_channel, (call) async {
          staged = (call.arguments as Map)['path'] as String;
          return reply;
        });
        await expectLater(
          studioBuildRedactedPdfCopy(
            readBytes: () async => _source(1),
            pageCount: 1,
            regions: const [_mark],
            expectedPages: const [_page0],
            shouldContinue: () => true,
            onPage: (_) => fail('The invalid page must not report progress'),
            dpi: 72,
          ),
          throwsA(_failure(StudioPdfRedactionFailure.invalidRender)),
        );
        expect(File(staged!).parent.existsSync(), isFalse);
      }
    },
  );

  test('removes private staging even when native rendering throws', () async {
    String? staged;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      staged = (call.arguments as Map)['path'] as String;
      throw PlatformException(code: 'pdf_archive_invalid_page');
    });
    await expectLater(
      studioBuildRedactedPdfCopy(
        readBytes: () async => _source(1),
        pageCount: 1,
        regions: const [_mark],
        shouldContinue: () => true,
        onPage: (_) => fail('The failed page must not report progress'),
      ),
      throwsA(isA<PlatformException>()),
    );
    expect(File(staged!).parent.existsSync(), isFalse);
  });
}
