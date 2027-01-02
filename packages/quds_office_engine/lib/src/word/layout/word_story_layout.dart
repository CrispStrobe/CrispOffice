part of 'word_layout.dart';

typedef _Chrome = ({List<LaidOutLine> lines, List<LaidOutBox> frames});

/// What was laid out of a header or footer with the texts it had then.
typedef _KeptChrome = ({String key, List<_ChromePart> parts});

/// The paragraphs of a header or footer that follow each other, or those of a
/// positioned frame, laid out from the top left corner on.
class _ChromePart {
  _ChromePart(this.frame);

  final _WordChromeFrame? frame;
  final blocks = <WmlBlock>[];

  /// The next paragraph of the text after a frame.
  WmlParagraph? anchor;
  List<LaidOutLine> lines = const [];
  List<LaidOutBox> frames = const [];
  double height = 0;
}

/// Headers and footers are laid out as the text of the pages is, each on its
/// own and as high as it needs to be.
extension _WordStoryLayout on WordLayoutEngine {
  _Chrome _chromeLines(
    WmlSection section,
    int pageNumber,
    WordPageNumbers numbers,
    List<WmlParagraph> story, {
    required bool isFooter,
    required List<WmlVisual> listed,
  }) {
    final lines = <LaidOutLine>[];
    final frames = <LaidOutBox>[];
    if (story.isEmpty) return (lines: lines, frames: frames);
    final parts = _chromeParts(section, pageNumber, numbers, story, listed);
    final indices = Map<WmlParagraph, int>.identity();
    for (final (index, paragraph) in story.indexed) {
      indices[paragraph] = index;
    }
    final text = parts.first;
    final top = isFooter
        ? section.pageSize.height - section.margins.footer - text.height
        : math.max(8.0, section.margins.header);
    for (final part in parts) {
      final frame = part.frame;
      final (x, y) = frame == null
          ? (section.margins.left, top)
          : (
              frame.horizontalBox(section, pageNumber).left,
              frame.y +
                  switch (frame.vertical) {
                    'page' => 0.0,
                    'margin' => section.margins.bodyTopInset,
                    _ => top + _anchorOf(part, text, isFooter: isFooter),
                  },
            );
      for (final line in part.lines) {
        lines.add(
          _noteLine(
            line,
            x,
            y,
            pageNumber - 1,
            line.sourceText,
            paragraphIndex: indices[line.sourceParagraph] ?? 0,
            isFooter: isFooter,
          ),
        );
      }
      for (final box in part.frames) {
        frames.add(
          _noteBox(box, x, y, double.negativeInfinity, double.infinity)
            .._withoutTable(),
        );
      }
    }
    // As they come in the story, wherever the frames are.
    final ordered = parts.length == 1
        ? lines
        : [
            for (final paragraph in indices.values)
              ...lines.where((line) => line.paragraphIndex == paragraph),
          ];
    return (lines: ordered, frames: frames);
  }

  /// Where the text goes on beside which a frame stands.
  static double _anchorOf(
    _ChromePart part,
    _ChromePart text, {
    required bool isFooter,
  }) {
    final anchor = part.anchor;
    if (anchor != null) {
      for (final line in text.lines) {
        if (identical(line.sourceParagraph, anchor)) return line.y;
      }
    }
    return isFooter ? -part.height : 0;
  }

  /// How high the text of [story] is, without its positioned frames.
  double _chromeHeight(
    WmlSection section,
    int pageNumber,
    List<WmlParagraph> story,
    List<WmlVisual> listed,
  ) => story.isEmpty
      ? 0
      : _chromeParts(
          section,
          pageNumber,
          WordPageNumbers(number: pageNumber, pages: pageNumber),
          story,
          listed,
        ).first.height;

  /// The parts of [story]. The first is what stands in no frame.
  List<_ChromePart> _chromeParts(
    WmlSection section,
    int pageNumber,
    WordPageNumbers numbers,
    List<WmlParagraph> story,
    List<WmlVisual> listed,
  ) {
    final shown = Map<WmlParagraph, _ShownParagraph>.identity();
    for (final paragraph in story) {
      final now = _withoutListed(
        paragraph,
        _shownWith(paragraph, pageNumber, numbers),
        listed,
      );
      if (now != null) shown[paragraph] = now;
    }
    final key = [
      section.contentWidth,
      for (final now in shown.values) now.paragraph.text,
      if (_visualsOf(story).any((visual) => visual.hasFields)) ...[
        numbers.number,
        numbers.pages,
        numbers.sectionPages,
      ],
      // Inner and outer edges.
      if (story.any(
        (p) => p.properties.sourcePropertiesXml?.contains('framePr') ?? false,
      ))
        pageNumber.isEven,
    ].join('\u0000');
    final kept = _chromeStories[story];
    if (kept != null && kept.key == key) return kept.parts;
    final parts = _chromePartsOf(story, pageNumber);
    for (final part in parts) {
      _shapeChrome(part, section, pageNumber, shown, numbers);
    }
    _chromeStories[story] = (key: key, parts: parts);
    return parts;
  }

