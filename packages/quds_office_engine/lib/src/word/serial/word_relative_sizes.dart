import '../../visual/office_visual.dart';
import '../model/wml_document.dart';
import '../model/word_story.dart';
import '../model/word_tree.dart';

/// Gives drawings the size that a file has as a part of the page. The size in
/// numbers beside it can be older, and is often far off.
abstract final class WordRelativeSizes {
  /// Does so for all drawings of [section].
  static void apply(WmlSection section) {
    void picture(OfficeVisual visual) {
      final size = _sizeOf(
        visual.picture,
        section,
        visual.width,
        visual.height,
      );
      if (size == null) return;
      visual
        ..picture.relativeSize = size
        ..width = size.width
        ..height = size.height;
    }

    void story(Iterable<WmlBlock> blocks) {
      for (final block in WordTree.descendants(blocks)) {
        if (block is WmlVisual) {
          picture(block.visual);
        } else if (block is WmlFrame) {
          final size = _sizeOf(block.place, section, block.width, block.height);
          if (size == null) continue;
          block
            ..place!.relativeSize = size
            ..width = size.width
            ..height = size.height;
        } else if (block is WmlParagraph) {
          for (final run in block.inlines) {
            if (run is WmlRun && run.inlineVisual != null) {
              picture(run.inlineVisual!.visual);
            }
          }
        }
      }
    }

    for (final blocks in <Iterable<WmlBlock>>[
      section.blocks,
      ...[WordStory.blocks(section.header), WordStory.blocks(section.footer)],
      ...[WordStory.blocks(section.firstHeader), WordStory.blocks(section.firstFooter)],
      ...[WordStory.blocks(section.evenHeader), WordStory.blocks(section.evenFooter)],
      ...[section.headerVisuals, section.footerVisuals],
      ...[section.firstHeaderVisuals, section.firstFooterVisuals],
      ...[section.evenHeaderVisuals, section.evenFooterVisuals],
    ]) {
      story(blocks);
    }
  }

  static PictureRelativeSize? _sizeOf(
    PictureAdjust? place,
    WmlSection section,
    double width,
    double height,
  ) {
    final size = place?.relativeSize;
    if (size == null || place!.wrap == PictureWrap.inline) return null;
    final (page, margins) = (section.pageSize, section.margins);
    final across = switch (size.widthOf) {
      'margin' => page.width - margins.left - margins.right,
      'page' => page.width,
      'leftMargin' || 'insideMargin' => margins.left,
      'rightMargin' || 'outsideMargin' => margins.right,
      _ => null,
    };
    final down = switch (size.heightOf) {
      'margin' => page.height - margins.top - margins.bottom,
      'page' => page.height,
      'topMargin' || 'insideMargin' => margins.top,
      'bottomMargin' || 'outsideMargin' => margins.bottom,
      _ => null,
    };
    double part(double? whole, double part, double other) =>
        whole == null || whole <= 0 ? other : whole.abs() * part;
    return PictureRelativeSize(
      widthOf: size.widthOf,
      widthPart: size.widthPart,
      heightOf: size.heightOf,
      heightPart: size.heightPart,
      width: part(across, size.widthPart, width),
      height: part(down, size.heightPart, height),
    );
  }
}
