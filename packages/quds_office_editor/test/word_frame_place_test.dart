// Text boxes that belong to a paragraph, while the text around them changes.
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

WmlParagraph _paragraph(String text) =>
    WmlParagraph(inlines: [WmlRun(text: text)]);

WmlFrame _box(String text, {PictureHorizontalAlignment? align}) => WmlFrame(
  x: align == null ? 200 : 0,
  y: 5,
  width: 100,
  height: 30,
  wrap: WmlFrameWrap.square,
  fillColor: 'FFFF99',
  blocks: [_paragraph(text)],
  place: PictureAdjust(
    wrap: PictureWrap.square,
    horizontalReference: PictureHorizontalReference.margin,
    verticalReference: PictureVerticalReference.paragraph,
    horizontalAlignment: align,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late WmlParagraph host;
  late WmlParagraph next;
  late WmlFrame frame;
  late WordEditorController controller;

  void open({PictureHorizontalAlignment? align}) {
    host = _paragraph('Host text');
    next = _paragraph('Next');
    frame = _box('Box', align: align);
    controller = WordEditorController(
      document: WmlDocument(
        sections: [
          WmlSection(blocks: [_paragraph('First'), host, frame, next]),
        ],
      ),
    );
    addTearDown(controller.dispose);
  }

  void at(WmlParagraph paragraph, int offset) {
    controller.jumpToParagraph(
      controller.document.paragraphs.toList().indexOf(paragraph),
    );
    controller.caret.logicalIndex = offset;
    controller.caret.collapseSelection();
  }

  List<String> outline() => [
    for (final block in controller.document.sections.single.blocks)
      block is WmlParagraph
          ? block.text
          : '[${WordTree.paragraphs([block]).map((p) => p.text).join('|')}]',
  ];

  ({double x, double y}) position() {
    for (final page in controller.laidOut.pages) {
      for (final box in page.frames) {
        if (identical(box.frame, frame)) return (x: box.x, y: box.y);
      }
    }
    throw StateError('The box is on no page.');
  }

  test('Enter leaves the box with the first half', () {
    open();
    at(host, 4);
    controller.insertParagraphBreak();
    expect(outline(), ['First', 'Host', '[Box]', ' text', 'Next']);
    // The text goes on in the new paragraph, not in the box.
    controller.insertText('!');
    expect(outline(), ['First', 'Host', '[Box]', '! text', 'Next']);
    controller
      ..undo()
      ..undo();
    expect(outline(), ['First', 'Host text', '[Box]', 'Next']);
  });

  test('Backspace and Delete join the paragraphs around a box', () {
    for (final backward in [true, false]) {
      open();
      backward ? at(next, 0) : at(host, 9);
      controller.deleteSelectionOr(backward: backward);
      expect(outline(), ['First', 'Host textNext', '[Box]']);
      expect(controller.caret.logicalIndex, 9);
      controller.undo();
      expect(outline(), ['First', 'Host text', '[Box]', 'Next']);
    }
  });

  test('a deletion that leaves the start of a paragraph leaves its box', () {
    open();
    at(host, 4);
    controller.caret
      ..selectionAnchorParagraph = 1
      ..selectionAnchor = 4
      ..paragraphIndex = 3
      ..logicalIndex = 2;
    controller.deleteSelectionOr(backward: true);
    expect(outline(), ['First', 'Hostxt', '[Box]']);
    controller.undo();
    expect(outline(), ['First', 'Host text', '[Box]', 'Next']);
  });

  test('a new block comes after the box', () {
    open();
    at(host, 2);
    controller.insertHeading(text: 'Heading');
    expect(outline(), ['First', 'Host text', '[Box]', 'Heading', 'Next']);
  });

  test('an aligned box is moved from where it stands', () {
    open(align: PictureHorizontalAlignment.right);
    controller.relayout();
    final before = position();
    final place = frame.place;
    controller.selectFrame(frame);
    controller.nudgeSelectedFrame(dx: -30, dy: 6);
    final moved = position();
    expect(moved.x, closeTo(before.x - 30, 0.01));
    expect(moved.y, closeTo(before.y + 6, 0.01));
    expect(frame.place?.horizontalAlignment, isNull);
    controller.undo();
    expect(frame.place, same(place));
    expect(position(), before);
    controller.redo();
    expect(position(), moved);
  });

  test('a box can go above its paragraph', () {
    open();
    controller.relayout();
    final before = position();
    controller.selectFrame(frame);
    controller.nudgeSelectedFrame(dx: 0, dy: -12);
    expect(position().y, closeTo(before.y - 12, 0.01));
  });
}