  static Iterable<OfficeVisual> _visualsOf(List<WmlParagraph> story) => [
    for (final paragraph in story)
      for (final run in paragraph.inlines.whereType<WmlRun>())
        if (run.inlineVisual case final inline?) inline.visual,
    for (final inline in WordStory.visualsIn(story)) inline.visual,
  ];

  List<_ChromePart> _chromePartsOf(List<WmlParagraph> story, int pageNumber) {
    final text = _ChromePart(null);
    final parts = [text];
    var open = 0;
    var current = text;
    final fieldResults = <bool>[];
    for (final block in WordStory.blocks(story)) {
      final frame = block is WmlParagraph
          ? _WordChromeFrame.read(block.properties.sourcePropertiesXml)
          : null;
      if (block is WmlParagraph) {
        for (final boundary in block.inlines.whereType<WmlFieldBoundary>()) {
          switch (boundary.kind) {
            case WmlFieldBoundaryKind.begin:
              fieldResults.add(false);
            case WmlFieldBoundaryKind.separate:
              if (fieldResults.isNotEmpty) fieldResults.last = true;
            case WmlFieldBoundaryKind.end:
              if (fieldResults.isNotEmpty) fieldResults.removeLast();
            case WmlFieldBoundaryKind.instruction:
              break;
          }
        }
      }
      if (frame == null) {
        current = text;
        if (block is WmlParagraph) {
          for (; open < parts.length; open++) {
            if (open > 0) parts[open].anchor = block;
          }
        }
      } else if (current.frame?.key != frame.key) {
        parts.add(current = _ChromePart(frame));
      }
      // A field instruction can span native paragraphs. Its code-only
      // prefix does not create an empty line in the positioned result.
      if (frame != null &&
          fieldResults.contains(false) &&
          (block as WmlParagraph).text.trim().isEmpty) {
        continue;
      }
      current.blocks.add(block);
    }
    return parts;
  }

  /// [paragraph] with the numbers of a page in its fields, and for each
  /// character, and the end, its place in the source. Null if it has none.
  _ShownParagraph? _shownWith(
    WmlParagraph paragraph,
    int pageNumber,
    WordPageNumbers numbers,
  ) {
    final document = _layoutDoc;
    final props = paragraph.properties;
    if (document != null &&
        (props.pageNumberField || props.fieldInstruction != null)) {
      final text = WordFields.chromeText(
        paragraph,
        document: document,
        pageNumber: pageNumber,
        pageCount: numbers.pages,
        numbers: numbers,
      );
      if (text.isNotEmpty) {
        return (
          paragraph: WmlParagraph(
            properties: props,
            inlines: [
              WmlRun(text: text, properties: WmlRunEdit.propsAt(paragraph, 0)),
            ],
          ),
          offsets: List<int?>.filled(text.length + 1, null),
        );
      }
    }
    return WordPageNumbers.isIn(paragraph) ? numbers.shownIn(paragraph) : null;
  }

  /// [shown], or the [paragraph] itself, without the pictures that are also in
  /// the list of the story: they stand where that has them, and only there.
  static _ShownParagraph? _withoutListed(
    WmlParagraph paragraph,
    _ShownParagraph? shown,
    List<WmlVisual> listed,
  ) {
    bool isListed(WmlInline inline) =>
        inline is WmlRun &&
        listed.any((visual) => identical(visual, inline.inlineVisual));
    final inlines = (shown?.paragraph ?? paragraph).inlines;
    if (listed.isEmpty || !inlines.any(isListed)) return shown;
    final offsets = <int?>[];
    var at = 0;
    for (final inline in inlines.whereType<WmlRun>()) {
      for (var i = 0; i < inline.text.length; i++, at++) {
        if (isListed(inline)) continue;
        offsets.add(shown == null ? at : shown.offsets[at]);
      }
    }
    offsets.add(shown == null ? at : shown.offsets[at]);
    return (
      paragraph: WmlParagraph(
        properties: paragraph.properties,
        inlines: [
          for (final inline in inlines)
            if (!isListed(inline)) inline,
        ],
      ),
      offsets: offsets,
    );
  }

