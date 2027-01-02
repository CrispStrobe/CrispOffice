import 'dart:convert';
import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_automation.dart';
import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
);

WmlParagraph _p(String text) => WmlParagraph(inlines: [WmlRun(text: text)]);

WmlVisual _picture({double width = 100, double height = 150}) => WmlVisual(
  visual: OfficeVisual(
    kind: OfficeVisualKind.picture,
    title: 'Logo',
    imageBytes: _png,
    width: width,
    height: height,
  ),
);

/// A file whose header or footer has a picture alone in a paragraph without
/// properties, between two lines.
Uint8List _file({bool footer = false, double height = 150}) {
  final bytes = WordSerializer().writeBytes(
    WmlDocument(
      sections: [
        WmlSection(
          header: footer ? null : [_p('Above'), _p('Below')],
          footer: footer ? [_p('Above'), _p('Below')] : null,
          headerVisuals: footer ? null : [_picture(height: height)],
          footerVisuals: footer ? [_picture(height: height)] : null,
          blocks: [_p('Body')],
        ),
      ],
    ),
  );
  final package = OpcPackage.openBytes(Uint8List.fromList(bytes));
  final part = package.getPart(
    footer ? '/word/footer1.xml' : '/word/header1.xml',
  )!;
  final xml = part.readText();
  final paragraphs = RegExp(
    '<w:p>.*?</w:p>|<w:p .*?</w:p>',
    dotAll: true,
  ).allMatches(xml).map((match) => match.group(0)!).toList();
  expect(paragraphs, hasLength(3));
  final picture = paragraphs.singleWhere((text) => text.contains('<w:drawing'));
  final others = [...paragraphs]..remove(picture);
  part.writeText(
    xml.replaceRange(
      xml.indexOf(paragraphs.first),
      xml.lastIndexOf('</w:p>') + 6,
      '${others.first}$picture${others.last}',
    ),
  );
  return package.save();
}

WmlDocument _read(Uint8List bytes) => WordDeserializer().readBytes(bytes);

/// What the steps tell about the header of [bytes], after those in [steps].
Future<(List<Object?> images, List<Object?> texts)> _header(
  Uint8List bytes, [
  List<(String, Map<String, Object?>)> steps = const [],
]) async {
  final document = OfficeOperationDocument.open(bytes, OfficeMacroFormat.docx);
  for (final (tool, arguments) in steps) {
    document.apply('docx.$tool', {'story': 'header', 'image': 0, ...arguments});
  }
  final told = OfficeOperationCatalog.inspect(_read(await document.save()));
  final section = (told['sections']! as List).single as Map;
  return (
    [
      for (final image in section['headerImages'] as List)
        (image as Map)['height'],
    ],
    [for (final p in section['header'] as List) (p as Map)['text']],
  );
}

void main() {
  test('a picture stands between the lines of a header, in its own size', () {
    var document = WordDeserializer().readBytes(_file());
    for (var save = 0; save < 3; save++) {
      final section = document.sections.single;
      expect(section.headerVisuals, isEmpty);
      expect(section.header, hasLength(3));
      final visual = WordStory.inTextOf(section.header).single.visual;
      expect((visual.width, visual.height), (100, 150));
      document = WordDeserializer().readBytes(
        WordSerializer().writeBytes(document),
      );
    }
  });

  for (final footer in [false, true]) {
    test(
      'a high picture in a ${footer ? 'footer' : 'header'} has its room',
      () {
        final page = WordLayoutEngine(
          font: null,
        ).layout(_read(_file(footer: footer))).pages.single;
        final lines = footer ? page.footer : page.header;
        expect(lines, hasLength(3));
        final [above, picture, below] = lines;
        expect((above.text, below.text), ('Above', 'Below'));
        expect(picture.height, greaterThanOrEqualTo(150));
        expect(picture.y, greaterThanOrEqualTo(above.y + above.height - .01));
        expect(below.y, greaterThanOrEqualTo(picture.y + picture.height - .01));
        final body = page.lines.single;
        if (footer) {
          expect(below.y + below.height, lessThan(page.height));
          expect(body.y + body.height, lessThan(above.y));
        } else {
          expect(body.y, greaterThanOrEqualTo(below.y + below.height - .01));
        }
      },
    );
  }

  test('steps find, change and remove a picture in the header', () async {
    final (images, texts) = await _header(_file());
    expect(images, [150]);
    expect(texts, hasLength(3));
    final (changed, _) = await _header(_file(), [
      ('imageSize', {'width': 40, 'height': 60}),
    ]);
    expect(changed, [60]);
    final (none, left) = await _header(_file(), [('imageRemove', {})]);
    expect(none, isEmpty);
    expect(left, ['Above', 'Below']);
  });

  test('a picture put beside the text of a header is not distorted', () {
    for (final (width, height) in [
      (100.0, 300.0),
      (200.0, 5.0),
      (900.0, 90.0),
    ]) {
      for (final footer in [false, true]) {
        final list = [_picture(width: width, height: height)];
        final document = WmlDocument(
          sections: [
            WmlSection(
              headerVisuals: footer ? null : list,
              footerVisuals: footer ? list : null,
              blocks: [_p('Body')],
            ),
          ],
        );
        final page = WordLayoutEngine(font: null).layout(document).pages.single;
        final box = page.frames.singleWhere((box) => box.visual != null);
        expect(box.width / box.height, closeTo(width / height, .01));
        expect(box.width, lessThanOrEqualTo(page.width));
        expect(box.y + box.height, lessThanOrEqualTo(page.height));
      }
    }
  });
}
