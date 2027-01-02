import 'wml_clone.dart';
import 'wml_document.dart';
import 'word_tree.dart';

/// Where a paragraph of a header or footer stands in a table of it.
///
/// Headers and footers are lists of paragraphs. Those in the cells of a table
/// are there, too, one after the other, and each one knows its [place] in the
/// [table]. So what is done with the list needs to know nothing of tables, and
/// copies of the paragraphs still have them. [WordStory.blocks] puts the table
/// together again.
final class WmlStoryPlace {
  const WmlStoryPlace(this.table, this.place);

  /// The table as it was read, shared by all copies of the paragraph. Later
  /// changes of the text are not there.
  final WmlTable table;

  /// The paragraph that was read here. It only marks the place.
  final WmlParagraph place;
}

/// The blocks of a header or footer.
abstract final class WordStory {
  /// Notes for the paragraphs of [table] where they stand, and returns them.
  static Iterable<WmlParagraph> paragraphsOf(WmlTable table) {
    if (WordTree.paragraphs([table]).isEmpty) {
      table.rows
          .expand((row) => row.cells)
          .firstOrNull
          ?.blocks
          .add(WmlParagraph());
    }
    final paragraphs = WordTree.paragraphs([table]).toList();
    for (final paragraph in paragraphs) {
      paragraph.properties.storyPlace = WmlStoryPlace(table, paragraph);
    }
    return paragraphs;
  }

  /// The tables of [story], as they were read.
  static Set<WmlTable> tablesOf(Iterable<WmlParagraph> story) => {
    for (final paragraph in story) ?paragraph.properties.storyPlace?.table,
  };

  /// The cell in which [paragraph] stood when it was read.
  static WmlTableCell? cellOf(WmlParagraph paragraph) {
    final own = paragraph.properties.storyPlace;
    WmlTableCell? within(WmlTable table) {
      for (final cell in table.rows.expand((row) => row.cells)) {
        final inside = WordTree.descendants(cell.blocks);
        if (inside.every((node) => !identical(node, own!.place))) continue;
        return inside.whereType<WmlTable>().map(within).nonNulls.firstOrNull ??
            cell;
      }
      return null;
    }

    return own == null ? null : within(own.table);
  }

  /// Whether a paragraph of [story] stands in a table.
  static bool hasTables(Iterable<WmlParagraph> story) =>
      story.any((paragraph) => paragraph.properties.storyPlace != null);

  /// The paragraphs of [story], those of tables in their cells.
  ///
  /// The tables are new, but hold the paragraphs of [story] themselves. One
  /// that was added between two of the same table is in the cell of the one
  /// before it. Cells whose paragraphs were all removed are empty.
  static List<WmlBlock> blocks(List<WmlParagraph> story) {
    if (!hasTables(story)) return story;
    final result = <WmlBlock>[];
    for (var start = 0; start < story.length;) {
      final table = story[start].properties.storyPlace?.table;
      if (table == null) {
        result.add(story[start++]);
        continue;
      }
      final order = Map<WmlParagraph, int>.identity();
      for (final place in WordTree.paragraphs([table])) {
        order[place] = order.length;
      }
      final live = Map<WmlParagraph, List<WmlParagraph>>.identity();
      var (at, end) = (-1, start);
      for (var index = start; index < story.length; index++) {
        final own = story[index].properties.storyPlace;
        if (own == null) continue;
        final next = identical(own.table, table) ? order[own.place] ?? -1 : -1;
        // The same table once more, or another one.
        if (next < at || next < 0) break;
        final before = end == start ? own.place : _placeAt(story, end - 1);
        for (var added = end; added < index; added++) {
          _list(live, before).add(story[added]);
        }
        _list(live, own.place).add(story[index]);
        (at, end) = (next, index + 1);
      }
      result.add(_table(table, live));
      start = end;
    }
    return result;
  }

  /// The pictures, shapes and charts that stand in the tables of [story].
  static Iterable<WmlVisual> visualsIn(List<WmlParagraph> story) =>
      hasTables(story)
      ? WordTree.descendants(blocks(story)).whereType<WmlVisual>()
      : const [];

  /// The pictures and charts that stand in the text of [story], and those in
  /// its tables.
  static Iterable<WmlVisual> inTextOf(List<WmlParagraph> story) sync* {
    for (final paragraph in story) {
      for (final run in paragraph.inlines.whereType<WmlRun>()) {
        if (run.inlineVisual case final visual?) yield visual;
      }
    }
    yield* visualsIn(story);
  }

  /// Takes [visual] out of the text of [story], with the paragraph that held
  /// nothing else. False when it does not stand there.
  static bool removeFromText(List<WmlParagraph> story, WmlVisual visual) {
    for (final paragraph in story) {
      final at = paragraph.inlines.indexWhere(
        (inline) => inline is WmlRun && identical(inline.inlineVisual, visual),
      );
      if (at < 0) continue;
      paragraph.inlines.removeAt(at);
      if (paragraph.inlines.isEmpty &&
          paragraph.properties.storyPlace == null) {
        story.remove(paragraph);
      }
      return true;
    }
    return false;
  }

  static WmlParagraph _placeAt(List<WmlParagraph> story, int index) =>
      story[index].properties.storyPlace!.place;

  static List<WmlParagraph> _list(
    Map<WmlParagraph, List<WmlParagraph>> live,
    WmlParagraph place,
  ) => live[place] ??= [];

  static WmlTable _table(
    WmlTable model,
    Map<WmlParagraph, List<WmlParagraph>> live,
  ) => WmlTable(
    grid: model.grid,
    properties: model.properties,
    rows: [
      for (final row in model.rows)
        WmlClone.rowOf(
          row,
          cells: [
            for (final cell in row.cells)
              WmlClone.cellOf(cell, blocks: _cellBlocks(cell.blocks, live)),
          ],
        ),
    ],
  );

  static List<WmlBlock> _cellBlocks(
    List<WmlBlock> model,
    Map<WmlParagraph, List<WmlParagraph>> live,
  ) {
    final blocks = _blocks(model, live);
    if (WordTree.paragraphs(blocks).isEmpty &&
        WordTree.paragraphs(model).isNotEmpty) {
      blocks.add(WmlParagraph());
    }
    return blocks;
  }

  static List<WmlBlock> _blocks(
    List<WmlBlock> model,
    Map<WmlParagraph, List<WmlParagraph>> live,
  ) => [
    for (final block in model)
      ...switch (block) {
        WmlParagraph() => live[block] ?? const [],
        WmlTable() => [_table(block, live)],
        WmlContentControlBlock() => [
          WmlContentControlBlock(
            control: block.control,
            blocks: _blocks(block.blocks, live),
          ),
        ],
        WmlFrame() => [
          WmlClone.frame(block)..blocks = _blocks(block.blocks, live),
        ],
        _ => [block],
      },
  ];
}
