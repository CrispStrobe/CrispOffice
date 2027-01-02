part of 'word_layout.dart';

extension _WordPageNumberLayout on WordLayoutEngine {
  /// Gives all [pages] their numbers, now that it is known how many there are,
  /// and writes their headers and footers again where that changes them.
  void _numberPages(List<LaidOutPage> pages) {
    final sections = <int, int>{};
    for (final page in pages) {
      sections.update(page.sectionIndex, (n) => n + 1, ifAbsent: () => 1);
    }
    var number = 0;
    for (final page in pages) {
      final origin = page._origin;
      if (origin == null) continue;
      final own = WordPageNumbers.of(origin.section);
      number = origin.firstInSection ? own.start ?? number + 1 : number + 1;
      final (old, now) = (
        page._numbers,
        WordPageNumbers(
          number: number,
          pages: pages.length,
          section: page.sectionIndex + 1,
          sectionPages: sections[page.sectionIndex],
          format: own.format,
        ),
      );
      page._numbers = now;
      _renumber(page, origin, old, now);
    }
  }

  void _renumber(
    LaidOutPage page,
    _PageOrigin origin,
    WordPageNumbers old,
    WordPageNumbers now,
  ) {
    final (:section, :firstInSection) = (
      section: origin.section,
      firstInSection: origin.firstInSection,
    );
    final place = page.index + 1;
    bool changes(List<WmlParagraph> story) => story.any(
      (paragraph) =>
          paragraph.inlines.any(
            (run) =>
                run is WmlRun && (run.inlineVisual?.visual.hasFields ?? false),
          ) ||
          WordPageNumbers.isIn(paragraph) &&
              (paragraph.properties.fieldInstruction != null ||
                  paragraph.properties.pageNumberField ||
                  old.textOf(paragraph).text != now.textOf(paragraph).text),
    );
    final (header, footer) = (
      section.headerForPage(place, firstInSection: firstInSection),
      section.footerForPage(place, firstInSection: firstInSection),
    );
    final (from, to) = (
      origin.bodyFrames,
      origin.bodyFrames + origin.chromeFrames,
    );
    if (!changes(header) &&
        !changes(footer) &&
        !page.frames
            .getRange(from, to)
            .any((box) => box.visual?.hasFields ?? false)) {
      return;
    }
    final top = _chromeLines(
      section,
      place,
      now,
      header,
      isFooter: false,
      listed: section.headerVisualsForPage(
        place,
        firstInSection: firstInSection,
      ),
    );
    final bottom = _chromeLines(
      section,
      place,
      now,
      footer,
      isFooter: true,
      listed: section.footerVisualsForPage(
        place,
        firstInSection: firstInSection,
      ),
    );
    page.header
      ..clear()
      ..addAll(top.lines);
    page.footer
      ..clear()
      ..addAll(bottom.lines);
    final frames = [
      ...top.frames,
      ...bottom.frames,
      for (final footer in const [false, true])
        ..._chromeVisualFrames(
          section,
          place,
          now,
          firstInSection: firstInSection,
          isFooter: footer,
        ),
    ];
    page.frames.replaceRange(from, to, frames);
    origin.chromeFrames = frames.length;
  }
}
