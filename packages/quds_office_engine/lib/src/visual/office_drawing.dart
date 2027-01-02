import '../slide/model/pml_presentation.dart';

/// Shapes that stand together as one picture, as a group in a document does.
final class OfficeDrawing {
  OfficeDrawing({
    required this.width,
    required this.height,
    required this.shapes,
  });

  /// The space of the [shapes], in points.
  final double width, height;

  /// From the lowest to the topmost, with their places in that space.
  final List<PmlShape> shapes;

  /// The runs in the text of the [shapes] that are numbers of pages, with the
  /// instructions of their fields.
  final Map<PmlTextRun, String> fields = Map.identity();

  /// The drawing with the texts that [valueOf] gives for those.
  OfficeDrawing withFields(String? Function(String instruction) valueOf) =>
      fields.isEmpty
      ? this
      : OfficeDrawing(
          width: width,
          height: height,
          shapes: [
            for (final shape in shapes)
              if (shape.richText.any(
                (paragraph) => paragraph.runs.any(fields.containsKey),
              ))
                _filled(shape, valueOf)
              else
                shape,
          ],
        );

  PmlShape _filled(
    PmlShape shape,
    String? Function(String instruction) valueOf,
  ) {
    final paragraphs = [
      for (final paragraph in shape.richText)
        paragraph.copy()
          ..runs = [
            for (final run in paragraph.runs)
              switch (fields[run]) {
                final code? => run.copy()..text = valueOf(code) ?? run.text,
                null => run,
              },
          ],
    ];
    return shape.copy()
      ..richText = paragraphs
      ..text = [
        for (final paragraph in paragraphs)
          paragraph.runs.map((run) => run.text).join(),
      ].join('\n');
  }

  /// The shapes with their places in a picture of this size.
  Iterable<
    ({
      PmlShape shape,
      ({double left, double top, double width, double height}) box,
    })
  >
  at(double x, double y, double width, double height) sync* {
    final sx = this.width > 0 ? width / this.width : 1.0;
    final sy = this.height > 0 ? height / this.height : 1.0;
    for (final shape in shapes) {
      final place = shape.transform;
      yield (
        shape: shape,
        box: (
          left: x + place.xPoints * sx,
          top: y + place.yPoints * sy,
          width: place.widthPoints * sx,
          height: place.heightPoints * sy,
        ),
      );
    }
  }
}
