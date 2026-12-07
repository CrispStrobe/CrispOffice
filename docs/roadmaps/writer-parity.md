# Documents Editor parity with Writer and ONLYOFFICE

Baseline reviewed 29 November 2026 against local CrispOffice, [LibreOffice
Writer Help](https://help.libreoffice.org/latest/en-US/text/swriter/main0000.html)
and the [ONLYOFFICE Document Editor guide](https://helpcenter.onlyoffice.com/docs/userguides/document-editor).
The target is equivalent document workflows, including operations where the two
suites differ. Equivalent results can use CrispOffice's existing UI. Each
backlog group includes both missing features and existing features whose
supported scope needs to be measured. Update the corresponding row when an
implementation and its evidence land.

## Existing plans and baseline

- [Roadmap](../ROADMAP.md) and [November roadmap archive](../roadmap-details-2026-11.md)
  cover layout, PDF, fields, numbering, styles and platform work already delivered
  in earlier waves. Those waves describe subsets of the corresponding features.
- [Standards coverage](../STANDARDS.md) records engine capabilities such as
  sections, tables, notes, comments, fields and mail merge. Engine capability
  still needs a reachable workflow and save/reopen acceptance in the editor.
- [Remaining format work](../office-remaining-gaps.md) tracks bounded ODT
  authoring and picture fidelity. Standalone Studio can edit imported ODT,
  saves the active document as DOCX and offers a separate Zotero-compatible
  ODT export. Native ODT save back to the source remains open.
  [Zotero parity](zotero/word-processor-parity.md),
  [VBA parity](../VBA_PARITY_ROADMAP.md), [proofing](../PROOFING.md) and
  [typing performance](typing-autocorrect-performance.md) retain their detailed
  worklists.
- Build 55 added the Insert > Table picker, detailed table and cell dialogs,
  row/column distribution and basic cell splitting. DOCX can retain native
  rotated text and decorative borders beyond the current editor coverage.
  Fit-to-cell authoring and rendering are covered under T3 below.
- The Documents ribbon exposes table of figures, index terms, compare and
  mail-merge preview workflows. Those entries provide a starting point for the
  detailed capability checks in R1, R2 and D2.

## Delivery order

| Group | Baseline and remaining work | Acceptance fixture |
| --- | --- | --- |
| T1 Table operations | Conversion, table and cell splitting, table joining, and stable row sorting are implemented for the cases below. Inserted and deleted rows and columns preserve omitted edges. Cell Layout formats rectangular selections. Copy, cut and paste use the logical cell grid. HTML clipboard interchange carries formatted cells across apps. Keyboard navigation reaches nested cells and keeps row insertion in the active table. | Mixed-format cells, empty cells, uneven rows, reverse selections and undo/redo |
| T2 Table pagination | Leading header rows, ODT row keep-together exchange and whole-table keep-together are implemented. Wrapped rows can continue through the remaining space and keep their merged cell owners. Table rows flow through the columns on a page. Refine nested continuations and native multi-column exchange. Rectangular selection, clipboard, and cell formatting work across pages. Native DOCX row links and ODT table properties carry keep-together between editors. | Multipage invoice with several headers, wrapped rows, a tall row and a vertical merge |
| T3 Table appearance and data | DOCX fit-to-cell, conditional style controls, live shading and text updates, accessibility metadata, and DOCX/ODT relative widths are implemented. ODT retains exact and minimum row heights. Add cell text orientation, table-style authoring, theme and border cascade, spacing between cells, wrapping around floating tables, remaining size rules, and advanced formulas | DOCX and ODT with style overrides, RTL, precision and cross-page PDF output |
| L1 Paragraph and character authoring | Audit style management and shortcuts, native list templates and restarts, outline lists, indentation and tabs, text columns, drop caps, borders, spacing, hyphenation and widow/orphan controls, typography and direct-format clearing. Manual line breaks retain their paragraph and edit position through clipboard and native exchange | Mixed language thesis, pasted lists and styles, tabbed content, printer output |
| L2 Page and section layout | Audit page styles and section breaks, mirrored margins/gutters, page and line numbering, first/odd/even headers and footers, columns, backgrounds/watermarks, frames, continuous sections, master documents/subdocuments | Odd/even book with cover, landscape annex, continuous section, mixed page numbering |
| L3 Objects and media | Inline pictures follow paragraph alignment. Square, Tight and Through offer side selection. Tight and Through trace the cropped bitmap and support manual point editing. Cropped, rotated and flipped contours follow the picture in layout and exported PDF files. The PDF editor and print preview preserve image rotation, reflection and skew. DOCX preserves the outline and, for CrispOffice-traced outlines, an optional image mask for recropping after reopen. Audit full anchoring, drawing and shapes, charts, text boxes, equations, embedded objects, SVG/vector, SmartArt and video behavior. | Gallery of inline and floating objects with overlaps, captions and accessibility labels. Include manual and traced concave outlines, asymmetric crop, rotation, custom text distances and left/right wrapping. |
| R1 References and long documents | Audit navigator and outline editing, bookmarks and cross-references, fields and field update controls, captions, contents and figures/tables lists, alphabetical and custom indexes, bibliography, note placement/numbering and endnote separators | Dissertation with chapter reorder, updated refs, separate bibliographies and notes |
| R2 Review and protection | Audit revisions including table/move/format changes, author display and filters, comment replies and resolution, compare/combine, document/section protections, read-only and signed files, redaction and personal metadata removal | Independent author versions, overlapping revisions, protected ranges and resolved comments |
| D1 Styles, templates and exchange | Audit style organizer/import, reusable templates and text snippets, fonts/themes, DOCX and native ODT edit/save, legacy DOC/RTF import, flat ODF and supported text/HTML paths, PDF tagged export and print options | Open-edit-save-reopen in both suites and measure structure, page layout and accessibility |
| D2 Forms and mail merge | Audit document properties, checkboxes/dropdowns/date/text controls, fill-only mode, ODT form controls and PDF forms, data sources, field rules and preview, labels/envelopes and serial output | Form with protected controls and personalized letters from CSV with empty rows and conditional fields |
| E1 Editing, navigation and language | Audit macOS shortcuts, find/replace with regex and formatting, navigator, word statistics, multilingual spell/grammar, dictionaries, thesaurus and autocorrect, RTL/complex scripts and vertical writing | German/English/Arabic editing with keyboard-only navigation, IME, spelling and paste |
| E2 Platform experience | Audit screen reader operation, keyboard/focus handling, accessibility checker, high contrast, large document scrolling/typing/paste/save, multiwindow, file recovery and autosave across supported hosts | VoiceOver, keyboard and pointer runs, 100+ page documents, injected save failure and recovery |
| C1 Shared editing and extensibility | ONLYOFFICE-style co-editing, presence, sharing permissions, version history and conflict recovery require a host service. Writer macro/extensions and ONLYOFFICE plugins/macros require their own compatibility surfaces and permissions. Link implementation decisions to the host and VBA worklists | Two independently running clients, offline conflict and reconnect, extension permission and file compatibility |

Table reference workflows are documented in [Writer Table Properties](https://help.libreoffice.org/latest/en-US/text/swriter/01/05090000.html),
[Writer table conversion](https://help.libreoffice.org/latest/en-US/text/swriter/01/06090000.html)
and [ONLYOFFICE tables](https://helpcenter.onlyoffice.com/docs/userguides/document-editor/operations-on-objects/insert-tables).

## Verification and progress

For each item, cover model and edge cases with unit tests, public editing paths
and undo/redo with editor integration tests, and persistence with save/reopen.
Use a signed macOS build for live desktop behaviors such as native focus,
scrolling and file dialogs. Use installed LibreOffice and ONLYOFFICE when
available to validate edited fixtures and PDF layout independently. Record app
versions and tested formats with the relevant item. Preserve unsupported
native document structures when they can be retained safely and identify
downgrades explicitly.

### E2 File commands on desktop and touch

- The desktop File menus and the File ribbon use the same commands and
  availability rules. On touch layouts, File opens, saves, saves under a new
  name, shares, prints, exports, and closes the active file. PDF-specific
  properties and page organization stay available from File.
- Share uses a copy of the active revision. Sharing preserves the document's
  existing path and unsaved state. Linux offers a save dialog for the copy.
- Report Studio keeps Print in File and supports the keyboard shortcut.
  Its File menu also shares the active report package.

### L1 manual line breaks

- Writer uses one editable newline for Shift+Enter, pasted HTML and RTF
  line breaks, and imported DOCX and ODT line breaks. Leading, repeated and
  trailing breaks retain their empty lines and caret positions in body
  paragraphs and table cells. HTML table clipboard export writes explicit
  line breaks and keeps the surrounding run formatting.
- Editor tests exercise Shift+Enter, ordinary Enter, Backspace, undo, redo
  and clicking between consecutive breaks. Engine tests cover DOCX and ODT
  save and reopen and existing page and column break behavior.
- LibreOffice Writer 26.8.2.2 rendered the DOCX and ODT fixtures on one page
  with the same line order as CrispOffice PDF export. The gap across an
  empty line measured 29.0 pt in LibreOffice and 29.1 pt in CrispOffice,
  in both the body and the table cell.

### L2 standalone page breaks

- A standalone DOCX manual page break ends its page even when the paragraph's
  Page break before setting already moved it to an empty page. Bookmark
  boundaries and empty formatting runs preserve their DOCX source and add no
  blank layout line.
- An actual empty paragraph on a blank page keeps its caret position. The
  widget test clicks that page and checks the exact source paragraph. The
  engine regressions cover native DOCX save and reopen cycles.
- Six fixtures had the same PDF page count and text on each page in
  LibreOffice Writer 26.8.2.2 and CrispOffice after DOCX save and reopen.
  The set included consecutive breaks, a trailing break, and a manual break
  combined with Page break before.
- A manual DOCX page break within a body paragraph splits the layout at its
  authored UTF-16 offset. The continuation retains the paragraph identity,
  direction, run formatting, inline pictures, and footnote references.
  Clicking the continuation reaches the correct insertion offset. The
  widget test verifies typing there, DOCX save and reopen, and undo.
- Nine inline-break fixtures matched LibreOffice Writer 26.8.2.2 for PDF
  page count and text on each page. In the tenth fixture, a soft line break
  follows the page break immediately. CrispOffice honors both breaks and
  LibreOffice places both text runs on one page.
- Imported `w:splitPgBreakAndParaMark` moves the paragraph mark after a
  trailing manual break. The mark keeps its font, source paragraph and caret
  offset on the following page. Three DOCX save and reopen cycles preserve
  the native settings XML, including explicit disabled values and extension
  elements. Pointer hit-testing and keyboard context use the mark's new
  location.
- Twelve DOCX fixtures matched LibreOffice Writer 26.8.2.2 for PDF page count
  and text on each page. The enabled setting adds one line before following
  text and keeps a final blank page after a terminal break. A manual break
  with text on both sides remains independent of the setting.
  [WordprocessingML break behavior](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.break?view=openxml-3.0.1)
  [Trailing paragraph mark compatibility](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.splitpagebreakandparagraphmark?view=openxml-3.0.1)

### T1 conversion

- **Implemented**. Insert > Table converts a selection within consecutive body
  paragraphs into a table. Layout and the cell context menu convert a
  rectangular body table with one paragraph per cell into text. Both operations
  support tabs, commas, semicolons, paragraph breaks and a custom separator.
  They retain character formatting and empty cells and have one undo step.
- Remaining conversion cases include multiple paragraphs per cell, nested or
  merged tables, and protected, tracked, or annotated document structures.
  For delimited table-to-text conversion, each new paragraph uses the original
  first cell's paragraph formatting.
- Verified with 27 engine tests and 11 editor tests. LibreOffice Writer
  26.8.2.2 opened both exported DOCX files and preserved the table grid and
  values in one file and native tab-separated paragraphs in the other. It
  preserved the bold test run in both. A live Studio integration test on
  macOS 26.2 exercised both Documents ribbon conversion commands and Enter
  to apply.

Run engine tests from `packages/quds_office_engine` with
`dart test test/word_table_conversion_test.dart`. The editor tests can also
emit the DOCX fixtures for the LibreOffice check. Run the following commands
from the repository root.

```bash
fixture_dir="$(mktemp -d)"
(cd packages/quds_office_editor &&
  CRISP_WRITER_CONVERSION_FIXTURE="$fixture_dir/conversion" \
    flutter test test/word_table_layout_dialog_test.dart)
python3 tool/office-validation/test_writer_table_conversion_live.py \
  --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice \
  "$fixture_dir/conversion"
(cd packages/quds_office_editor/example &&
  flutter test -d macos integration_test/word_table_conversion_test.dart)
```

### T2 repeating table headers

- **Implemented**. Set **Repeating header rows** in Table Layout to select
  how many leading rows repeat. The header copies in the editor and PDF use
  the original rows. An edit from a copy updates the source, and vertically
  navigating through the body skips the copies.
- DOCX uses `w:tblHeader` and ODT uses `table:table-header-rows`.
  A page that needs all its room for a body row omits the repeat. A vertical
  merge crossing the boundary between the header and body keeps its layout
  and suppresses repetition for the table. Merges fully inside the header
  repeat with their borders.
  [DOCX header row](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.tableheader)
  · [ODF header rows, section 9.1.7](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html)
- LibreOffice Writer 26.8.2.2 repeated both header rows and kept all nine
  source items in order when rendering both saved formats. The CrispOffice
  PDF and the LibreOffice ODT rendered in five pages. LibreOffice rendered
  the DOCX in nine pages.
- 54 engine tests and 12 editor tests passed. The editor test exercised
  Enter to apply, editing a copy, arrow navigation across the page boundary,
  undo and redo, and DOCX reopen.
- Generate the fixtures from the repository root, then run the installed
  LibreOffice Writer check on the DOCX and ODT. The same check reads the
  CrispOffice PDF.

```bash
fixture_dir="$(mktemp -d)"
(cd packages/quds_office_engine &&
  CRISP_WRITER_HEADER_FIXTURE="$fixture_dir/invoice" \
    dart test test/word_repeated_table_headers_test.dart)
python3 tool/office-validation/test_writer_table_headers_live.py \
  --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice \
  "$fixture_dir/invoice"
(cd packages/quds_office_editor &&
  flutter test test/word_table_layout_dialog_test.dart)
```

### T2 keeping a whole table together

- **Table Layout → Keep table together** moves a table into the next
  column or page when the whole table fits there. Oversized tables paginate
  with their existing row break and header repeat settings. Footnotes use
  the space below a kept table and can continue onto the next page.
- ODT saves the native `style:may-break-between-rows` option. DOCX links
  paragraphs in all rows before the last with `w:keepNext` and writes
  `w:cantSplit` for the rows. A CrispOffice reopen restores the authored
  paragraph and row values separately from the table setting.
  [LibreOffice table text flow](https://help.libreoffice.org/latest/en-GB/text/swriter/01/05090300.html)
  · [Word keep with next](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.keepnext?view=openxml-3.0.1)
- Word for Mac 16.111.1 kept the DOCX invoice together and split the control
  invoice as expected. Word retained the native settings on resave and
  dropped the CrispOffice annotations. CrispOffice recognizes a complete
  row link that ends inside the table, and Table Layout can clear its
  paragraph links in one undoable edit while retaining native row settings.
  ODT export carries a recognized link as a whole-table setting.
- A LibreOffice PDF comparison confirmed that the kept ODT invoice moves all
  three rows to page two, while the split version starts on page one and
  repeats its header on page two. Set `CRISP_WRITER_KEEP_TABLE_FIXTURE` to an
  absolute output prefix when running `test/word_table_keep_together_test.dart`.
  Pass the same prefix to
  `tool/office-validation/test_writer_table_structure_live.py --keep-table`.
  Pass PDF exports from Word with `--word-keep-pdfs KEPT SPLIT` to check the
  DOCX pagination too. A Word-resaved kept DOCX can be supplied to the engine
  test using `CRISP_WRITER_WORD_RESAVED_FIXTURE`.

### T2 splitting wrapped rows in the remaining page space

- A splittable row uses the current page even when its first paragraph
  would fit intact on a fresh page. The engine shapes the row once, moves
  complete lines to the continuation, and considers widow control and Keep
  lines together. A row marked to stay intact moves as a unit when it fits.
- Continued rows start below the active running header, including an
  alternate even-page header. A covered merge fragment keeps the source
  owner, and a late footnote starts on the page with its reference.
- The CrispOffice PDF and both LibreOffice imports split the seven-word
  fixture after the third word. Word for Mac 16.111.1 split it after the
  sixth word with two words on most lines. Both external writers kept the
  control row intact and repeated the table header.
- Set `CRISP_WRITER_REMAINING_ROW_FIXTURE` to an absolute output prefix
  when running `test/word_table_remaining_page_split_test.dart`. The
  check at `tool/office-validation/test_writer_table_structure_live.py --remaining-row`
  verifies the row sequence and page placement. Pass Word PDFs with
  `--word-row-pdfs SPLIT KEPT` to check the native exports too.

### T2 table rows across text columns

- Rows use the next text column before advancing the page. Repeated headings
  move with the table and following text stays in the last column reached.
  Vertical-merge fragments retain one source cell and distinct geometry in
  each column. A late footnote moves with its line when either column uses
  the space needed for the note.
- Engine regressions cover DOCX save and reopen, repeated headings, merged
  geometry, and footnote placement. A widget test clicks the continued table,
  edits the source cell and undoes the change.
- The unmerged control retained all seven lines on one page in CrispOffice
  and in LibreOffice Writer 26.8.2.2. Both engines split the DOCX control
  after line three. LibreOffice split the ODT control after line two.
  LibreOffice clipped overflow in the vertical-merge fixture in both formats.
  The ODT and DOCX copies reopen in CrispOffice with all seven lines and
  each merged-cell fragment in its intended column.
- Set `CRISP_WRITER_COLUMN_ROW_FIXTURE` to an absolute output prefix for
  `test/word_table_remaining_page_split_test.dart`. Check the generated PDF
  positions with `tool/office-validation/test_writer_table_structure_live.py --column-row`.

### D1 equal-width ODT section columns

- Writer opens plain body sections with equal text columns and a uniform
  gap. This includes LibreOffice's explicit relative widths and per-column
  indents when they resolve to equal widths on the source page. Full-width
  blocks before and after the region retain their order and use continuous
  section transitions. Saving as DOCX and re-exporting ODT retain the
  supported column geometry and paragraph column breaks.
- Landscape exports declare their orientation. An empty background-image
  reset from LibreOffice preserves the table cell's solid fill on import.
  Protected, hidden, linked and nested column sections remain outside
  this import path. Plain text sections can balance at the end of the
  section within the scope described below.
  [ODF 1.3 column geometry](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html#element-style_column)
- LibreOffice Writer 26.8.2.2 resaved the two-column invoice as ODT, and
  CrispOffice reopened all seven lines on one page. To repeat, generate
  the control above, resave it as ODT in a separate directory, and pass
  the result as `CRISP_WRITER_COLUMNS_RESAVED` when running
  `test/odt_section_column_import_test.dart`. The editor regression opens an
  ODT through the normal loader, edits a cell in the second column, then
  verifies undo and DOCX save and reopen.

### L2 ODT column rules

- Solid, dotted, dashed and dot-dashed rules in ODT text sections retain
  their color, width, height percentage and vertical alignment through ODT
  save and reopen. The editor and PDF export use the same layout geometry.
  A continuous section's rule stops above the following full-width content.
- DOCX carries the standard separator switch. The ODT-specific styling
  needs ODT to survive a round trip. A balanced text section draws its
  rule over the balanced text region.
  [ODF 1.3 column separator](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html#element-style_column-sep)
- LibreOffice Writer 26.8.2.2 resaved a centered red rule and CrispOffice
  recovered its geometry and color. The two PDF exports agreed within
  0.5 pt for the visible rule bounds and all six paragraph positions.
  Set `CRISP_WRITER_COLUMN_RULE_FIXTURE` to an absolute output prefix for
  `test/odt_column_separator_test.dart`. Run
  `tool/office-validation/test_writer_column_separator_live.py` with that prefix
  to compare the exports.
- Add `--patterns` to verify the dotted, dashed and dot-dashed fixtures.
  CrispOffice and LibreOffice Writer produced 120 dots and 18 dashes in the
  respective dotted and dashed fixtures, and LibreOffice retained both
  patterns on ODT resave. LibreOffice 26.8.2.2 rendered and resaved the
  dot-dashed rule as solid. CrispOffice kept the alternating pattern.
  To replay the dotted and dashed reopens, put the LibreOffice-resaved
  `rule-dotted.odt` and `rule-dashed.odt` in the directory named by
  `CRISP_WRITER_COLUMN_PATTERN_RESAVED` when running the engine test.

### L2 ODT page-style columns

- Equal-width columns and their separator stay in the page layout on ODT
  export. The rule uses the available page body on each page. A text-section
  rule continues to use its own region height. The reader accepts uniform
  gaps computed from explicit column widths and indents.
- LibreOffice Writer 26.8.2.2 resaved the two-page ODT with explicit widths
  and indents. CrispOffice reopened it, kept the page and column breaks,
  and retained the patterned rule. The two PDF exports agreed within
  0.5 pt for the text positions and rule bounds on both pages.
- Generate the document with `CRISP_WRITER_PAGE_COLUMN_FIXTURE` when running
  `test/odt_page_columns_test.dart`. Compare the PDF exports with
  `tool/office-validation/test_writer_column_separator_live.py --page-style`.
  Pass the LibreOffice-resaved file as `CRISP_WRITER_PAGE_COLUMN_RESAVED`
  to repeat the import check. Distinct active page layouts and nested
  text columns inside page columns remain outside this import path.
  [ODF 1.3 page-layout properties](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html#element-style_page-layout-properties)

### L2 unequal text columns

- Writer retains individual column widths and gutters in ODT page styles,
  plain ODT text sections, and standard DOCX sections. Paragraphs rewrap
  at the width of each column they enter. The ruler tracks the active
  column, and separators sit in the center of their actual gutters.
- Paper and margin changes retain the column proportions. Changing the
  column count or spacing switches to uniform columns, with undo restoring
  the imported widths. Continued tables use a grid sized to fit the
  narrowest column. ODT text sections use their authored widths when
  rewrapping the balanced final page.
- LibreOffice Writer 26.8.2.2 placed all three columns within 0.5 pt of
  CrispOffice in both formats. CrispOffice also reopened the
  LibreOffice-resaved ODT with the same widths and gutters.
  Generate ODT, DOCX and PDF fixtures using
  `CRISP_WRITER_UNEQUAL_COLUMN_FIXTURE` with
  `test/odt_unequal_columns_test.dart`. Compare the position of each column
  with LibreOffice using
  `tool/office-validation/test_writer_column_separator_live.py --unequal-columns`.
  Pass a LibreOffice-resaved ODT as `CRISP_WRITER_UNEQUAL_COLUMN_RESAVED`
  to exercise native reimport.
  [ODF 1.3 column geometry](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html#element-style_column)

### L2 custom column widths in Page Layout

- Open **Layout → Columns → More Columns** and disable **Equal column
  widths** to set each width and following gap. The last column fills the remaining text area.
  The preview reflects the draft. Apply validates the complete layout and
  records one undo step. Switching measurements retains precise values,
  and changing paper or margins alone preserves imported proportions.
- The dialog offers up to 16 new columns and retains higher counts
  supported by the DOCX reader. The ODT reader accepts up to 16 columns.
- Studio widget tests exercise keyboard Apply, invalid drafts, unit
  changes, undo and redo, and an ODT and DOCX round trip. Set
  `CRISP_WRITER_COLUMN_DIALOG_FIXTURE` to an absolute output prefix for
  `test/studio_page_layout_dialog_test.dart`. The authored layout's text
  positions agree within 0.5 pt in CrispOffice and LibreOffice using
  `tool/office-validation/test_writer_column_separator_live.py --unequal-columns`.

### L2 widow and orphan control across unequal columns

- **Paragraph → Pagination** controls whether a text paragraph can leave a
  single opening or closing line at a page or column break. Writer measures
  the next column at its own width and can move more than one line if a
  wider column would otherwise combine them into a single line. If two-line
  groups cannot fit, text continues at the natural break.
- The setting round-trips through the DOCX widow switch and through ODT
  with symmetric one-line or two-line minima. Independent ODT counts
  remain open. Adaptive pagination around footnotes, floating wraps,
  inline images, drop caps and authored page breaks retains its existing
  behavior.
  [ODF 1.3 paragraph widow control](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html#property-fo_widows)
- Engine tests exercise wider and narrower destination columns, page
  boundaries, CRLF and final blank lines. A Studio test verifies that
  changing the control repaginates and Undo restores the previous breaks.
  Set `CRISP_WRITER_COLUMN_WIDOW_FIXTURE` to an absolute output prefix for
  `test/odt_unequal_columns_test.dart`. Compare the enabled and disabled
  exports with `tool/office-validation/test_writer_column_separator_live.py --widow-control`.

### L2 ODT text-section column balancing

- Writer reads and writes the ODT balancing preference for a text section.
  For plain text, the last page reflows across the authored column widths
  while retaining paragraph order and line-keeping constraints. Earlier
  pages stay filled in order. A continuous section begins below the full
  height of the balanced region.
- A final page that starts mid-paragraph resumes at the original line or
  UTF-16 break. Continued text retains its source formatting and bidi
  context. The first-line indent, paragraph spacing, and list marker
  apply at the paragraph's actual start.
- **Paragraph → Pagination → Keep with next paragraph** keeps a heading
  or a linked chain with the opening lines of the following paragraph.
  The setting survives ODT and DOCX exchange. Balancing measures the
  chain at the destination width and keeps linked paragraphs together
  when enough space is available. The LibreOffice fixture sets two-line
  widow and orphan minima explicitly. Implicit minima can produce a
  different break between the two editors.
  [ODF 1.3 keep-with-next](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html#property-fo_keep-with-next)
- A table marked **Keep table together** moves as a unit during balancing
  when it fits in one column and its cells contain plain paragraphs.
  Row order, cell geometry, and the surrounding text are retained. The
  kept-table fixture matches LibreOffice's column and row positions
  within 0.51 pt, including a half-point vertical difference at the border.
- Splittable tables with plain paragraph cells can break between rows
  on the balanced page. Header rows repeat in each occupied column.
  The trial reuses row heights and moves wrapped rows as units.
  The five-row table fixture matches LibreOffice's row and repeated
  header placement within 0.51 pt.
- Splittable tables with vertical merges can also balance. Each set of
  rows joined by a merge stays in one column, including overlapping merges.
  The regression tests check the merged cell's geometry, formatting, and
  editable text. In a fixture where both editors break after the complete
  merge group, LibreOffice matches the cell and repeated-header text
  positions within 0.51 pt. LibreOffice can also split through an overlapping
  merge where CrispOffice keeps the group intact. Matching that split remains
  open.
- Rows containing nested tables with plain paragraphs can move as a unit
  during balancing. The parent and child tables retain their geometry and
  editable text after ODT reopen. The LibreOffice fixture breaks in the same
  place and repeats the same header. Text positions match within 2.51 pt,
  including the accumulated border spacing in LibreOffice. Layout skips
  scratch measurement of nested content when the row cannot split.
- A splittable table can balance on the final page when that page starts
  at a complete row boundary between merge groups. Earlier pages retain
  their layout. The remaining rows retain their source positions and keep
  each merge together. Repeated headers retain their merged cells and
  editable text. Tests also cover fixed-height and auto-height rows and
  tables without a header. The two-page LibreOffice fixtures match row
  and repeated-header text positions within 0.51 pt, or within 1.01 pt
  when the header itself contains a vertical merge.
- When the last page starts within a row and the remainder fits in its
  first column, balancing retains that fragment and distributes the
  complete rows or paragraphs that follow. The fragment keeps its source
  text and cell geometry. Tests cover repeated headers and a fragment
  that ends the table. The two-page LibreOffice fixture matches column
  breaks and text positions within 1.01 pt. For two standard equal-width
  columns, a second trial can use the preceding row or merge-group boundary
  if the tallest column stays the same height. This matches the earlier
  break LibreOffice chooses in the tied fixture.
- A carried-over row that spans the final page's columns can rebalance
  from its saved cell offsets. Each trial reuses the shaped cell content
  and can cut only between complete lines. Repeated headers and cell
  shading stay with the row, and staggered text in adjacent cells retains
  its source offsets. Two LibreOffice fixtures match page and column
  breaks. Text positions match within 1.01 pt without a repeated header
  and 1.51 pt with a header. At the tighter 228 pt page height, LibreOffice
  fits one fewer line per column in these tables.
- Paragraph-start page and column breaks are honored during final-page
  balancing. A break that already opened a page is applied once, and a
  continuation can reflow without replaying the break from its original
  paragraph start. Three LibreOffice fixtures cover a column break within
  a page, a page break, and a column break that opens a page.
- Final-page balancing honors inline page and column breaks carried by
  the source paragraph. Continuations retain their UTF-16 offsets, styles
  and paragraph identity. Consecutive and trailing column breaks leave
  editable blank fragments. When a trailing page break moves the
  paragraph mark, the mark remains available for caret placement.
  Leading, middle, repeated and trailing column breaks retain their
  layout after ODT reopen. Live LibreOffice fixtures compare page and
  column placement and the coordinates of the surrounding text.
- ODT writes hard inline page breaks in body text as native paragraph
  break properties. Text across a break becomes separate ODT paragraphs
  and retains its run formatting, list ownership and bookmark boundaries.
  A trailing break uses break-after when the paragraph has no break-before.
  When both properties would be needed, the trailing break uses an empty
  break-before paragraph. A moved paragraph mark remains a blank paragraph
  after the break. Live LibreOffice comparisons cover leading, middle and
  trailing breaks and the moved mark.
- When the final page starts at a complete row inside a vertical merge,
  balancing can finish the remaining merge group in the first column and
  redistribute the rows that follow. The carried cell retains its fill,
  borders and editable ownership, including overlapping merges whose
  owners are on different pages. Two LibreOffice fixtures match the page
  and column breaks and text coordinates within 0.51 pt, or 1.01 pt for
  the fixture with a merged repeated header.
- When that carried merge group needs several columns, balancing can
  split it between complete rows. Each fragment retains the same source
  cell and shading. Repeated headers and earlier pages retain their
  layout. With two equal-width columns, balancing prefers an earlier
  cut when both candidates have the same maximum height. Two LibreOffice
  fixtures match the page and column breaks and text positions within
  1.01 pt. An engine test also covers a merge spanning three columns.
- When the final page starts inside a split row of a vertical merge,
  balancing can retain the first-column row fragment or replay its text
  from the saved cell offsets across several columns. The merged cell
  keeps its original owner and shading. An authored top border stays on
  the opening slice, and a shared repeated-header border can still paint
  above a continuation. Two LibreOffice fixtures match page and column
  breaks and text positions within 1.01 pt.
- Final-page balancing can redistribute body and table text with
  footnote references while retaining the page's reserved note area
  and reference order. Tests cover two notes, a note continued onto
  later pages, and an earlier section with notes. The editable ODT
  fixture keeps both notes on their reference page in CrispOffice and
  LibreOffice. LibreOffice distributes the fixture's body text
  differently across the columns.
- Final-page balancing works around fixed page- or margin-relative text
  frames with square or top-and-bottom wrapping. The frame stays on its page,
  and continued paragraphs resume at the same text offset. ODT export preserves
  the two wrap modes and anchor positions. LibreOffice matches the body text
  positions within 1.1 pt in both fixtures. Editable ODT import supports
  fixed page- and margin-relative text boxes with a dedicated anchor
  paragraph. The four insets and wrap mode survive export and reopen,
  including both wrap fixtures resaved by LibreOffice. Text-relative anchors,
  linked text boxes, and importing fixed-label footnotes from ordinary ODT
  exports remain open.
  [ODF frame and text-box schema](https://oasis-tcs.github.io/odf-tc/odf1.3/content.odf13-schema.html#element-draw_text-box)
- Writer also balances around floating pictures with square, tight, through,
  and top-and-bottom wrapping. Pictures stay on their original page and
  follow their anchors between columns. Tests cover a picture at the start
  of the final page and a paragraph continuing from wrapped text on the
  previous page. PDF raster checks confirm picture bounds and text placement.
  Editable ODT now preserves embedded PNG and JPEG pictures with dedicated
  body anchors, their offsets and alt text. It round-trips square wrapping
  on either side or both sides, top-and-bottom wrapping, and page-relative
  foreground and background placement. LibreOffice resaves both balanced
  wrap fixtures with the same column breaks. Top-and-bottom wrapping uses
  the authored clearances and keeps the vertical offset after a column or
  page break. Balanced body text matches LibreOffice within 1.1 pt. A
  picture after text that requires extra clearance above it still differs
  by up to 3.2 pt in the fixture. Editable ODT preserves simple polygon
  contours for Tight and Through wrapping, including the opening in a
  concave outline. LibreOffice resaves both contour fixtures and their
  balanced body text matches within 1.1 pt. Curved contours, compound
  contours, and raster transforms remain open.
  [ODF contour polygons](https://oasis-tcs.github.io/odf-tc/odf1.3/content.odf13-schema.html#element-draw_contour-polygon)
  [ODF frame wrapping](https://oasis-tcs.github.io/odf-tc/odf1.3/content.odf13-schema.html#attribute-style_wrap)
- A floating picture can share an editable ODT body paragraph with text.
  The anchor consumes no text offset and follows the first painted line
  when pagination moves it. Text edits and wrap changes retain the owner.
  The LibreOffice resave keeps the authored bold text and its picture.
  PDF positions agree within 0.5 pt in that fixture. DOCX now also reopens
  pictures with explicit column and paragraph offsets in their original body
  paragraph. Page-relative foreground and background pictures retain the
  same owner. Body pictures with explicit horizontal page or page-margin
  offsets retain their reference in DOCX and ODT, including in the second
  column. Removing the anchor paragraph's text keeps its picture in place.
  Switching the picture in front of text preserves its displayed position
  and undo restores the reference. Set `CRISP_WRITER_HORIZONTAL_PICTURE_FIXTURE`
  for `test/word_inline_picture_test.dart` and use
  `test_writer_column_separator_live.py --horizontal-picture-anchors`.
  LibreOffice matches the two-column text within 0.2 pt and the picture
  within 1 pt. Legacy picture-only paragraphs retain their standalone
  representation when they use the default reference.
  Floating body pictures also retain left, center, and right alignment
  relative to the page or its margins in DOCX and ODT. Resizing keeps the
  chosen alignment. Horizontal dragging converts it to an editable offset
  against the same reference, and undo restores alignment. The layout
  respects ODT's left and right frame spacing at the aligned edge. DOCX
  positions the image edge independently of the wrap distance. Cross-format
  saves preserve the alignment, so an edge-aligned image with nonzero
  wrapping clearance can shift by that clearance when reopened in the
  other format. Use the same fixture prefix with
  `test_writer_column_separator_live.py --horizontal-picture-alignment`.
  Inside and outside alignment now follow physical page parity in DOCX and
  ODT, relative to the page edge or the page margins. Tests cover three
  successive pages, asymmetric margins, resizing, and inserting a page
  before the first anchor. Horizontal movement makes an offset from the
  displayed edge. Undo restores facing-page alignment. LibreOffice matches
  the picture placement within 1 pt across all 24 pages tested. It drops
  nonzero DOCX wrap clearance on these margin-aligned pictures. CrispOffice
  retains that clearance, so the adjacent text differs by 4 pt on the
  affected fixture pages. Set `CRISP_WRITER_FACING_PICTURE_FIXTURE` for
  `test/word_inline_picture_test.dart` and use
  `test_writer_column_separator_live.py --facing-picture-alignment`.
  Mirroring the page margins themselves and custom page numbering remain open.
  Floating body pictures can use the physical left or right page margin
  strip. DOCX `leftMargin` and `rightMargin` exchange with ODT
  `page-start-margin` and `page-end-margin` for left, center, right, and
  offset positions. The margin sets the alignment area, and a picture can
  extend beyond that area at its authored width. Moving or rewrapping a
  picture keeps the margin reference. A physical side stays on the same
  side of odd and even pages. Generate `CRISP_WRITER_SIDE_MARGIN_PICTURE_FIXTURE`
  with `test/word_inline_picture_test.dart` and run
  `test_writer_column_separator_live.py --side-margin-picture-position`.
  Binding and outer margin strips also round-trip for mirrored alignment.
  They swap sides on even pages, independently of the picture's alignment
  within the strip. A horizontal drag converts the alignment into a fixed
  offset in the physical margin on that page. Undo restores the binding
  reference. Use the same fixture prefix with
  `test_writer_column_separator_live.py --binding-margin-picture-position`.
  LibreOffice 26.8 matches the ODT variants and the DOCX inside-aligned
  binding-margin variant. It renders the other DOCX pairings differently.
  A fixed offset can also follow either binding-side strip. It is measured
  from the strip's left edge on odd pages and its right edge on even pages.
  ODT uses `from-inside` and DOCX uses `wp:posOffset`. A horizontal drag
  fixes the picture to the physical margin on the current page. Undo
  restores the mirrored offset. The same fixture prefix works with
  `test_writer_column_separator_live.py --binding-margin-picture-offsets`.
  LibreOffice matches both ODT cases and the DOCX binding-side offset, but
  treats DOCX `outsideMargin` offsets as content offsets.
  ODT paragraph start and end margins now position body pictures in the
  strips between the column edges and paragraph text. The reference follows
  unequal columns and mirrors when the position mirrors. DOCX export resolves
  these anchors to a fixed column offset.
  ODT also preserves fixed offsets measured from the inside edge of the
  page, its text area, a column, the indented text area, or a paragraph margin.
  Even pages measure the offset from the right edge. A horizontal drag
  converts the picture to a left-edge offset from the displayed area, and
  undo restores the mirrored anchor. DOCX export fixes the position using the
  current layout, including on background saves. Later repagination in DOCX
  can change which page the anchor lands on without mirroring that offset.
  Generate `CRISP_WRITER_PARAGRAPH_MARGIN_PICTURE_FIXTURE` with
  `test/word_inline_picture_test.dart`. Run
  `test_writer_column_separator_live.py --paragraph-margin-picture-position`
  or `--facing-picture-offsets` for the mirrored offsets.
  [DOCX horizontal references](https://www.datypic.com/sc/ooxml/t-wp_ST_RelFromH.html)
  [ODT horizontal references](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html#a_20_299_style_horizontal-rel)
  [DOCX horizontal alignment](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.drawing.wordprocessing.horizontalalignment)
  [ODT horizontal alignment and relation](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html#attribute-style_horizontal-pos)
  Body pictures also retain explicit vertical offsets relative to the page
  or top page margin in DOCX and ODT. Square, Top and Bottom, In Front of
  Text, and Behind Text fixtures keep those offsets after reopening. An
  anchor that moves to another page retains the same y-coordinate, and an
  image extending into the bottom margin stays on its owner's page. Switching
  wraps preserves the page position. Set `CRISP_WRITER_VERTICAL_PICTURE_FIXTURE`
  for `test/word_inline_picture_test.dart` and use
  `test_writer_column_separator_live.py --vertical-picture-anchors`.
  LibreOffice matches the image placement within 1 pt and the surrounding
  text within 0.2 pt in these fixtures.
  [DOCX vertical reference](https://www.datypic.com/sc/ooxml/t-wp_ST_RelFromV.html)
  [ODT vertical relation](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html#attribute-style_vertical-rel)
  Top, center, and bottom alignment relative to the page or its margins
  now round-trip in DOCX and ODT. Resizing keeps alignment. Vertical
  dragging changes that axis to an offset, and undo restores alignment.
  ODT uses the frame spacing at the top and bottom aligned edges. DOCX
  positions the image independently of that clearance. Conversion
  preserves alignment and can shift the rendered edge by the clearance.
  Use the same fixture prefix with
  `test_writer_column_separator_live.py --vertical-picture-alignment`.
  [DOCX vertical alignment](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.drawing.wordprocessing.verticalalignment)
  [ODT vertical alignment](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html#attribute-style_vertical-pos)
  For body pictures in front of or behind text, DOCX line-relative offsets
  and top, center, and bottom alignment now follow the line containing the
  drawing, including after line wraps and page breaks. ODT uses the
  character-anchor convention implemented by LibreOffice, with the line
  offset sign and the top/bottom tokens converted on import and export.
  Use `CRISP_WRITER_LINE_PICTURE_FIXTURE` with
  `test/word_inline_picture_test.dart` and
  `test_writer_column_separator_live.py --line-picture-anchors`.
  Body pictures with Square, Tight, Through, or Top and Bottom wrapping can
  retain a line-relative vertical position in DOCX and ODT. Text following
  the anchor line wraps around the picture and its authored clearance.
  The picture follows the anchor through text edits and page or column
  breaks. Switching between wrapping modes on an imported picture keeps
  its line reference. Generate `CRISP_WRITER_WRAPPED_LINE_PICTURE_FIXTURE`
  with `test/word_inline_picture_test.dart` and use
  `test_writer_column_separator_live.py --wrapped-line-picture-anchors`.
  LibreOffice matches the picture placement and following text in all five
  fixtures in both formats.
  When a larger run increases a following row's height, the layout checks
  the available space over the full row. An oversized word or a Top and
  Bottom exclusion can move the row below the picture. Exact line spacing
  uses the authored row height. Generate `CRISP_WRITER_MEASURED_WRAP_FIXTURE`
  and use `test_writer_column_separator_live.py --measured-picture-wrap`
  to compare mixed-font Square, Tight, Through, and Top and Bottom
  fixtures, a wide word, and exact spacing with LibreOffice in both
  formats.
  Square, Tight, and Through can also wrap the anchor line when the
  available text band still contains its anchor. For horizontal positions
  relative to a character, the layout verifies that the band remains free
  after the character and its picture move to their new positions.
  If wrapping would move the anchor off the line, move the line vertically,
  or introduce a new overlap, the layout retains the anchor position and
  wraps following text. Generate `CRISP_WRITER_CHARACTER_LINE_WRAP_FIXTURE`
  and run `test_writer_column_separator_live.py --character-anchor-line-wrap`
  for the character-relative comparisons.
  Pictures positioned above their anchor can move earlier text aside
  in the same paragraph and column. If an earlier line is too wide, the
  layout can rebreak the same source range before the anchor. The row
  count and individual heights can change within the original vertical
  extent, so the anchor stays in place.
  Lines with inline or anchored objects, note references, and blank lines
  bound the replay. Text on either side can rebreak independently when it
  fits its original space. Generate `CRISP_WRITER_PINNED_WRAP_FIXTURE` and
  use `test_writer_column_separator_live.py --pinned-earlier-wrap` to
  compare the text and both pictures in DOCX and ODT. An earlier row can
  shift horizontally when its existing text fits beside the upward picture.
  Inline pictures and character-anchored foreground and background
  drawings move with the row. Inline pictures share the text baseline in
  automatic, exact, and minimum line spacing. Small paragraph-anchored
  pictures retain their authored width and height, including when they
  wrap text. A character-anchored picture that wraps text can also follow
  a shifted row when its exclusion starts below all committed rows.
  Later lines wrap around its updated position. The exclusion check
  includes the picture's top clearance and rotated outline. LibreOffice
  follows the moved anchor in the ODT fixture. Its DOCX importer leaves
  the later exclusion and the text it wraps at their original horizontal
  positions. The live comparison checks the text beside the picture
  relative to its right edge in both renderers.
  A picture that allows text on both sides or specifies one side can also
  move within the vertical span of committed rows. Writer first lays out
  the surrounding rows, then checks that the moved picture leaves their
  existing text areas clear and on a permitted side. This check also
  applies when the picture is entirely outside a row's text area.
  The fixtures move the smaller picture into the larger picture's wrap
  clearance and preserve the rows' horizontal bands. For largest-side
  wrapping, Writer chooses the side using the original paragraph width,
  including its indents. It verifies the established rows against that
  side. It keeps the anchor fixed when it cannot recover the original
  wrap width, such as for an earlier paragraph. Top and Bottom pictures
  can follow a moved character anchor when they stay outside the full
  text area of each affected row. A move into that area is rejected
  even when the picture would sit outside the row's narrower text band.
  The wide-margin ODT fixture matches LibreOffice. In the DOCX fixture,
  LibreOffice keeps the picture's former horizontal position.
  Top and Bottom wrapping uses the rotated picture bounds when checking
  whether a picture reaches the text area. A picture may cross into the
  text area after rotation or clear it after turning. Generate
  `CRISP_WRITER_ROTATED_TOP_BOTTOM_FIXTURE` from
  `test/word_inline_picture_test.dart` for the DOCX edge cases. In the
  headless LibreOffice comparison, one rotated picture is omitted and
  the other shifts vertically. Use
  `test_writer_column_separator_live.py --rotated-top-bottom-wrap` to
  compare CrispOffice's rotated picture and text with LibreOffice's
  rendering of a flat rectangle at the same bounds.
  ODT preserves editable rotation on floating pictures positioned
  with offsets, alignment, or one of each. An aligned axis takes its
  position from the graphic style. The offset axis keeps its authored
  position through ODT and DOCX round trips. Writer reads and writes
  LibreOffice's rotation followed
  by translation and converts between the stored top-left point and the
  layout's center of rotation. Generate `CRISP_WRITER_ODT_ROTATION_FIXTURE`
  with `test/odt_reader_images_test.dart`. Set
  `CRISP_WRITER_ODT_ROTATION_RESAVED` to the fixture prefix after
  LibreOffice resaves it to check the imported angle and offsets.
  LibreOffice preserves those values on save and renders the line-relative
  examples at different vertical positions. Use
  `test_writer_column_separator_live.py --aligned-odt-rotation` to check
  the surrounding text for horizontal alignment, vertical alignment, and
  both together. LibreOffice preserves the editable alignment and angle
  on save. Its picture rendering differs in all three aligned fixtures.
  Inline ODT pictures also retain center rotation through ODT and DOCX
  round trips. Writer gives the rotated footprint its own width in the
  line and places its bottom on the text baseline. Generate
  `CRISP_WRITER_INLINE_ROTATION_FIXTURE` with
  `test/odt_reader_images_test.dart`. Set
  `CRISP_WRITER_INLINE_ROTATION_RESAVED` to the prefix after LibreOffice
  resaves the files to check the angles and dimensions. LibreOffice
  preserves the editable rotation but clips the two rotated examples in
  its PDF rendering.
  ODT retains editable horizontal and vertical picture flips for inline
  and floating frames, including pictures with rotation. The source raster
  also survives ODT and DOCX round trips. Generate the four cases with
  `CRISP_WRITER_ODT_FLIP_FIXTURE` in `test/odt_reader_images_test.dart`.
  Run `test_writer_column_separator_live.py --odt-picture-flips` against
  the prefix to compare the four color quadrants of the horizontal inline
  fixture in CrispOffice and LibreOffice. In the live comparison LibreOffice
  dropped the vertical flip in the floating fixture and rendered both rotated
  fixtures differently. Page-dependent mirroring remains open.
  ODT preserves editable opacity for inline and floating pictures, including
  fully transparent pictures and pictures with a flip. PNG alpha and the
  original image bytes survive ODT and DOCX round trips. Writer PDF output
  composites picture opacity with PNG alpha and leaves a fully transparent
  picture's reserved space clear. Generate the fixtures with
  `CRISP_WRITER_ODT_OPACITY_FIXTURE` in `test/odt_reader_images_test.dart`.
  Run `test_writer_column_separator_live.py --odt-picture-opacity` against
  the prefix to compare partially transparent inline and floating pictures
  and a fully transparent inline picture with LibreOffice. Set
  `CRISP_WRITER_ODT_OPACITY_RESAVED` to the resaved fixture prefix to check
  the editable opacity on import.
  Writer print and PDF export apply the same picture brightness and contrast
  as the editor. RGB adjustment leaves PNG alpha intact. JPEG data passes
  through unchanged at default settings. An adjusted JPEG is embedded as
  losslessly compressed RGB in its original PDF orientation. Generate the
  print fixtures with `CRISP_WRITER_PICTURE_TONE_FIXTURE` in
  `test/office_pdf_export_test.dart` and verify their rendered colors with
  `test_writer_column_separator_live.py --picture-tone`.
  On desktop the PDF writer uses native lossless compression for RGB image
  and alpha streams. Browser builds use the portable encoder.
  Writer print also inflates standard PNG scanlines with native zlib on
  desktop and reconstructs filtered rows in place across platforms. The
  decoder checks the declared row length and preserves RGB, indexed and
  grayscale transparency. Packed, 16-bit and interlaced PNGs continue
  through the image decoder and are converted to 8-bit PDF samples.
  The VM and browser checks live in `test/pdf_filter_expansion_test.dart`.
  Writer print and PDF export reuse image and transparency resources when
  the same raster appears more than once. Each placement keeps its own
  crop, scale, rotation, border and opacity. Distinct picture tone settings
  get their own image resources. The Word PDF tests cover resource reuse
  within a page and across pages with separately loaded copies of the image.
  Generate `CRISP_WRITER_REBREAK_PRIOR_FIXTURE` and use
  `test_writer_column_separator_live.py --rebreak-prior-lines`.
  Generate `CRISP_WRITER_VARIABLE_WRAP_HEIGHT_FIXTURE` and use
  `--variable-earlier-wrap` for the mixed-font DOCX comparison. LibreOffice
  adds a row when rendering the mixed-font ODT fixture. CrispOffice keeps
  the anchor position through ODT save and reopen.
  Generate `CRISP_WRITER_WRAP_ROW_COUNT_FIXTURE` and use
  `--earlier-wrap-row-count` for the DOCX case where two tall rows become
  two short rows and one tall row. CrispOffice retains the five text rows
  and their coordinates through ODT and DOCX round trips. LibreOffice
  inserts a blank row above the text for the ODT fixture.
  Reflow that moves the anchor, crosses a paragraph boundary, or occurs
  in an auxiliary story remains open.
  [DOCX line reference](https://www.datypic.com/sc/ooxml/t-wp_ST_RelFromV.html)
  [ODT line-anchor convention](https://issues.oasis-open.org/browse/OFFICE-4128)
  Body pictures in front of or behind text also preserve signed horizontal
  offsets from a character in DOCX and ODT. The position follows the
  drawing's source offset through edits and pagination and uses the
  character's visual edge in right-to-left text. It can be combined with
  vertical page, margin, or line positioning. Changing to text wrapping
  keeps the displayed page coordinates, and undo restores the character
  anchor. Set `CRISP_WRITER_CHARACTER_PICTURE_FIXTURE` for
  `test/word_inline_picture_test.dart` and use
  `test_writer_column_separator_live.py --character-picture-offsets`.
  Left, center, and right alignment also round-trip in DOCX and ODT for
  foreground and background pictures. The alignment follows the drawing's
  character anchor as text is edited, with the picture edge or center
  positioned at the anchor. Use the same fixture prefix with
  `test_writer_column_separator_live.py --character-picture-alignment`.
  Inside and outside alignment now follow facing-page parity in both
  formats. In ODT, LibreOffice also flips the picture edge on even pages.
  LibreOffice 26.8 renders both character-relative DOCX tokens as left
  alignment, while CrispOffice keeps the authored alignment. Verify the ODT
  renderings using `CRISP_WRITER_FACING_PICTURE_FIXTURE` and
  `test_writer_column_separator_live.py --facing-character-picture-alignment`.
  Changing an aligned character picture to text wrapping retains its
  displayed position, and undo restores its alignment and reference.
  Character-relative ODT offsets also preserve `from-inside` positioning.
  On odd pages the offset starts at the character anchor. On even pages
  the picture's right edge is offset from that anchor. DOCX export resolves
  the current signed offset relative to the character, so the picture
  continues to follow text edits. Later DOCX repagination keeps that offset.
  Dragging or changing to text wrapping resolves the position on the current
  page, and undo restores the mirrored anchor. Use the same fixture prefix
  with `test_writer_column_separator_live.py --facing-character-picture-offsets`.
  LibreOffice 26.8 reads the ODT offset from the same edge on every page.
  The live comparison covers the odd ODT pages and all DOCX pages.
  A character-anchored foreground or background picture now uses the page
  containing its drawing run even when both coordinates are relative to the
  page or its margins. ODT preserves the character anchor and DOCX uses the
  drawing run for ownership. An ODT paragraph-anchored picture stays with
  the first page of its paragraph, including when exported to DOCX. Changing
  an inline picture to In Front of Text or Behind Text retains its page and
  position. Undo restores the inline anchor.
  Generate `CRISP_WRITER_PAGE_CHARACTER_FIXTURE` and use
  `test_writer_column_separator_live.py --page-positioned-character-anchors`.
  LibreOffice 26.8 omits the ODT character-anchored pictures on continuation
  pages in these fixtures. It renders all DOCX variants and the ODT
  paragraph-anchored control on the expected pages.
  Native character-relative horizontal positions now round-trip with
  wrapping and use the same flow for text after the anchor line.
  [DOCX character reference](https://www.datypic.com/sc/ooxml/t-wp_ST_RelFromH.html)
  [ODT character reference](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html#attribute-style_horizontal-rel)
  Body pictures in DOCX and ODT also retain left, center, and right
  alignment to their own text column. Foreground and background images
  can retain column-relative offsets and follow the drawing into its
  actual column, including after a break within its paragraph. Resizing
  uses the destination column width. Horizontal movement starts at the
  displayed edge and undo restores alignment. Native ODT's paragraph
  text-area reference honors indents for all alignment modes and signed
  offsets. A horizontal drag keeps the text-area reference when it turns an
  alignment into an offset. Saving a fixed offset to DOCX translates it
  to the column origin to preserve the displayed position. DOCX keeps
  alignment tokens relative to the column edges, so a picture with live
  alignment can shift when exported. Generate `CRISP_WRITER_COLUMN_PICTURE_FIXTURE`
  with `test/word_inline_picture_test.dart` and check both formats with
  `test_writer_column_separator_live.py --column-picture-alignment`.
  Editable ODT import and export preserve independent LibreOffice
  paragraph-mark styles (`loext:marker-style-name`) and map them to DOCX
  paragraph-run properties. The empty-line height follows the mark even
  when the source includes a contentless run. The mark keeps its font,
  size, weight, color, basic underline, and shading separate from the
  visible text. Generate standalone fixtures with
  `CRISP_WRITER_MARKER_FIXTURE` in `odt_document_reader_test.dart`.
  The four LibreOffice DOCX-to-ODT column-picture conversions reopen
  as editable documents and retain placement across repeated saves.
  Inactive frame fill presets and ODF's implicit foreground layer are
  handled on import.
  [ODF foreground default](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html#attribute-style_run-through)
  [DOCX column reference](https://www.datypic.com/sc/ooxml/t-wp_ST_RelFromH.html)
  [LibreOffice positioning references](https://help.libreoffice.org/latest/en-US/text/swriter/01/05060100.html)
  Column balancing moves shared picture anchors with their paragraphs
  and paints each picture only on its original page. Square, Tight, Through,
  and Top and Bottom wrapping fixtures preserve the picture in PDF and
  match LibreOffice body text positions within 0.2 pt. Tests cover a
  picture changing columns and a paragraph continuing onto another page.
  Numbered and bulleted body items can own a floating picture, including
  items whose only content is the picture. ODT and DOCX round trips
  retain list labels and keep the drawing in its item. CrispOffice also
  reopens the two LibreOffice-resaved ODT fixtures. Deleting the text from
  an ordinary anchor paragraph keeps its picture visible.
  Set `CRISP_WRITER_LIST_PICTURE_FIXTURE_PREFIX` for
  `test/odt_reader_images_test.dart` and use
  `test_writer_column_separator_live.py --list-pictures` to check the
  exported ODT and DOCX in LibreOffice.
  Ordinary ODT export and reimport preserve distinct positive hanging
  indents on sibling list items, including text insets narrower than the
  default list tab. Repeated ODT saves retain nested list ownership,
  independent child lists, and the ordering of unnumbered continuation
  paragraphs, including editable citations. Deleting the owner leaves
  orphaned continuation text visible. Set `CRISP_WRITER_NESTED_LIST_FIXTURE`
  for `test/odt_list_fidelity_test.dart` and use
  `test_writer_column_separator_live.py --nested-lists`.
  LibreOffice matches the repeatedly saved nested list's text and numbered
  markers within 0.2 pt. The numbered and bulleted picture fixtures use
  three different indents and also match within 0.2 pt in ODT and DOCX
  exports.
  Visible body table cells support Top and Bottom pictures anchored to
  their own paragraphs, including picture-only paragraphs. Switching
  between Inline and Top and Bottom in the editor keeps the cell
  paragraph, including through undo. The split-row fixture moves the
  picture with its opening line. Set `CRISP_WRITER_CELL_PICTURE_FIXTURE`
  for `test/odt_reader_images_test.dart` and use
  `test_writer_column_separator_live.py --cell-pictures`. The ODT and
  DOCX fixtures match LibreOffice within 1 pt for painted pictures and
  0.2 pt for text. Square, Tight, and Through now also wrap within their
  owning cells, including subsequent paragraphs beside the same picture.
  Rows grow to contain the drawing and sibling cells keep their geometry.
  Set `CRISP_WRITER_CELL_SIDE_WRAP_FIXTURE` for the image tests and use
  `test_writer_column_separator_live.py --cell-side-wrap`. LibreOffice
  matches the fixture's text within 0.6 pt, except at the exact lower edge
  of the Square ODT picture, where it wraps one more line. LibreOffice
  also clips the visible ODT raster to the narrower Tight and Through
  contour in these fixtures. Keep the authored dimensions and contours.
  ODT exports now explicitly keep paragraph-anchored pictures inside their
  table cells. An authored offset can extend past the cell edge, while
  CrispOffice and LibreOffice keep the rendered picture inside the cell.
  ODT First Paragraph wrapping keeps the anchor paragraph beside the
  picture and starts the next paragraph below it. Set
  `CRISP_WRITER_CELL_FLOW_FIXTURE` for the image tests and use
  `test_writer_column_separator_live.py --cell-picture-flow`.
  [ODF 1.3 graphic flow](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html#a_20_267_style_flow-with-text)
  Matching the exact-edge and contour painting differences remains open,
  along with other cell wrap modes, DOCX anchor references, and auxiliary
  stories.
- Hard breaks in auxiliary stories and across editable Zotero field ranges
  remain open.
  ODT preserves the balancing preference. DOCX exchange of that
  preference remains open.
  [ODF 1.3 section properties](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html#element-style_section-properties)
- LibreOffice Writer and CrispOffice agree on the enabled and disabled
  breaks, the wrapped lines at unequal widths, and the final-page break in
  the two-page fixtures, including a paragraph continued from page one.
  Set `CRISP_WRITER_COLUMN_BALANCE_FIXTURE` to an absolute output prefix
  for `test/odt_column_balance_test.dart`. Compare native PDF text positions
  with `tool/office-validation/test_writer_column_separator_live.py --section-balance`.
  Unit tests also cover edits before and after a balanced section,
  and formatted continuations across unequal widths.

### T2 cell selection across pages

- A drag or Shift+click across cells highlights the same logical rectangle
  used for copy and Cell Layout. Ordinary selection inside a cell still
  highlights text. A vertical merge has one editable owner, including when
  its painted fragments span pages.
- Holding a selection drag near the viewport edge scrolls through the
  document until the pointer moves away or the drag ends. Repeated headers
  leave the current drag endpoint in place as the pointer crosses them.
- Widget tests check an actual reverse pointer drag, sampled highlight
  pixels on both pages, edge scrolling in both directions, a merged cell
  copy, and formatting with undo and redo. Set
  `CRISP_WRITER_CROSS_PAGE_SELECTION_FIXTURE` to an absolute output prefix
  when running `test/word_cross_page_table_selection_test.dart`. The
  LibreOffice check verifies the four formatted cells and every neighbor
  in both saved formats with
  `tool/office-validation/test_writer_table_structure_live.py --cross-page-cells`.

### T1 formatting selected cells

- **Cell Layout** applies alignment, wrapping, fit, padding, background, and
  border changes in one undo step. Multi-cell edits use a rectangle between the
  selection endpoints or a selected row or column band. A merged cell is edited
  through its visible owner, and omitted slots contribute no cells.
- In a mixed selection, the dialog leaves each field at its current value
  until the user supplies a replacement. Padding can change on one edge
  while keeping each cell's other padding. Shared dimensions remain available
  when editing an individual cell on a regular grid.
- The round-trip fixture covers a reverse selection and checks the six
  formatted cells and adjacent cells in DOCX and ODT. Set
  `CRISP_WRITER_CELL_LAYOUT_FIXTURE` to an absolute output prefix when
  running `test/word_table_layout_dialog_test.dart`. The same prefix can be
  checked in LibreOffice with
  `tool/office-validation/test_writer_table_structure_live.py --cell-layout`.

### T1 rectangular cell clipboard

- Copy takes a rectangle between cells or a selected row or column band.
  Writer exports a formatted HTML table and quoted TSV to the system
  clipboard. HTML carries merged cells, widths, fills, borders, alignment,
  padding and formatted text. A copy pasted in the same running app retains
  the original Writer cell model. Cut clears the copied cells in one undo
  step and preserves their grid, merge spans and appearance.
- Paste places values at the first cell or the upper corner of the current
  selection. Rich fragments retain cell formatting on a compatible grid.
  Text-only paste uses the destination styles. A fragment that would extend
  outside the target or split an existing merge leaves the target intact.
- Set `CRISP_WRITER_CELL_CLIPBOARD_FIXTURE` to an absolute output prefix
  when running `test/word_table_clipboard_test.dart`. The same prefix can
  be checked in LibreOffice with
  `tool/office-validation/test_writer_table_structure_live.py --cell-clipboard`.
- Set `CRISP_WRITER_HTML_TABLE_FIXTURE` to an absolute HTML output path
  when running `test/word_html_table_clipboard_test.dart`. Check the resulting
  file in LibreOffice with
  `tool/office-validation/test_writer_table_structure_live.py --html-table-clipboard`.

### T1 keyboard navigation in nested tables

- Tab and Shift+Tab use row order within the current table and skip covered
  merge slots and empty rows. When a destination cell begins with an inner
  table, the caret enters its first available paragraph. Tab at the end adds
  a row to the active table in editing mode. Undo puts the caret back at
  the original position.
- Option+Tab inserts an in-cell tab on macOS, including in an inner table.
  Set `CRISP_WRITER_NESTED_NAVIGATION_FIXTURE` to an absolute DOCX path
  when running `test/word_table_structure_test.dart`. The output can be
  checked in LibreOffice with
  `tool/office-validation/test_writer_table_structure_live.py --nested-navigation`.

### T1 splitting and joining tables

- **Split Table** starts the second table at the chosen row. It keeps the
  existing rows and their cell content, and inserts an empty paragraph between
  the tables so both survive a DOCX save. Layout and cell context menus expose
  the command. Existing leading header rows keep their designations.
- **Join with Previous Table** and **Join with Next Table** combine neighboring
  tables in the same section when their table properties match. Different
  column layouts share a grid containing both tables' boundaries at native
  DOCX precision. With unequal widths, the narrower rows keep their position
  and width through leading or trailing omitted grid slots, including
  centered and right-to-left layouts. Original cells keep their vertical
  merges, border segments and paragraph identities. Undo restores both tables.
  Ordinary ODT retains omitted slots via validated row metadata. The joined
  table can be split and rejoined. Row insertion uses the selected row's
  footprint. Inserting across a vertical merge extends it, and deleting its
  first row promotes the next surviving cell. Row-band deletion and Tab at
  the final cell also work on omitted grids. Column insertion follows logical
  grid boundaries and extends a cell when it crosses a merged span. Deleting
  a column band removes its slots and retains surviving spans and segmented
  borders. A partial-column deletion must leave a cell in every row.
  Refinement protects active
  AutoFit to Contents and table formulas. Absolute-width joins require both
  tables to fit the text column when their widths differ. Percentage-width
  tables share a proportional grid and use the larger percentage for the
  joined table. Each source row keeps its relative position and width when
  the page or text column changes size. The join requires compatible cell
  spacing and a common sizing mode.
- **Split Table** offers a copied heading, a blank heading with source cell
  formatting, a plain blank heading, or no added heading. It uses the
  contiguous repeating header rows when present, or the first source row.
  Copied and styled headings preserve horizontal and vertical spans when the
  source heading forms a complete group before the split. Copying is
  unavailable when it would duplicate document-owned references, tracked
  text, or live list numbering. The split preserves the original rows and
  keeps the caret in the moved content.
  [LibreOffice Split Table](https://help.libreoffice.org/latest/en-US/text/swriter/01/05190000.html)
- 29 engine tests, 16 editor tests, and the Studio Layout ribbon test passed.
  LibreOffice Writer 26.8.2.2 opened the split file as two tables and the
  joined file as one table. Both retained the four source rows in order and
  the repeating heading. LibreOffice also rendered two conditional heading
  bands for the styled ODT split and one band after rejoining. The copied
  heading fixture reopened with a repeating Stock row in each table. The
  joined-grid fixture also reopened in LibreOffice with its 60/120 pt upper
  cells and 30/60/90 pt lower cells on one 30/30/30/90 pt grid.
  In the unequal-width fixture, LibreOffice PDF renders placed the 100 pt row
  39.95 pt from the start of the 180 pt row after DOCX load and 40 pt after
  ODT load, matching the centered placement in CrispOffice.

Run the following from the repository root to verify the saved fixtures in
installed LibreOffice Writer.

```bash
fixture_dir="$(mktemp -d)"
(cd packages/quds_office_editor &&
  CRISP_WRITER_TABLE_STRUCTURE_FIXTURE="$fixture_dir/stock" \
    flutter test test/word_table_structure_test.dart)
python3 tool/office-validation/test_writer_table_structure_live.py \
  --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice \
  "$fixture_dir/stock"
```

### T1 stable table-row sorting

- Use **Sort Table Rows…** in the Layout ribbon or the cell context menu.
  Set up to three logical columns as text or number keys and choose a direction
  for each. Repeating headers stay in place. **Keep top rows** can also protect
  an unmarked heading, and the command moves vertically merged rows together.
- Equivalent keys preserve their original order. Blank values sort last in
  either direction. Numeric keys accept plain decimals in English, German or
  Arabic notation and put nonnumeric text after numbers. Text sorting can
  match case and uses Unicode string order. Locale-specific alphabetic order,
  column sorting and sorting only selected rows remain open.
- A sort is one undo step and keeps cell formatting, widths and paragraph
  identity. The editor refuses a sort that would separate an anchored range
  or that would cut through a vertical merge at the header boundary.
  [LibreOffice Sort](https://help.libreoffice.org/latest/en-US/text/swriter/01/06100000.html)
- 32 engine tests, 20 editor tests and two Studio ribbon tests passed.
  LibreOffice Writer 26.8.2.2 opened the DOCX with all six rows, the original
  order of tied values and the repeating header intact.

Run the following from the repository root to verify the saved fixture in
installed LibreOffice Writer.

```bash
fixture_dir="$(mktemp -d)"
(cd packages/quds_office_editor &&
  CRISP_WRITER_TABLE_SORT_FIXTURE="$fixture_dir/sorted.docx" \
    flutter test test/word_table_sort_test.dart)
python3 tool/office-validation/test_writer_table_sort_live.py \
  --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice \
  "$fixture_dir/sorted.docx"
```

### T1 splitting a cell into rows and columns

- **Split Cell…** in Layout and the cell context menu takes row and column
  counts. The original text and annotations remain in the first cell. New
  cells carry formatting and start empty. Neighboring cells keep their
  columns and span added rows as needed. Fixed row heights keep their total
  through DOCX save and reopen.
- The command accepts independent cells and horizontal, vertical, and
  rectangular merges. A split invoked from a continuation uses the visible
  merge owner. Splitting into columns alone creates parallel vertical
  merges. Splitting into rows reuses the authored rows where possible and
  divides individual row heights when more rows are needed. Neighboring
  merges keep their total extent, and refined grid columns retain existing
  border segments. The first new cell keeps the original owner content,
  with supported continuation content retained in its physical row in
  DOCX and ordinary ODT.
  [LibreOffice cell splitting](https://help.libreoffice.org/latest/en-US/text/swriter/guide/table_cellmerge.html)
  · [ONLYOFFICE tables](https://helpcenter.onlyoffice.com/docs/userguides/document-editor/operations-on-objects/insert-tables)
- 32 engine tests, 21 editor tests and three Studio ribbon tests passed.
  LibreOffice Writer 26.8.2.2 opened the DOCX fixture with all six split cells,
  the source text in the first cell, and the expected neighboring spans.
  The merged fixture also reopened in LibreOffice with ten independent
  cells, the source text in the first cell, and the adjacent six-row merge.
  The editor dialog test covered Enter, undo, redo, and DOCX reopen.

Run the following from the repository root to verify both DOCX fixtures in
installed LibreOffice Writer.

```bash
fixture_dir="$(mktemp -d)"
(
  cd packages/quds_office_engine
  export CRISP_WRITER_CELL_SPLIT_FIXTURE="$fixture_dir/split.docx"
  export CRISP_WRITER_MERGED_SPLIT_FIXTURE="$fixture_dir/merged-split.docx"
  dart test test/word_table_cell_split_test.dart
)
soffice=/Applications/LibreOffice.app/Contents/MacOS/soffice
python3 tool/office-validation/test_writer_cell_split_live.py --soffice "$soffice" "$fixture_dir/split.docx"
python3 tool/office-validation/test_writer_cell_split_live.py --merged --soffice "$soffice" "$fixture_dir/merged-split.docx"
```

### T3 fitting text to a table cell

- **Implemented**. Open Cell Layout from the Layout ribbon or a cell’s context
  menu and choose Fit text to cell. Oversized text in the first paragraph
  compresses horizontally. Authored line breaks, point sizes and text in later
  paragraphs are retained. Editing, caret placement, undo/redo, DOCX saves and
  PDF exports use the fitted layout.
- Paragraphs with inline pictures use ordinary layout. ODT fit mapping and
  rotation are still open. The first-paragraph rule and horizontal compression
  follow Word’s behavior. [Word implementation notes for `tcFitText`](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/1839bb55-e06a-4fd1-b181-3d89018a0151)
- LibreOffice Writer 26.8.2.2 opened the generated DOCX and wrapped the text
  across three lines. It removed the fit setting on DOCX re-export. Poppler
  extracted the same text on one line from the CrispOffice PDF, inside the
  cell’s padded bounds.
- Verified with 59 engine tests, 43 editor tests, and a live macOS Studio
  integration test that applies the setting via the Documents ribbon and
  reopens the saved DOCX.

Run these commands from the repository root to generate and inspect the DOCX
and CrispOffice PDF.

```sh
fixture_dir=$(mktemp -d)
(cd packages/quds_office_engine &&
  CRISP_WRITER_FIT_TEXT_FIXTURE_DIR="$fixture_dir" \
    dart run test test/word_table_fit_text_test.dart)
soffice "-env:UserInstallation=file://$fixture_dir/profile" --headless \
  --convert-to pdf --outdir "$fixture_dir" "$fixture_dir/fit.docx"
pdftotext -layout "$fixture_dir/fit.pdf" -
pdftotext -bbox-layout "$fixture_dir/crisp-fit.pdf" -
(cd packages/quds_office_editor/example &&
  flutter test -d macos integration_test/word_table_fit_text_test.dart)
```

### T2 and T3 table styles, sizing, and accessibility

- DOCX import applies conditional shading and text properties in Word order.
  It honors first and last rows and columns, physical corners in RTL tables,
  and row and column bands with their native band sizes. Direct cell colors
  take precedence. DOCX saves retain the style rules, and ODT exports carry
  the resolved cell colors.
  [Word conditional table precedence](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/2ac331d4-cf1e-4fa0-8bca-6da74411e284)
- For a table with an assigned DOCX style, Table Layout edits the first and
  last row and column treatments and row and column banding independently.
  Changes immediately resolve inherited text and cell shading against the
  selected regions. Direct paragraph, run, and cell formatting takes
  precedence, and undo and redo restore the previous appearance. DOCX
  retains the style definition and writes native look flags. ODT carries the
  effective formatting. Repeated page headers remain a separate setting.
  Edited percentage widths, leading indents and cell spacing survive DOCX
  save and reopen on imported tables.
  [Word table look flags](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.tablelook?view=openxml-3.0.1)
- Table Layout accepts relative widths and preserves column proportions. DOCX
  and ODT retain the setting. An explicit point-width edit adopts the displayed
  grid in points, and AutoFit to Window sets a responsive 100% width.
  [DOCX preferred width](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.tablewidth?view=openxml-3.0.1)
  [Writer table properties](https://help.libreoffice.org/latest/en-GB/text/swriter/01/05090100.html?DbPAR=WRITER)
- Table Layout edits the DOCX accessibility title and description. Selecting
  a table exposes both strings to the editor's accessibility semantics.
- ODT round-trips exact and minimum row heights and the per-row keep-together
  setting. Existing Cell Layout controls set these values.
  [ODF row height and table sizing](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html)
- Inserting or deleting rows and columns, sorting rows, merging or splitting
  cells, and splitting or joining tables update inherited text and shading
  for the destination regions. Existing paragraphs keep their direct
  formatting and identity. Unaffected text and nested tables keep their
  own formatting. Undo, redo, and DOCX reopen restore the expected styles.
  The automation commands apply the same region rules. Changing a cell width
  through automation keeps its inherited fill sparse.
- Structural styling passed the table and automation engine suites, 44 editor
  tests, and a live macOS test that inserted and undid a new first row before
  verifying the saved table settings.
- Remaining style work includes theme-aware preset palettes and
  conditional border conflict resolution.
- LibreOffice Writer 26.8.2.2 preserved the 50% width in both formats and
  preserved the ODT row rules on re-save. CrispOffice reopened that ODT with
  the 2:3 column ratio and all three row rules intact. LibreOffice rendered
  the resolved ODT colors, applied part of the native DOCX style, and dropped
  the DOCX table title and description when it re-saved the file. In both
  formats, disabling all six regions removed the conditional colors and
  preserved the directly shaded cell in the rendered PDF.
- Verified with 329 engine tests, 48 editor tests, and a live macOS ribbon
  test that applied the relative width and accessibility fields and reopened
  the saved DOCX.
- The conditional style controls passed 589 engine tests across Writer table
  layout and DOCX/ODT interchange and 28 editor tests including undo and redo.
  The live macOS ribbon test applied conditional styling, relative width,
  and accessibility metadata together and verified the saved DOCX.

Generate the interchange fixtures and test them with installed Writer and
Poppler using these commands.

```sh
fixture_dir=$(mktemp -d)
(cd packages/quds_office_engine &&
  CRISP_WRITER_TABLE_FIXTURES="$fixture_dir" \
    dart run test test/word_table_appearance_test.dart)
python3 tool/office-validation/test_writer_table_appearance_live.py \
  --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice "$fixture_dir"
(cd packages/quds_office_editor/example &&
  flutter test -d macos integration_test/word_table_appearance_test.dart)
```

### T3 table formulas and native border patterns

- **Table Formula** is available in the Layout ribbon and the cell context
  menu. Empty cells and existing editable single-run formulas accept numeric
  constants, A1 references and ranges, `ABOVE`, `BELOW`, `LEFT`, and `RIGHT`.
  Supported aggregates are `SUM`, `AVERAGE`, `MIN`, `MAX`, `COUNT`, and
  `PRODUCT`. [Word table formulas](https://support.microsoft.com/en-us/word/sum-a-column-or-row-of-numbers-in-a-table-in-word)
- Results recalculate when input changes, through undo and redo, on explicit
  **Recalculate Formulas**, and before DOCX saves. CrispOffice writes native
  field instructions and matching result caches. Locked, cyclic, and
  unsupported fields retain their cached text. Current calculation covers
  rectangular tables and single-run result caches. The continuation below
  adds arithmetic, number pictures, and merged-cell references.
- Cell Layout and Table Layout also offer triple, short-dash, dash-dot, and
  dash-dot-dot borders. DOCX retains the native styles. The editor and PDF
  share the stroke geometry. [Word cell border styles](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/7c791c5d-44c3-4fe8-abdd-8f136761bb93)
- LibreOffice Writer 26.8.2.2 displayed the fixture's row totals of 20 and 12
  and its grand total of 32. Its ODT conversion retained all three formulas
  and wrote zero-valued result caches.
- Verified with 75 engine tests and 46 editor tests. The macOS debug build
  launched and exercised formula insertion and recalculation through the
  ribbon. The combined native test stalled on the ribbon workflow. The editor
  widget test independently verified the triple-border picker and DOCX reopen.

Run these commands to verify the native DOCX fixture and macOS ribbon path.

```sh
fixture_dir=$(mktemp -d)
(cd packages/quds_office_engine &&
  CRISP_TABLE_FORMULA_FIXTURE="$fixture_dir/formulas.docx" \
    dart run test test/word_table_formulas_test.dart)
python3 tool/office-validation/test_writer_table_formulas_live.py \
  --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice \
  "$fixture_dir/formulas.docx"
(cd packages/quds_office_editor/example &&
  flutter test -d macos integration_test/word_table_formulas_test.dart)
```

### T3 formula arithmetic, merged references, and table indent

- Formulas accept addition, subtraction, multiplication, division, signed
  numbers, parentheses, and nested aggregates. A1 references use full numeric
  results when another formula displays a rounded value.
- DOCX numeric pictures such as `0.00`, `#,##0.00`, and `0.0%` format the
  cached result and retain the native instruction. The supported pictures use
  decimal points and comma grouping. Unsupported formats retain their caches.
  [Word numeric fields](https://support.microsoft.com/en-au/word/format-field-results)
- A1 references resolve merged cells to their owner. A range or direction
  counts each merged cell once, while repeated references in separate arguments
  still count separately. F9 inside a table recalculates supported formulas.
- Table Layout edits a signed leading indent for left-aligned tables. The
  DOCX property survives save and reopen, including RTL placement and rows
  continued across pages. [DOCX table indentation](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.tableindentation?view=openxml-3.0.1)
- LibreOffice printed the same arithmetic values and omitted the grouping comma
  in its display. It moved text by 15 points in the zero-padding indent fixture
  and by 11.25 points with four-point cell padding. CrispOffice moves the cell
  boxes by the authored value. Padded text-anchor parity remains open.
- Verified with 105 engine tests, 46 editor tests, and the installed LibreOffice
  and Poppler fixture check.

Generate the fixtures and compare them with installed Writer.

```sh
fixture_dir=$(mktemp -d)
(cd packages/quds_office_engine &&
  CRISP_WRITER_ARITHMETIC_FIXTURE="$fixture_dir/arithmetic.docx" \
  CRISP_WRITER_INDENT_FIXTURE="$fixture_dir/indent.docx" \
    dart run test test/word_table_formulas_test.dart test/word_table_appearance_test.dart)
python3 tool/office-validation/test_writer_table_geometry_live.py \
  --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice \
  "$fixture_dir/arithmetic.docx" "$fixture_dir/indent.docx"
```

### Power, percentage, and ODT formula exchange

- Ordinary ODT again writes the established `100%` default table width.
  Relative 2:3 column widths retain their ratio and total width through an
  imported merged cell.

- Writer table fields now calculate powers and roots with `^`, postfix
  percentages, and aggregate lists separated by commas or semicolons. DOCX
  preserves the entered expression. The table dialog, source-cell edits, F9,
  undo, and redo exercise the same calculator.
  [Microsoft Word formula field reference](https://support.microsoft.com/en-gb/word/field-codes-formula-field)
- Rectangular tables exchange editable local formulas with LibreOffice Writer
  through native ODT cell formulas. Scalar arithmetic, A1 references and
  ranges, and SUM, MEAN/AVERAGE, MIN, MAX, and PRODUCT are supported. Export
  converts relative directions to explicit ranges. Import also accepts supported
  legacy inline formula fields and Writer's general numeric cell style.
  [LibreOffice Writer formula syntax](https://help.libreoffice.org/latest/en-US/text/swriter/02/14020000.html)
- ODT formulas with custom numeric pictures, powers, percentages, merged cells,
  or unsupported syntax export as visible cached results. Cross-table and
  foreign-dialect formulas, custom ODT number styles, and formula ownership in
  merged grids remain outside the bounded ODT import. COUNT remains separate
  because the applications count different kinds of values.
- LibreOffice Writer recalculated five active ODT fields after a source cell
  changed with stale formula caches still in the file. It preserved the five
  fields on save, and CrispOffice imported and recalculated them again. Writer
  also displayed the expected result `28` for the DOCX power and percentage
  fixture.

```sh
fixture_dir=$(mktemp -d)
(cd packages/quds_office_engine &&
  CRISP_WRITER_ODT_FORMULA_FIXTURE="$fixture_dir/formulas.odt" \
  CRISP_WRITER_POWER_FIXTURE="$fixture_dir/power.docx" \
    dart run test test/odt_table_formulas_test.dart test/word_table_formulas_test.dart)
python3 tool/office-validation/test_writer_formula_exchange_live.py \
  --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice \
  "$fixture_dir/formulas.odt" "$fixture_dir/power.docx" "$fixture_dir/resaved"
(cd packages/quds_office_engine &&
  CRISP_LIBREOFFICE_ODT_FORMULA_RESULT="$fixture_dir/resaved/changed.odt" \
    dart run test test/odt_table_formulas_test.dart)
```

### Shared border precedence, native spacing, and conditional formulas

- Newly authored tables follow the same vertical layout as reopened DOCX
  tables. Surrounding paragraphs own their spacing, including around nested
  tables. The geometry test and the Zotero nested-table editor test cover
  three native save and reopen cycles without a position change.
  The reviewed macOS and Linux references for the rich nested cell and the four
  authored grid states reflect this layout and the absence of undeclared
  borders. The grid test compares each scripted state against an independently
  authored DOCX fixture through three direct and three isolate saves.
- The two selection colour variants now use the reviewed table positioning on
  both hosts. All changed pixels fall within the table and subsequent text.
  The geometry test checks the table against its adjacent paragraphs, and
  the image tests retain exact pixel comparison.
  [Linux visual reference provenance](../../packages/quds_office_editor/test/goldens/linux/provenance.json)
- DOCX imports asymmetric cell margins from direct table properties and
  named, parent, or default table styles. Modern `start` and `end`
  supersede legacy `left` and `right` within the same declaration.
  Leading and trailing padding follow the effective table direction,
  including when it changes in the editor. Partial declarations
  override only their authored edges. A missing edge inherits from
  the lower-priority style or uses the format default, including when
  the entire declaration is empty or omitted. Explicit zero clears
  that edge's padding. Ordinary
  saves preserve the source XML. Applying a different table style saves
  the existing margins as direct properties to preserve the geometry.
  [Word legacy leading margin](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/94be0b29-8284-4099-b9c6-0df1e3988a08)
  [Word legacy trailing margin](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/58fd425e-3626-46b3-83ba-92c961d26c88)
  [Table cell margin defaults](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.tablecellmargindefault?view=openxml-3.0.1)
- DOCX row margin exceptions override the declared edges for that row.
  Individual cell margins still take precedence. Row geometry feeds
  pagination, AutoFit, the ruler and ODT export. DOCX preserves the
  declarations, and native clipboard paste retains the resolved cell padding.
  CrispOffice and LibreOffice each rendered the row-level fixture identically
  to its per-cell equivalent. LibreOffice also rendered the original and the
  CrispOffice-saved row-level fixture identically.
  [Table cell margin exceptions](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.tablecellmargindefault?view=openxml-3.0.1)
- DOCX individual cell margins retain their original declarations through
  saves. Imported leading and trailing margins follow live table direction.
  Word-compatible rendering treats `nil` as inheritance and a numeric zero
  as explicit padding. In the live PDF fixture, both apps matched the saved
  direction change to the independently authored right-to-left file.
  LibreOffice had a 7.2 pt text position difference between the `nil` and
  omitted trailing margin in that right-to-left fixture.
  [Word cell trailing margin behavior](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/4c92f707-9260-4445-8881-c728fd0988ca)
- Conditional DOCX table-style cell margins apply across the affected row,
  including when a condition names a column or corner. The margin cascade
  follows the active look, band sizes, direction and style ancestry.
  Direct row and cell margins retain their precedence. Pagination keeps the
  original row's padding on continuation pages. AutoFit, the ruler, native
  clipboard and ODT export use the same resolved padding. DOCX keeps the
  original style declarations. Five LibreOffice fixtures rendered identically
  before and after a CrispOffice save. CrispOffice and LibreOffice each
  matched the first-row style fixture to equivalent direct cell margins.
  [Word conditional table cell properties](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/348cf5dd-492c-4e2b-9fe3-c4996f8c52e5)
  [Word conditional style precedence](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/14452bbe-be4d-4dbb-90e6-3d23ae9361bc)
- With no table or style declaration, DOCX uses 5.75 pt on the leading and
  trailing sides and zero vertically. Table Layout displays these insets and
  accepts a uniform override. Narrow imported cells constrain displayed
  padding to leave usable content width. In PDF exports, CrispOffice
  matched the independently authored 115-twip fixture. LibreOffice Writer
  26.8.2.2 matched a 108-twip fixture and rendered both the empty and omitted
  declarations identically before and after a CrispOffice save.
  [DOCX leading margin default](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.startmargin?view=openxml-3.0.1)
  [DOCX trailing margin default](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.endmargin?view=openxml-3.0.1)
- LibreOffice Writer rendered the inherited named-style fixture with the
  same row heights as the equivalent direct declaration and used the
  unstyled geometry for the implicit default-style fixture.
- When two opposing cell edges coincide, the editor and PDF export draw the
  winning stroke once, above both cell fills. Direct border conflicts use
  weighted style and width, then style rank and color brightness. DOCX retains
  both authored edges. Native `none` admits the opposing stroke while `nil`
  suppresses it.
  [Word shared-border precedence](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/7c791c5d-44c3-4fe8-abdd-8f136761bb93)
- Ordinary ODT export preserves a suppressed Word border when the two
  unspaced cell edges align. It writes an explicit off value on both sides
  of the boundary so an ODF reader does not paint the opposing stroke.
  Left-to-right, right-to-left, and stacked cells are covered. Borders above
  and below single-row column spans now clip each shared segment, including
  explicit split nil sections. When facing cells can carry the surviving
  strokes, the writer puts them there so LibreOffice renders the gap.
  Offset or conflicting spans use covered-cell styles, which CrispOffice
  reads back as split edges. LibreOffice can ignore those overrides.
  A live LibreOffice export and CrispOffice PDF had identical red extents
  for 70 pt and 110 pt segments on either side of a 90 pt gap.
  The same suppression applies at the opening top and terminal bottom of
  row-spanning merges. The writer projects a changed terminal stroke onto the
  spanning owner while retaining split covered-cell styles. Fully suppressed
  left and right sides clear across all continuation rows. Partial side
  strokes move to smaller facing cells when their geometry and strokes allow
  it. LibreOffice rendered the horizontal gap at identical coordinates and
  the side gap within two points of CrispOffice's PDF. A shorter facing
  row span can also carry a surviving stroke when every row of that span
  needs the same ink. LibreOffice rendered the transferred stroke in a
  live export. Other partial sides, including overlapping row spans and
  competing strokes, use per-row covered-cell styles. CrispOffice retains
  the gaps and competing strokes when reopening ODT or saving it as DOCX.
  LibreOffice omitted both surviving segments in the covered-style fixture.
  Cross-suite rendering of that representation remains open. Asymmetric
  double strokes stay on their original side to preserve their orientation.
  Editable Zotero export retains the authored cell properties.
  The ODT qualification tests distinguish inherited, disabled and
  absent sides and verify that invalid fills cannot introduce a border.
  In the live LibreOffice export, the suppressed edge disappeared and the
  ordinary `none` control retained its red stroke. Both matched CrispOffice's
  rendering of the corresponding DOCX states.
  [ODF table border models](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.pdf#page=761)
- DOCX round-trips direct table and row spacing and row-specific table
  exceptions. Inherited style spacing, row exceptions, and explicit zero
  overrides participate in deciding whether to resolve a border conflict.
  [Word cell spacing](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.tablecellspacing?view=openxml-3.0.1)
- DOCX table formulas support six numeric comparisons, TRUE, FALSE, and
  three-argument IF. CrispOffice validates both branches and evaluates
  references only in the selected branch. The installed LibreOffice rendered
  a DOCX IF field as an expression error. Conditional formulas export to ODT
  as cached results.
  [Word table formula functions](https://support.microsoft.com/en-us/word/use-a-formula-in-a-word-table)
- Poppler rasterization confirmed that CrispOffice and LibreOffice each
  rendered one red stroke with the expected width and no competing blue
  stroke in the shared-edge fixture.

```sh
fixture_dir=$(mktemp -d)
(cd packages/quds_office_engine &&
  CRISP_WRITER_SHARED_BORDER_DIR="$fixture_dir" \
  CRISP_WRITER_CONDITIONAL_FIXTURE="$fixture_dir/conditional.docx" \
    dart run test test/word_shared_table_border_test.dart test/word_table_formulas_test.dart)
python3 tool/office-validation/test_writer_shared_borders_live.py \
  --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice "$fixture_dir"
```

### Visible table spacing and layout controls

- Table Layout edits the default gap between cells. Cell Layout can set a
  row override, including explicit zero. A blank field restores inheritance.
  Both controls display the full gap in points. WordprocessingML stores one
  side of the gap in twentieths of a point.
  [Word table spacing](https://learn.microsoft.com/en-us/office/vba/api/word.table.spacing)
- The editor and PDF share cell gap geometry. Inner gaps sit between adjacent
  cells and the first and last cells have the full gap on the outside. Text
  wraps in the remaining cell width. Logical grid widths still drive relative
  sizing and resize handles. Repeated headers, tall row fragments, and vertical
  merges with uniform spacing retain their boundaries.
- In tables with mixed spacing, a zero-gap row still resolves its own shared
  borders. Native `nil`, `auto`, and `pct` spacing declarations override
  inherited nonzero gaps with zero.
  [Word row spacing compatibility rules](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/6258617e-410c-4d38-898e-b9cda572b9fa)
- Microsoft Word 16.111.1 reported a 24-point gap for a native value of 240.
  Poppler measured the 24-point inner and outer gaps in rendered Word and
  CrispOffice PDFs. Matching distinct row overrides inside existing text
  margins and independent outer table borders remain open.

The engine test writes `crisp-baseline.pdf` and `crisp-spacing.pdf` when
`CRISP_WRITER_SPACING_DIR` is set. The live comparison also takes a
`word-baseline.pdf` and `word-spaced.pdf` exported by Microsoft Word from
two identical two-row, two-column tables with a solid `#EEEEEE` fill and
spacing values of 0 and 24 points.

```sh
(cd packages/quds_office_engine &&
  CRISP_WRITER_SPACING_DIR="$fixture_dir" \
    dart run test test/word_table_spacing_layout_test.dart)
python3 tool/office-validation/test_writer_table_spacing_live.py "$fixture_dir"
```

### Logical functions, numeric settings, and scalar ODT exchange

- Writer table formulas now support ABS, SIGN, INT, AND, OR, and NOT.
  Logical functions evaluate both operands and IF retains branch selection.
  INT truncates toward zero. Microsoft Word confirmed the scalar results
  and produced division errors for invalid logical operands in the live probe.
  [Word table formula functions](https://support.microsoft.com/en-gb/word/use-a-formula-in-a-word-table)
- DOCX table formulas use the document's decimal symbol and list separator
  where supplied. Supported comma-decimal settings also apply to grouped
  source-cell numbers and unformatted results. The existing dot-decimal
  syntax remains the default. A standalone arithmetic expression can use an
  unambiguous decimal comma. German-style numeric pictures such as
  `#.##0,00` preserve their raw field code and format their result on refresh.
  [Word decimal symbol](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.decimalsymbol?view=openxml-3.0.1)
- ABS, SIGN, and INT exchange as editable ODT formulas in supported local
  tables. LibreOffice recalculated all three after the source cell changed
  and preserved them on save. CrispOffice then reopened and recalculated
  the same file. ODT export carries the displayed result for formulas that
  depend on comma-decimal document settings or use a custom number picture.
  [LibreOffice scalar functions](https://help.libreoffice.org/latest/en-US/text/swriter/02/14020000.html)

```sh
fixture_dir=$(mktemp -d)
(cd packages/quds_office_engine &&
  CRISP_WRITER_ODT_SCALAR_FIXTURE="$fixture_dir/scalars.odt" \
    dart run test test/odt_table_formulas_test.dart)
python3 -B tool/office-validation/test_writer_scalar_functions_live.py \
  --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice \
  "$fixture_dir/scalars.odt" "$fixture_dir/resaved"
(cd packages/quds_office_engine &&
  CRISP_LIBREOFFICE_ODT_SCALAR_RESULT="$fixture_dir/resaved/changed-scalars.odt" \
    dart run test test/odt_table_formulas_test.dart)
```

### Rounding, remainders, and editable ODT operators

- Table formulas accept `ROUND(value, places)` and `MOD(dividend, divisor)`.
  ROUND handles negative precision and rounds halfway cases away from zero.
  Fractional precision truncates toward zero. MOD's result follows the sign of
  the dividend. Microsoft Word for macOS confirmed these behaviors, including
  signed divisors and decimal remainders. DOCX retains the field instructions.
  [Word table formula functions](https://support.microsoft.com/en-gb/word/use-a-formula-in-a-word-table)
- Numeric pictures accept leading zero positions such as `000` and fractional
  optional positions such as `0.##` and `000,##`. Unused optional positions
  display spaces and keep the decimal mark, matching the live Word probe.
  [Word numeric format switches](https://support.microsoft.com/en-au/word/format-field-results)
- ODT exchange keeps supported powers and literal percentages editable and
  reads Writer's arithmetic aliases, including `POW`, `PHD`, `MUL`, and `DIV`.
  The common subset includes plain or grouped power bases and percent suffixes
  on number literals. Unsupported syntax exports the displayed result.
  LibreOffice recalculated all three operator fields after a source-cell edit
  with stale caches, then saved them as active ODT fields.
  [LibreOffice Writer arithmetic operators](https://help.libreoffice.org/latest/en-US/text/swriter/02/14020000.html)
- Passed 594 engine tests, including reopening the LibreOffice-saved fields
  and recalculating them from another edit, and 28 editor tests. The live
  macOS ribbon test entered a combined ROUND and MOD field, recalculated it
  after a source-cell change, and verified the picture and instruction
  after DOCX reopen.

```sh
fixture_dir=$(mktemp -d)
(cd packages/quds_office_engine &&
  CRISP_WRITER_ODT_OPERATOR_FIXTURE="$fixture_dir/operators.odt" \
    dart run test test/odt_table_formulas_test.dart)
python3 -B tool/office-validation/test_writer_operators_live.py \
  --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice \
  "$fixture_dir/operators.odt" "$fixture_dir/resaved"
(cd packages/quds_office_engine &&
  CRISP_LIBREOFFICE_ODT_OPERATOR_RESULT="$fixture_dir/resaved/changed-operators.odt" \
    dart run test test/odt_table_formulas_test.dart)
```

### Bookmark values and explicit row and column addresses

- Table formulas can read a numeric bookmark by name, regardless of case.
  A native bookmark can select a number inside a longer paragraph. Generated
  paragraph bookmarks also work. Ambiguous names and bookmarks in paragraphs
  containing fields are excluded. The original field code and endpoints survive
  DOCX save and reopen.
- `DEFINED(name)` returns 1 for a usable numeric bookmark and 0 for a missing
  or unusable name. `IF(DEFINED(rate),rate,0)` can guard missing values.
  Calculation errors such as division by zero propagate. Microsoft Word for
  macOS confirmed numeric bookmark arithmetic, case-insensitive lookup,
  missing-name guards, and error propagation.
- Explicit `RnCn` addresses, such as `R1C2`, work as scalar inputs and range
  endpoints, including mixed ranges such as `A1:R2C3`. Editable ODT exchange
  writes local cell addresses in Writer's native syntax. Bookmark-dependent
  formulas export their displayed result.
  [Word bookmark and cell references](https://support.microsoft.com/en-gb/word/use-a-formula-in-a-word-table)
- Passed 672 engine tests, 29 editor tests, and the live macOS ribbon test.
  LibreOffice recalculated the exported operator formulas after a source edit,
  and CrispOffice reopened the resaved ODT and recalculated the active fields.

### Current-row and current-column formulas and currency pictures

- A standalone `R` or `C` aggregate argument selects the formula's current
  row or column. The formula cell is skipped and a merged cell contributes
  once to each argument. For a horizontally merged formula cell, `C` uses
  its leading grid column. Existing A1 references such as `C1` keep their
  meaning. Microsoft documents the `R` and `C` notation, and the installed
  Word for macOS returned syntax errors for these two forms in the live
  probe. DOCX retains the authored instruction and the cached result.
  [Word table references](https://support.microsoft.com/en-gb/word/use-a-formula-in-a-word-table)
- In rectangular ODT tables, eligible bands export as local ranges split
  around the formula cell. Writer can recalculate them as editable fields.
  A formula that depends on a field exported as text also exports its cached
  result, including transitive dependencies. Independent formulas stay
  editable.
- Numeric pictures accept a single dollar, euro, pound, or yen symbol before
  or after the digits, with an optional intervening space. The numeric value
  remains available to dependent formulas at full precision. Word for macOS
  confirmed the sign placement, decimal grouping, and optional digit
  padding in currency examples. ODT preserves the formatted text.
  [Word field format switches](https://support.microsoft.com/en-au/word/format-field-results)
- Passed 600 engine tests, 29 editor tests, and the live macOS ribbon test.
  LibreOffice recalculated the edited band formula from 38 to 40. CrispOffice
  reopened the resaved ODT as an editable field and recalculated it again.

Generate the whole-band fixtures, verify the live calculation, and reopen the
result with these commands.

```sh
fixture_dir=$(mktemp -d)
(cd packages/quds_office_engine &&
  CRISP_WRITER_BAND_FIXTURES="$fixture_dir" \
    dart run test test/odt_table_formulas_test.dart)
python3 -B tool/office-validation/test_writer_band_formula_live.py \
  --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice \
  "$fixture_dir" "$fixture_dir/resaved"
(cd packages/quds_office_engine &&
  CRISP_LIBREOFFICE_ODT_BAND_RESULT="$fixture_dir/resaved/bands-changed.odt" \
    dart run test test/odt_table_formulas_test.dart)
```

### Bookmark-qualified table formulas

- A complete table bookmark can qualify a scalar address or a range, such
  as `Price_List R1C2` or `=SUM(Price_List R1C1:R2C2)`. Names are
  case-insensitive. Ambiguous names, partial bookmarks, and bookmarks
  scoped to columns cannot resolve a whole table. DOCX import recognizes
  native bookmarks that were placed around the table at block level.
- Cross-table references use the current numeric values of source fields,
  including fields with rounded display formats. Recalculation publishes
  the results together. Cycles retain their caches, and exhausting the
  calculation depth avoids caching an error on an otherwise valid
  dependency. `DEFINED(Price_List R1C2)` can guard a missing destination.
- Editing an existing formula between bookmark endpoints preserves those
  endpoints and supports undo and redo. DOCX preserves the authored field.
  Qualified references and formulas depending on them export cached results
  in ODT. The installed Word for macOS returned syntax errors in the live
  probe. A follow-up probe with the formula inside a second table timed out.
  [Word bookmark-qualified formula syntax](https://support.microsoft.com/en-gb/word/use-a-formula-in-a-word-table)

Coverage includes source and result tables in either order, full-precision
dependencies, cycles and recovery, DOCX reopen, ODT snapshots, and editing
through undo and redo. The Studio ribbon exercise combines an ordinary
numeric bookmark with a qualified reference in the same formula. Its
widget-runner replay passed. The macOS build succeeded, and the native runner
stalled after the test started.

### Numbered rows and columns in table formulas

- The Formula dialog can sum a numbered row or column. It generates an
  explicit reference in the document's list syntax, keeps the field's
  existing number picture, and omits every slot owned by the formula cell.
  A row crossing the formula's merged region is split into ranges on either
  side of it. The generated formula remains editable before applying.
- Aggregate arguments can select a numbered row or column in a bookmarked
  table with `Rates R2` or `Rates C2`. Same-axis ranges such as
  `Rates R2:R4` select several contiguous bands, and each merged owner
  contributes once per argument. Bare `C2` and `R2` keep their A1 cell
  meanings. DOCX retains the field code. ODT exports the calculated text
  for bookmark-dependent formulas.
- Word for Mac and LibreOffice both recalculated the explicit local ranges
  from 38 to 40 after a source edit. LibreOffice resaved the result as an
  active field, and CrispOffice reopened it and recalculated it again. Word
  for Mac returned zero for qualified numbered-band probes, including with
  a whole-table bookmark created in Word.
  [Word row and column notation](https://support.microsoft.com/en-us/word/use-a-formula-in-a-word-table)

The existing whole-band fixture commands also generate `bands.docx` and
exercise explicit numbered ranges in the LibreOffice round trip.
Passed 683 engine tests, 31 editor tests, and the native macOS ribbon test.
The ribbon test applied a generated column formula and checked that it kept
the existing currency picture.

### Editable ODT number formats and rounding

- Fixed decimal places, integer zero padding, and thousands grouping now
  travel with editable table formulas through ODT. English (United States)
  and German (Germany) formats preserve their decimal and grouping marks.
  The ODT numeric cache holds the full value while the cell shows the
  formatted value. This lets a dependent formula use, for example,
  `1201.375` while the source cell displays `1.201,38`.
  [ODF number styles](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html)
- ODT import maps supported number styles back to DOCX field pictures and
  checks that the stored display agrees with the numeric cache.
- A standalone `ROUND` with literal integer precision from −20 through 20
  exchanges as a native editable Writer formula. Grouping preserves the
  argument's calculation order. Formulas using other precision expressions
  still export their displayed result.
  [LibreOffice Writer formula operators](https://help.libreoffice.org/latest/en-US/text/swriter/02/14020000.html)
- LibreOffice Writer recalculated all four fields after the source cell
  changed, then resaved them as active formulas. CrispOffice reopened
  the resaved ODT, recalculated again, and retained the format in DOCX.
- Passed 1,889 engine tests and 31 editor tests. The macOS ribbon replay
  authored a formatted `ROUND` field, exported it to ODT, and reopened it
  with its formula and format intact.

```sh
fixture_dir=$(mktemp -d)
(cd packages/quds_office_engine &&
  CRISP_WRITER_ODT_NUMBER_FIXTURE="$fixture_dir/numbers.odt" \
    dart run test test/odt_table_formulas_test.dart)
python3 -B tool/office-validation/test_writer_number_formats_live.py \
  --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice \
  "$fixture_dir/numbers.odt" "$fixture_dir/resaved"
(cd packages/quds_office_engine &&
  CRISP_LIBREOFFICE_ODT_NUMBER_RESULT="$fixture_dir/resaved/numbers-changed.odt" \
    dart run test test/odt_table_formulas_test.dart)
```

### Editable ODT percentages and currency suffixes

- Fixed percentage pictures and currency suffixes carry native ODT data
  styles and remain editable after ODT import. The percentage picture can
  use dot or comma decimals and an optional space before the percent sign.
  Currency suffixes support USD, EUR, GBP, and JPY, with or without a space.
  Currency prefixes and optional-digit pictures export as visible text.
  [ODF currency and percentage styles](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html)
- The numeric cache stores the original amount or ratio. A cell displaying
  `25,00 %` supplies `0.25` to downstream formulas. ODT import checks for
  matching currency metadata, numeric cache, and visible text before
  creating an editable field. Currency metadata accepts the matching
  ISO code or the exact symbol written by Writer.
- LibreOffice changed the fixture from `-000,25 €` and `-12,50 %` to
  `000,50 €` and `25,00 %` after a source edit. The dependent result changed
  from −1 to 2. Writer resaved three active formulas and CrispOffice
  reopened them and recalculated from a second edit. Separate Writer probes
  round-tripped dollar, pound, and yen suffixes.
- Passed 1,890 engine tests and 31 editor tests. The native macOS ribbon
  test created a percentage field, exported it to ODT, and reopened it
  with its formula and display format.

```sh
fixture_dir=$(mktemp -d)
(cd packages/quds_office_engine &&
  CRISP_WRITER_ODT_AFFIX_FIXTURE="$fixture_dir/affixes.odt" \
    dart run test test/odt_table_formulas_test.dart)
python3 -B tool/office-validation/test_writer_number_formats_live.py \
  --affixes --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice \
  "$fixture_dir/affixes.odt" "$fixture_dir/resaved"
(cd packages/quds_office_engine &&
  CRISP_LIBREOFFICE_ODT_AFFIX_RESULT="$fixture_dir/resaved/affixes-changed.odt" \
    dart run test test/odt_table_formulas_test.dart)
```

The [Office document workspace roadmap](office-document-workspace.md) tracks
opening multiple Writer files, cross-format tabs, and native windows across
the suite.

### Table Styles gallery

- **Table Styles** is available from the Documents Layout ribbon and the
  table context menu. It offers Plain, Slate, Ocean, Meadow, and Sand
  with previews that reflect the table's active first-row and band options.
- A preset saves as a reusable named DOCX table style. It follows changes
  to row and column positions, preserves direct cell shading, and supports
  undo and redo. Switching from an imported style updates inherited text
  formatting and keeps the table's effective spacing and geometry.
  Definitions with conflicting IDs stay in the document.
  [DOCX conditional table cell properties](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.tablecellproperties?view=openxml-3.0.1)
- ODT carries the resolved cell colors. LibreOffice rendered the Ocean
  header, alternating row fills, and directly shaded cell in both generated
  DOCX and ODT documents.
- Passed 777 engine tests and 32 editor tests. The native macOS ribbon test
  applied Ocean to an imported table, reopened the saved DOCX, and undid
  the style change.

```sh
fixture_dir=$(mktemp -d)
(cd packages/quds_office_engine &&
  CRISP_WRITER_GALLERY_DIR="$fixture_dir" \
    dart run test test/word_table_appearance_test.dart)
python3 -B tool/office-validation/test_writer_table_appearance_live.py \
  --gallery --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice \
  "$fixture_dir"
```

### Document-defined table styles and theme colors

- The gallery lists existing named DOCX table styles alongside the built-in
  presets. Previews use the style's inherited colors and band sizes, and the
  gallery builds tiles as they come into view. Selecting a document style
  applies its inherited text and shading. Direct cell and text formatting
  retains precedence. Undo and redo also work when the table started with
  no assigned style.
- Writer resolves solid theme shading in style regions, table backgrounds,
  and direct cell fills. This includes document color mappings, tints, and
  shades. DOCX keeps the original theme declarations, while ODT carries
  the resolved colors.
  [DOCX theme color mappings](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.colorschememapping?view=openxml-3.0.1)
- Microsoft Word for macOS rendered the themed header, row band, and
  direct cell colors from DOCX. LibreOffice rendered the same colors from
  the ODT and used the authored fallback for the direct cell in the DOCX.
- Passed 778 engine tests and 33 editor tests. The native macOS ribbon
  replay switched between a preset and a document style, checked history,
  and reopened the saved DOCX.

Generate the fixtures as above and run the live rendering check with
`--theme`. Supply `--word-theme-pdf` with a PDF exported from
`theme.docx` in Microsoft Word to verify both renderers.

### Theme accent palettes in Table Styles

- The gallery offers six palettes linked to the document's accent slots.
  The preview and applied table use the same color mapping and tints.
  Direct cell shading, row band settings, and undo and redo keep their
  existing behavior.
- DOCX saves the accent reference and the effective RGB fallback for
  each region. Opening a document after its theme mapping changes
  resolves the new colors. Saving refreshes the fallback in the
  recognized built-in definition. A conflicting user-defined style
  remains available under its original definition.
  [DOCX table cell shading](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/4f0cccae-70c2-492a-bc94-3ccc39172119)
- ODT resolves the theme to explicit cell colors. LibreOffice rendered
  the mapped header, tinted band, and direct cell fill from both formats.
- Passed 259 focused engine tests and 24 editor widget tests, including
  mapped gallery colors, undo and redo, and reopening the saved DOCX.
  The native macOS ribbon test also applied the palette and verified
  save, reopen, and undo.

Generate `accent-preset.docx` and `accent-preset.odt` with
`test/word_table_appearance_test.dart` using
`CRISP_WRITER_THEME_PRESET_DIR`. Run
`tool/office-validation/test_writer_table_appearance_live.py --theme-presets`
against that directory.

### Shared borders across merged and staggered cells

- The editor and PDF export resolve each overlapping section of a shared
  edge independently. A smaller neighbor can supply the winning stroke
  for its section, and `nil` suppresses only its section. The remaining
  parts keep their own ink. This covers staggered column spans and vertical
  merges in left-to-right and right-to-left tables.
- Rows with cell spacing keep separate borders. Partial strokes also
  survive clipping and repositioning in note and table fragments. DOCX
  retains the authored cell borders, and reopening it recomputes the
  displayed segments.
  [Word shared cell border rules](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/7c791c5d-44c3-4fe8-abdd-8f136761bb93)
- Microsoft Word and LibreOffice both drew through the `nil` section in
  the horizontal fixture. Both retained the gap beside the vertical
  merge and chose a different stroke on the final continuation row.
- Passed 783 engine tests and 33 editor tests. A native macOS canvas
  capture verified both colors and the visible gap after DOCX reopen.

```sh
fixture_dir=$(mktemp -d)
(cd packages/quds_office_engine &&
  CRISP_WRITER_SHARED_BORDER_DIR="$fixture_dir" \
    dart run test test/word_shared_table_border_test.dart)
python3 -B tool/office-validation/test_writer_shared_borders_live.py \
  --partial --soffice /Applications/LibreOffice.app/Contents/MacOS/soffice \
  "$fixture_dir"
```

For the optional `--word-pdf-dir` comparison, keep Word's fixture copies and
PDF output under `~/Library/Containers/com.microsoft.Word/Data/Documents`.
The comparison reads `word-spanning-border.pdf` and `word-merged-border.pdf`.

### Borders on vertical-merge continuations and themed cell edges

- The editor and PDF now use each continuation row's declared left and right
  borders over its own section of the merge. Undeclared sections inherit
  the opening cell's stroke. The terminal continuation can supply the bottom
  edge, including when it lands on a later page. The shared-edge resolver
  applies conflicts per section in left-to-right and right-to-left layouts.
- Direct DOCX cell borders resolve the document's mapped theme colors, tints,
  and shades. DOCX keeps the original fallback color and theme attributes
  so a later theme change can still affect the document.
- In the continuation fixture, CrispOffice, Microsoft Word, and LibreOffice
  all drew the terminal bottom border. CrispOffice kept the middle gap. Word
  drew blue through it, and LibreOffice drew green. Word and CrispOffice drew
  the themed stroke in blue while LibreOffice used the red fallback.
- Passed 135 focused engine tests and both native macOS canvas tests.
  The external fixture checks compare rasterized PDFs and verify text
  in each export.

Generate `continuation-border.docx` and `themed-border.docx` through
`test/word_shared_table_border_test.dart` and
`test/word_table_appearance_test.dart` with
`CRISP_WRITER_SHARED_BORDER_DIR`. Run
`tool/office-validation/test_writer_shared_borders_live.py --continuations`.
The optional Word comparison reads `word-continuation-border.pdf` and
`word-themed-border.pdf` exported from scratch copies under Word's Documents
container.

### Mixed solid cell borders through ODT and DOCX

- ODT import keeps solid stroke color and width on each physical cell edge
  when the table mixes them. Uniform tables still use a common table stroke.
  An ODT `none` leaves its side clear and lets the facing cell supply ink.
  DOCX save and reopen retain the individual strokes.
- Ordinary ODT and editable Zotero export both keep the resolved colors and
  widths, including inherited table grids and RGB colors resolved from DOCX
  themes. For tables without cell spacing, ordinary export writes the
  collapsing model for visible cell borders so CrispOffice can reopen its
  own files. Editable export
  checks covered cells for changes to stroke color and width as well as
  changes to edge visibility.
  [ODF table cell border properties](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html)
- LibreOffice rendered the red, green, and blue strokes in the ODT and DOCX
  fixtures. It resaved the ODT with the exact three widths, and CrispOffice
  reopened that copy. That fixture uses the default fill-width ODT layout,
  so the two formats place the strokes at different horizontal positions.
- Passed 226 focused engine tests and three native macOS canvas tests, including
  the LibreOffice resave and rendering mixed strokes after ODT reopen.

Generate `odt-mixed.odt`, `odt-mixed-docx.docx`, and the CrispOffice PDF with
`test/odt_table_borders_test.dart` and `CRISP_WRITER_MIXED_BORDER_DIR`.
Run `tool/office-validation/test_writer_shared_borders_live.py --odt-mixed`.
To replay the LibreOffice resave, save the fixture under a separate folder
and pass its path through `CRISP_WRITER_MIXED_BORDER_RESAVED`.

### Dashed and dotted borders with fixed table geometry

- Dashed and dotted ODT cell borders keep their pattern, color, and width
  through DOCX and both ODT export paths. A uniform patterned grid keeps its
  table-level border style. Mixed patterns keep their individual cell edges.
  Other decorative patterns still need a native exchange mapping.
  [ODF table cell border properties](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html)
- The Fixed Column Width command saves the native DOCX layout mode and
  preserves the combined width of a spanning cell. Ordinary ODT carries
  absolute columns and alignment for an explicitly fixed, complete grid
  without a percentage width. Absolute ODT geometry can travel back through
  DOCX without switching to the default fill-width layout.
  [Word table layout property](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.tableproperties.tablelayout?view=openxml-3.0.1)
- The 240-point fixture rendered within one point of that width in all three
  PDF exports. LibreOffice rendered the same dashed and dotted patterns from
  the DOCX and ODT, with dash spacing that differs from CrispOffice.
  Passed 149 focused engine tests including the LibreOffice-resaved fixture,
  plus three editor tests covering fixed-width history and table geometry.

Generate `odt-patterned.odt`, `odt-patterned-docx.docx`, and the CrispOffice
PDF with `test/odt_table_borders_test.dart` and
`CRISP_WRITER_PATTERN_BORDER_DIR`. Run
`tool/office-validation/test_writer_shared_borders_live.py --odt-patterned`.
Save a LibreOffice copy to a separate folder and set
`CRISP_WRITER_PATTERN_BORDER_RESAVED` to replay the import.

### Stored content in ODT vertical continuations

- Ordinary ODT import preserves formatted text, lists, embedded pictures,
  and bounded nested tables on the leading covered slot of a vertical
  continuation. The content stays in the corresponding native cell in DOCX
  and ODT, remains outside visible layout while merged, and becomes editable
  after unmerging. Tall-row pagination keeps the paragraph positions of
  following visible cells.
- Covered slots farther across a span, repeated populated slots, and active
  fields or notes inside a continuation remain unsupported. ODF defines
  covered cells separately from their visible merge owner.
  [ODF covered cells](https://docs.oasis-open.org/office/OpenDocument/v1.3/OpenDocument-v1.3-part3-schema.html#element-table_covered-table-cell)
- A fixture with styled text and a nested table survives CrispOffice ODT
  and DOCX reopen. CrispOffice and LibreOffice omit the stored content from
  PDF. LibreOffice 26.8.2.2 dropped it when converting the fixture to DOCX.
  Set `CRISP_WRITER_COVERED_CONTENT_DIR` when running
  `test/odt_merged_table_zotero_test.dart` to generate the ODT and PDF.

### ODT covered-cell runs and continuation borders

- Ordinary ODT can reopen compact runs of covered positions from its own
  export. The reader expands covered-cell repetitions within the existing
  row limit and validates ownership at each logical position. This handles
  horizontal spans and combined horizontal and vertical merges.
- A one-column vertical merge can carry distinct left and right strokes
  on each covered row and a distinct bottom stroke on the final row.
  Ordinary ODT and editable Zotero ODT preserve these declarations, including
  an explicitly clear side. DOCX preserves the matching continuation edges.
  Interior and multi-column overrides still need an exchange mapping.
  [ODF covered table cells](https://docs.oasis-open.org/office/OpenDocument/v1.3/OpenDocument-v1.3-part3-schema.html)
- The live fixture draws red and blue sections separated by a gap, with a
  magenta bottom edge in CrispOffice. LibreOffice draws a continuous red
  side from both formats and draws the magenta bottom edge when reading DOCX.
  Its ODT resave applies the opening cell's style to both covered rows.
  CrispOffice reopens that copy with the merge and text intact.
- Passed 238 focused engine tests and three native macOS canvas tests,
  including the continuation strokes after ODT reopen.

Generate `odt-covered-ink.odt`, `odt-covered-ink-docx.docx`, and the
CrispOffice PDF with `test/odt_table_borders_test.dart` and
`CRISP_WRITER_COVERED_BORDER_DIR`. Run
`tool/office-validation/test_writer_shared_borders_live.py --odt-covered`.
Save a LibreOffice copy to a separate folder and set
`CRISP_WRITER_COVERED_BORDER_RESAVED` to replay the import.

### Conditional borders from native table styles

- Rectangular unmerged tables resolve named DOCX style borders per edge.
  Parent styles can supply an inside border while a child changes a divider
  or its theme color. The renderer uses inside declarations within a region,
  maps logical edges in RTL tables, and applies explicit cell borders before
  resolving conflicts with neighboring cells.
  [Word conditional table style precedence](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/2ac331d4-cf1e-4fa0-8bca-6da74411e284)
- Changing the active regions or switching table styles updates the visible
  borders. Undo and redo retain the style projection. DOCX keeps the original
  style XML and ODT exports the resolved borders as cell formatting.
- Word and CrispOffice drew the direct red stroke, the themed blue divider,
  and the green inside borders from the DOCX fixture. LibreOffice used the
  magenta fallback and omitted the inside borders in DOCX. Its ODT rendering
  drew all three resolved strokes. Passed 158 engine and four editor tests.

Generate `region-ink.docx`, `region-ink-odt.odt`, and the CrispOffice PDF with
`test/word_table_appearance_test.dart` and
`CRISP_WRITER_CONDITIONAL_BORDER_DIR`. Run
`tool/office-validation/test_writer_shared_borders_live.py --style-regions`.
The optional Word PDF comparison reads `word-region-ink.pdf` from the directory
passed to `--word-pdf-dir`. Use a scratch copy under Word's Documents container.

### Compound continuation borders and dash-dot patterns

- Merges spanning both rows and columns retain their continuation sides
  through ODT and DOCX. ODT uses the first covered position for the left edge
  and the last position for the right edge. The final row can carry one
  bottom stroke across all covered positions. The reader rejects differing
  sections of that bottom edge because a native continuation has one bottom
  border.
- The dash-dot and dash-dot-dot patterns retain their type, color, and width
  in both formats and in editable Zotero export. LibreOffice rendered the
  patterns from DOCX and ODT, and CrispOffice reopened its ODT resave with
  both native patterns intact. The engines use different pattern spacing.
  [LibreOffice ODF border mapping](https://github.com/LibreOffice/core/blob/master/xmloff/source/style/bordrhdl.cxx)
- CrispOffice drew all four strokes in the compound fixture. LibreOffice
  drew a continuous left edge in both formats and included the terminal
  bottom edge from DOCX.

Generate `compound-ink.odt`, `compound-ink-docx.docx`, and the pattern
fixtures with `test/odt_table_borders_test.dart`. Set
`CRISP_WRITER_COMPOUND_BORDER_DIR` and `CRISP_WRITER_DECORATIVE_BORDER_DIR`
to separate fixture directories. Run
`tool/office-validation/test_writer_shared_borders_live.py --odt-compound`
and `--odt-patterned` for the respective directories. Replay the LibreOffice
pattern resave with `CRISP_WRITER_DECORATIVE_BORDER_RESAVED`.
Verification passed 212 engine tests, three macOS canvas tests, and both
headless LibreOffice PDF comparisons.

### Vertical cell alignment and double borders

- Top, center, and bottom cell alignment survive DOCX and both ODT export
  paths. ODT import resolves style inheritance and maps automatic alignment
  to the editor's top-aligned default. The layout moves text glyphs with
  their line boxes, so PDF output and caret geometry use the same positions.
  [ODF table cell alignment and border widths](https://docs.oasis-open.org/office/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html)
- Equal-width double borders keep their two strokes and intervening gap.
  ODT writes the individual component widths and reads the separate
  shorthand and side declarations in the cell style cascade. Import
  accepts the component rounding used by LibreOffice. ODT baseline
  alignment still needs a native representation.
- LibreOffice Writer 26.8.2.2 rendered all three alignments from both
  formats. The 6 pt double border drew two 2 pt lines with a 2 pt gap in
  CrispOffice and LibreOffice's ODT output. LibreOffice's DOCX output drew
  two 6 pt lines with a 6 pt gap. CrispOffice retained the alignments and
  double border when reopening LibreOffice's ODT resave.

Generate `odt-double.odt`, `odt-double-docx.docx`, and the CrispOffice PDF with
`test/odt_table_borders_test.dart` using `CRISP_WRITER_DOUBLE_BORDER_DIR`.
Run `tool/office-validation/test_writer_shared_borders_live.py --odt-double`
against that directory. Replay the LibreOffice ODT resave with
`CRISP_WRITER_DOUBLE_BORDER_RESAVED`. All 238 focused engine tests, three
macOS canvas tests, and the headless PDF comparison passed.

### Asymmetric double table borders

- Cell Layout and Table Layout offer six asymmetric double-border presets.
  Both stroke orders are available with small, medium, and large gaps.
  The editor and PDF export draw the individual components. A collapsed
  shared border keeps the winning cell's stroke order when painted by its
  neighbor.
- DOCX retains the preset name. Ordinary and editable ODT preserve the
  component widths and restore a matching native preset on import. Some
  widths give two presets identical geometry, so ODT can preserve the
  drawing even when it cannot identify the original preset. Arbitrary
  custom three-component widths remain outside the supported subset.
  [LibreOffice border width conversion](https://github.com/LibreOffice/core/blob/master/editeng/source/items/borderline.cxx)
- CrispOffice and LibreOffice rendered the same stroke order and widths
  within 0.5 pt in all six fixtures. LibreOffice matched this geometry
  when reading both ODT and DOCX.

Generate `asymmetric.odt`, `asymmetric-docx.docx`, and the CrispOffice PDF
with `test/odt_table_borders_test.dart` using
`CRISP_WRITER_ASYMMETRIC_BORDER_DIR`. Run
`tool/office-validation/test_writer_shared_borders_live.py --odt-asymmetric`
against that directory. Replay a LibreOffice ODT resave with
`CRISP_WRITER_ASYMMETRIC_BORDER_RESAVED`. All 364 focused engine tests,
three macOS canvas tests, and the Table Layout border picker test passed.

### Cell padding and ODT table defaults

- Ordinary and editable ODT now preserve the effective padding on all four
  sides, including explicit zero values and cells with different padding in
  the same table. Uniform padding remains one native table setting. Mixed
  padding maps to local cell margins and survives a DOCX save and reopen.
- ODT import uses the cell's explicit style before the row or column
  default. For an unstyled cell, the row default takes precedence over the
  column default. The existing merged-cell guard still rejects contrasting
  covered-position padding.
  [ODF table cell style defaults, §19.619](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html)
- LibreOffice Writer 26.8.2.2 matched the relative horizontal and vertical
  text offsets from ODT. Its ODT resave reopened with all four padding
  values. In the DOCX fixture it applied the horizontal padding and aligned
  text to a common height within each row. When a row and a column both
  specified a default, it used the column's default in the live fixture.

Generate the fixtures with `test/odt_table_padding_test.dart` using
`CRISP_WRITER_LOCAL_PADDING_DIR`. Run
`tool/office-validation/test_writer_shared_borders_live.py --odt-padding`
against that directory and replay the LibreOffice ODT resave with
`CRISP_WRITER_LOCAL_PADDING_RESAVED`. All 359 focused engine tests and the
live PDF comparison passed. The macOS ribbon test entered asymmetric padding
in Cell Layout and verified it after a DOCX save and ODT reopen.

### Editable ODT formulas beside vertical merges

- Formulas in an unmerged cell of a fixed-column table can reference other
  unmerged cells, including other editable formulas. Ranges and their
  dependents keep their displayed results on export. In the merged-table
  range probe, LibreOffice displayed the expected sum on open and saved
  a different numeric result even with numeric source cells.
- Native ODT uses an empty covered cell for an empty continuation paragraph.
  A continuation with stored content still retains that content on export.
- Writer's standalone `SQRT` imports as a native DOCX fractional power.
  The six numeric comparisons exchange as active fields. CrispOffice groups
  each operand on export to preserve arithmetic order under Writer's
  precedence rules. Import supports a single comparison with simple or
  grouped operands.
  [LibreOffice Writer formula operators](https://help.libreoffice.org/latest/en-US/text/swriter/02/14020000.html)
- LibreOffice Writer 26.8 rendered and recalculated the merged-table,
  square-root, and comparison fixtures after changes to their inputs.
  CrispOffice reopened all three resaves and recalculated each after a
  second edit. The native macOS ribbon test authored a comparison beside a
  merge and verified it after ODT reopen. All 136 focused tests passed.

Generate `vertical.odt`, `sqrt.odt`, and `compare.odt` with
`test/odt_table_formulas_test.dart` using
`CRISP_WRITER_ODT_VERT_FORMULA_FIXTURE`, `CRISP_WRITER_ODT_SQRT_FIXTURE`, and
`CRISP_WRITER_ODT_COMPARE_FIXTURE`. Run
`tool/office-validation/test_writer_number_formats_live.py` with
`--formula-case vertical`, `sqrt`, or `compare` and the corresponding fixture.
The test can reopen the resulting ODTs through the matching
`CRISP_LIBREOFFICE_ODT_VERT_FORMULA_RESULT`,
`CRISP_LIBREOFFICE_ODT_SQRT_RESULT`, and
`CRISP_LIBREOFFICE_ODT_COMPARE_RESULT` variables.

### Editable formulas across horizontal spans and past column Z

- Formulas inside horizontally merged cells and scalar references across
  those cells stay editable in DOCX and ODT. A reference to any slot inside
  the span resolves to its owner. Export translates Word's grid coordinates
  to Writer's visible cell names. ODT import translates all fields back to
  grid coordinates before evaluating dependencies.
- Writer's case-sensitive column names after Z are translated in scalar
  references and range endpoints. Writer's `a1` and `b1` correspond to
  Word's `AA1` and `AB1` in an unmerged row. Ranges in any merged table
  continue to export as cached text, including fields that depend on them.
  [LibreOffice cell name implementation](https://github.com/LibreOffice/core/blob/master/sw/source/core/table/swtable.cxx)
- LibreOffice Writer 26.8.2.2 recalculated four fields in the horizontal
  merge fixture and two in the wide table. Its wide-table ODT resave
  kept both active formulas but wrote a zero cache for the range, including
  with numeric source cells. CrispOffice reopened both resaves and
  recalculated the fields after another source edit.

Generate `horizontal.odt` and `wide.odt` with
`test/odt_table_formulas_test.dart` using
`CRISP_WRITER_ODT_HORIZONTAL_FORMULA_FIXTURE` and
`CRISP_WRITER_ODT_WIDE_FORMULA_FIXTURE`. Run
`tool/office-validation/test_writer_number_formats_live.py` with
`--formula-case horizontal` or `wide`. Replay the resaves using
`CRISP_LIBREOFFICE_ODT_HORIZONTAL_FORMULA_RESULT` and
`CRISP_LIBREOFFICE_ODT_WIDE_FORMULA_RESULT`. All 351 focused engine tests
and both macOS ribbon tests passed, including a comparison beside a
compound merge.

### Formulas in vertical merge owners and Boolean expressions

- The opening cell of a vertical merge can contain a live formula in ODT.
  Word's references to covered slots translate to the opening cell's Writer
  address. Import resolves formulas that reference that opening cell and
  rejects direct references to covered rows, which returned zero in the
  LibreOffice probe. Ranges in merged tables still export as cached text.
- Standalone Word `AND`, `OR`, and `NOT` fields exchange as Writer logical
  operators. Grouping preserves the order of arithmetic and comparisons
  inside each operand.
  [LibreOffice Writer formula operators](https://help.libreoffice.org/latest/en-US/text/swriter/02/14020000.html)
- LibreOffice Writer 26.8.2.2 recalculated and resaved six active fields
  in the combined fixture and five in the vertical reference fixture.
  CrispOffice reopened both resaves and recalculated after another edit.
  LibreOffice's resave shares the opening cell's number style with the
  empty continuation. CrispOffice accepts that style on the covered cell.

Generate `merge-logic.odt` with `test/odt_table_formulas_test.dart` using
`CRISP_WRITER_ODT_MERGE_LOGIC_FIXTURE`. Run
`tool/office-validation/test_writer_number_formats_live.py` with
`--formula-case merge-logic` and replay its resave with
`CRISP_LIBREOFFICE_ODT_MERGE_LOGIC_RESULT`. All 353 focused engine tests
and both macOS ribbon tests passed.

### Nested Boolean formulas and native square roots

- Nested `AND`, `OR`, and `NOT` calls retain their grouping through Writer's
  infix and prefix operators. Import reads the logical operator at the
  outermost level and then translates each parenthesized operand. Ambiguous
  ungrouped operator chains stay outside the supported subset.
- Standalone half-power fields with an explicit group, a cell reference,
  or a nonnegative literal export as Writer's `SQRT`. Writer square roots
  import as Word fractional powers, also inside grouped Boolean operands.
  [LibreOffice Writer formula operators](https://help.libreoffice.org/latest/en-US/text/swriter/02/14020000.html)
- LibreOffice recalculated and resaved both fixtures. CrispOffice kept the
  formulas active when reopening each resave and recalculated after a
  second edit. All 354 focused engine tests passed.

Generate `nested.odt` and `sqrt.odt` with `test/odt_table_formulas_test.dart`
using `CRISP_WRITER_ODT_NESTED_FORMULA_FIXTURE` and
`CRISP_WRITER_ODT_SQRT_FIXTURE`. Run
`tool/office-validation/test_writer_number_formats_live.py` with
`--formula-case nested` or `sqrt` and replay its resave with
`CRISP_LIBREOFFICE_ODT_NESTED_FORMULA_RESULT` or
`CRISP_LIBREOFFICE_ODT_SQRT_RESULT`.

### Conditional borders on merged and inset grids

- Rows with omitted grid columns keep their logical offset and cell widths in
  the editor and PDF. Conditional borders follow the cells at those positions,
  including horizontal spans and right-to-left tables. Shared borders collapse
  along the physical overlap between rows.
- Vertical merges reevaluate the styled side on every continuation and use
  the terminal row for the bottom edge. A gap in the region restores the table
  default. Tall body rows retain the source table's conditional borders across
  page slices. DOCX keeps the native table style.
  [Word conditional table cell properties](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/348cf5dd-492c-4e2b-9fe3-c4996f8c52e5)
- Ordinary ODT retains right-to-left column order and materializes supported
  cell strokes. A uniform conditional bottom stroke is written on the spanning
  owner so LibreOffice paints it across the full width. The editable Zotero
  export still rejects right-to-left table order.
- LibreOffice matched the three stroke colors in the left-to-right ODT
  fixtures and the full bottom stroke in both merged ODT directions. It omitted
  the inner conditional color from the source DOCX in these fixtures and
  rendered the right-to-left ODT continuation side at a different position.
  CrispOffice kept the native placement through its own DOCX and ODT reopen.
- Passed 572 focused engine tests, 59 editor tests, and four native macOS
  canvas tests. The native run checked for the gap between the first and
  last styled sections of an inset vertical merge.

Generate the three grid fixtures through `test/word_table_appearance_test.dart`
with `CRISP_WRITER_SHARED_BORDER_DIR`. Run
`tool/office-validation/test_writer_shared_borders_live.py --irregular-styles`
to compare CrispOffice PDF with LibreOffice rendering of the DOCX and ODT files.

### Conditional strokes along a spanning cell edge

- The editor and PDF resolve each part of a top or bottom edge against the
  cells it overlaps. Exposed sections retain their outside stroke. An
  inside stroke or `nil` applies only to its matching section.
- The projection follows logical columns in right-to-left layouts and uses
  the displayed insets of spaced cells and vertical merges. Repeated
  headers retain the stroke sections across pages. DOCX keeps the original
  conditional declarations and recomputes the stroke sections on reopen.
- CrispOffice rendered three contiguous strokes of 60, 85, and 110 points
  in the PDF fixture. LibreOffice imported the table text and omitted the
  colored conditional strokes from that DOCX.
- Passed 580 engine tests, 59 editor tests, and five native macOS canvas
  tests. The native run verified two separate painted edges on spaced cells.

Generate `split-style.docx` and `crisp-split-style.pdf` through
`test/word_table_appearance_test.dart` with `CRISP_WRITER_SHARED_BORDER_DIR`.
Run `tool/office-validation/test_writer_shared_borders_live.py --split-style`
to check the PDF stroke widths and compare LibreOffice's DOCX rendering.

### Custom ODT border widths and split merge bottoms

- Ordinary ODT keeps fractional border widths from 0.25 to 12 points for
  supported line patterns and double-border shapes. DOCX conversion still
  uses eighth-point widths. Editable Zotero export requires the corresponding
  native precision.
- Different bottom strokes in the last row of a compound merge survive ODT
  export and reopen. Colors, widths, gaps, and logical order work in both
  table directions. The editor and PDF use the same sections. Applying a
  new bottom border to the merge replaces the sections in one undoable edit.
  DOCX conversion uses the first logical section as its single bottom stroke.
- Writer exposes **Export ODT** in the File menu and ribbon. The ordinary
  export and editable Zotero export use the same file picker.
- LibreOffice rendered the custom-width file. Its resave rounded 0.340157
  and 1.07 points to 0.35 and 1.05. It dropped the split bottom stroke from
  the compound fixture.
- Passed 582 engine tests, 60 editor tests, 11 Studio export tests, and six
  native macOS canvas tests, including a pixel check after ODT reopen.

Generate the fixtures through `test/odt_table_borders_test.dart` with
`CRISP_WRITER_SHARED_BORDER_DIR`. Run
`tool/office-validation/test_writer_shared_borders_live.py --odt-custom-borders`
to compare CrispOffice PDF with LibreOffice rendering and resave precision.

### Split edges on ODT spanning cells

- Ordinary ODT export and reopen keep separately authored top and bottom
  strokes on a horizontal span. The two edges can have different breaks,
  widths, colors, and gaps. The top of a compound merge can carry sections
  independently of its terminal bottom edge. Logical order works in both
  table directions.
- Export materializes conditional top and bottom strokes for collapsed
  tables, including omitted columns and compound merge bottoms. Editing
  one split edge replaces its sections and preserves the other edge.
  Undo and redo retain both. DOCX conversion still uses one stroke per edge.
- CrispOffice and LibreOffice rendered the same 60-, 85-, and 110-point
  sections from the conditional ODT fixture. LibreOffice flattened the
  separately authored ODT fixture to one stroke per edge.
- Passed 585 engine tests, 61 editor tests, 11 Studio export tests, and six
  native macOS canvas tests, including pixel checks on both edges after
  ODT reopen.

Generate the conditional and authored fixtures through
`test/word_table_appearance_test.dart` and `test/odt_table_borders_test.dart`
with `CRISP_WRITER_SHARED_BORDER_DIR`. Run
`tool/office-validation/test_writer_shared_borders_live.py --odt-span-styles`
to compare CrispOffice PDF with LibreOffice rendering.

### Spaced ODT tables and independent facing borders

- ODT export and reopen keep numeric cell spacing and split border sections
  together. The CrispOffice spacing extension records the resolved table
  default and the row overrides, including zero. Rows with zero spacing
  continue to collapse facing strokes in a mixed-spacing Word table.
  DOCX conversion retains the effective spacing as native table and row
  properties.
- Native ODT tables with the separating model keep both facing strokes
  inside their respective cells. This works at zero numeric spacing in the
  editor, the PDF, and ODT export.
  [ODF 1.3 border model](https://docs.oasis-open.org/office/OpenDocument/v1.3/os/part3-schema/OpenDocument-v1.3-os-part3-schema.html)
- LibreOffice matched the two facing strokes in the native separating
  fixture. In the spaced fixture it flattened the spanning stroke and
  painted the neighboring stroke independently. Its ODT resave kept
  the numeric table default and dropped the row overrides.
- Passed 588 engine tests, 61 editor tests, 11 Studio export tests, and six
  native macOS canvas tests, including pixel checks on a spaced ODT merge.

Generate `independent-edges.odt` and `spaced-conditional.odt` through
`test/odt_table_borders_test.dart` and `test/word_table_appearance_test.dart`
with `CRISP_WRITER_SHARED_BORDER_DIR`. Run
`tool/office-validation/test_writer_shared_borders_live.py --odt-spaced-borders`
to compare CrispOffice PDF with LibreOffice rendering and resave output.

### AutoFit commands and table width exchange

- AutoFit to Contents uses the same shaped advances as the editor. It
  measures existing hard lines, tabs, and inline pictures, includes cell
  padding and spacing, and sizes merged cells across their logical columns.
  It keeps the result within the enclosing story when the content is wider.
- AutoFit to Window uses the selected table's section column or enclosing
  cell and keeps the responsive 100% preference. Fixed Column Width records
  the displayed grid, including an absolute grid already scaled to the page.
  All three commands are available in the Home and Layout table groups.
- DOCX retains the authored sizing mode and widths. Ordinary ODT retains
  the measured absolute grid from AutoFit to Contents.
  [DOCX preferred cell widths](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.tablecellwidth?view=openxml-3.0.1)
- The content-fit fixture included unequal column widths, a merged heading,
  pictures, and mixed row spacing. Its 230-point grid survived reopen in
  DOCX and ODT. CrispOffice PDF and LibreOffice's renderings both measured
  230 to 231 points across the painted table.
- Passed 613 engine tests and 64 editor tests. The native macOS ribbon
  test exercised all three commands and checked DOCX reopen and undo.

Generate `autofit-contents.docx`, `autofit-contents.odt`, and the CrispOffice
PDF through `test/word_table_appearance_test.dart` with
`CRISP_WRITER_AUTOFIT_DIR`. Run
`tool/office-validation/test_writer_table_appearance_live.py --autofit`.

### Continuous AutoFit to Contents

- Selecting AutoFit to Contents keeps the body table responsive to edits.
  Columns can grow and shrink within the story width. Incremental layout
  reuses measured widths for unchanged paragraphs in the table.
- Manual column sizing freezes the displayed widths. Undo restores the prior
  sizing mode. AutoFit to Window keeps its separate percentage-based sizing.
- DOCX and ordinary ODT retain the latest grid and the CrispOffice setting.
  Imported DOCX with native AutoFit and no CrispOffice setting keeps its
  authored grid. Matching more native preferred-width behavior remains open.
- Passed 649 engine tests, 65 editor tests, and the native macOS ribbon
  test, including reflow while typing and undo. LibreOffice rendered the
  marked DOCX and ODT fixture at 231 and 230 points respectively, matching
  the corresponding unmarked exports.
- The fixture generator writes both marked files alongside the original
  fixture. The AutoFit live harness validates all four external renderings.

### Next table milestones

1. Cell text rotation. Implement rotated layout, selection, caret navigation,
   and PDF placement together, including rotated text in repeated header rows.
2. Table styles and geometry. Audit the remaining `nil`, authored covered
   stroke, and right-to-left continuation differences across renderers.
   Validate numeric spacing exchange with external writers. Refine native
   preferred-width and mixed-spacing rules across apps, including fitting
   nested tables together with their parent and tables with omitted columns.
3. Advanced table formulas. Extend editable ODT exchange to cross-table
   references, more functions, currency prefixes, documents with
   localized formula separators, Boolean values inside general arithmetic,
   and ranges in merged tables.