  void _shapeChrome(
    _ChromePart part,
    WmlSection section,
    int pageNumber,
    Map<WmlParagraph, _ShownParagraph> shown,
    WordPageNumbers numbers,
  ) {
    if (part.blocks.isEmpty) return;
    final frame = part.frame;
    final width =
        frame?.horizontalBox(section, pageNumber).width ?? section.contentWidth;
    final alignment = frame?.width == null
        ? frame?.alignmentForPage(pageNumber)
        : null;
    final sources = Map<WmlParagraph, WmlParagraph>.identity();
    WmlParagraph display(WmlParagraph source) {
      var paragraph = shown[source]?.paragraph ?? source;
      var props = paragraph.properties;
      // Headers made here have parts to the left, in the middle and to the
      // right without tab stops for them.
      final bare =
          props.tabs.isEmpty &&
          props.sourcePropertiesXml == null &&
          paragraph.text.contains('\t');
      if (bare || alignment != null) {
        props = props.copy()
          ..tabs = bare
              ? [
                  WmlTabStop(
                    position: width / 2,
                    alignment: WmlTabAlignment.center,
                  ),
                  WmlTabStop(position: width, alignment: WmlTabAlignment.right),
                ]
              : props.tabs
          ..justification = alignment ?? props.justification;
        paragraph = WmlParagraph(properties: props, inlines: paragraph.inlines);
      }
      sources[paragraph] = source;
      return paragraph;
    }

    List<WmlBlock> displayed(List<WmlBlock> blocks) => [
      for (final block in blocks)
        switch (block) {
          WmlParagraph() => display(block),
          WmlTable() => WmlTable(
            grid: block.grid,
            properties: block.properties,
            rows: [
              for (final row in block.rows)
                WmlClone.rowOf(
                  row,
                  cells: [
                    for (final cell in row.cells)
                      WmlClone.cellOf(cell, blocks: displayed(cell.blocks)),
                  ],
                ),
            ],
          ),
          WmlContentControlBlock() => WmlContentControlBlock(
            control: block.control,
            blocks: displayed(block.blocks),
          ),
          WmlFrame() => WmlClone.frame(block)..blocks = displayed(block.blocks),
          _ => block,
        },
    ];

    final document = _layoutDoc;
    final story = WmlDocument(
      proofingLanguage: document?.proofingLanguage,
      autoHyphenation: document?.autoHyphenation ?? false,
      defaultTabStop: document?.defaultTabStop,
      compatibilityMode: document?.compatibilityMode ?? 15,
      sourceNoSpaceRaiseLower: document?.sourceNoSpaceRaiseLower ?? false,
      sections: [
        WmlSection(
          blocks: displayed(part.blocks),
          pageSize: WmlPageSize(width: width, height: 10000000),
          margins: const WmlPageMargins(
            top: 0,
            bottom: 0,
            left: 0,
            right: 0,
            header: 0,
            footer: 0,
          ),
        ),
      ],
    );
    final engine = WordLayoutEngine(
      font: font,
      fonts: fonts,
      measure: measure,
      measureRun: measureRun,
      measureFont: measureFont,
      fallbackWidthFactor: fallbackWidthFactor,
      fitsNarrowPages: fitsNarrowPages,
    ).._containedPhysicalSection = section;
    final page = engine._layoutTransient(story).pages.firstOrNull;
    if (page == null) return;
    part
      ..lines = [
        for (final line in page.lines)
          _noteLine(
            line,
            0,
            0,
            0,
            line.sourceText ?? line.sourceParagraph?.text,
            sourceParagraph: sources[line.sourceParagraph],
            proofingOffsets: shown[sources[line.sourceParagraph]]?.offsets,
            reuseGlyphs: true,
          ),
      ]
      ..frames = [
        for (final box in page.frames)
          box..visual = box.visual?.withFields(numbers.valueOf),
      ];
    for (final line in part.lines) {
      part.height = math.max(part.height, line.y + line.height);
    }
    for (final box in part.frames) {
      part.height = math.max(part.height, box.y + box.height);
    }
    if (part.blocks.last case WmlParagraph(:final properties)) {
      part.height += properties.spacingAfter;
    }
  }
}

typedef _ShownParagraph = ({WmlParagraph paragraph, List<int?> offsets});
