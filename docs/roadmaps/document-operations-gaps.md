# Document operations: comparison and gaps

Status: 2026-12-15. This compares the operations of `crispoffice doc` /
`crispoffice mcp` with other MCP servers and agent toolkits for Word,
LibreOffice and Excel, and lists what was added to close the gaps. Only tool
names and capabilities of other projects were looked at; no code was taken
(MROffice is AGPL, opendocswork-mcp's licence is unclear).

## Compared

| Project | Approach | Notes |
| --- | --- | --- |
| GongRzhe/Office-Word-MCP-Server | python-docx, 54 tools | rich table formatting, footnote add/delete, read-only comments, no tracked changes |
| ykarapazar/word-mcp-live | GongRzhe fork + live Word (COM/JXA), 120 tools | tracked changes, comments, cross-references, equations, snapshots |
| SecurityRonin/docx-mcp | direct OOXML | edits as tracked changes, compare/redline, footnote validation, properties |
| knorq-ai/docx-mcp-server | Node | batch replace, paraId anchors, tracked edits by default |
| documonster | own engines, sandboxed | search by formatting, formats in use, dry runs, template fill, diff, sheet_edit batches |
| MCP-Doc, opendocswork-mcp | python-docx / Rust | replace a section by heading; validation with fix hints; template batches |
| MROffice (AGPL) | whole-document revisions | optimistic revision check, preview before apply |
| jwingnut / patrup / WaterPistolAI mcp-libre | LibreOffice UNO | track changes, search, Calc charts and pivots |
| Microsoft Agent 365 Word | Graph | create, read, comments |
| haris-musa / negokaz excel-mcp-server | openpyxl / Node | ranges, formats, sheets, rows, sort, validation, conditional formats, charts, pivots |
| CrispStrobe/ExcelLLMAddin | VBA + Office.js | read/write range, formula fill, format, number format, merge, widths, add/rename sheet, chart, recalc, steering recipes |
| criptogus/HermesOffice | own engines + Electron app, CLI/MCP | batch ops with filters, dry run, `docs_check`/`sheet_check` lint, PNG rendering, slide layout audit, native charts |
| AtlasOmnia/workbench (Hermes Office Desktop) | live Office for the web via Office.js | approval per edit, verified receipts, undo, bounded exact-match edit plans |
| DECRUX9812/hermes-office (Office Desk) | paper-docx/pptx/xlsx | tracked edits, redline compare, receipts with revert, cell-level xlsx diff, LibreOffice recalc |
| theWDY/office-editor-mcp | python-docx/openpyxl/python-pptx | granular tools, pivots, charts, merge documents, OCR, translation |
| Zotero MCP servers (54yyyu, RogerAylagas, …) | Zotero API, Word fields | library access; a few write `ZOTERO_ITEM` fields into DOCX; none into ODT |

## What CrispOffice already had that most lack

Editing existing footnotes/endnotes, editing style definitions, text columns,
section formats, TOC add/update/remove, bookmarks and cross-references,
comment edit/reply/resolve/delete, frames, VBA subset, conversion between
DOCX/ODT/DOC/RTF/PDF and XLSX/ODS/XLS/CSV, revisions (`sha256`) checked before
apply, read-only MCP by default and paths confined to a root.

## Gaps closed

Word (`docx.*` operations, also in plans, `doc apply` and `office_apply`):

| Operation | Gap it closes |
| --- | --- |
| `findReplace` | find & replace, literal or regex (`$1`), whole words, case; only where text has given formatting (`match`: bold, italic, underline, strike, font, size, color, highlight, character or paragraph style, heading); apply `runFormat` to matches; scope body, notes, headers, comments or all |
| `fillPlaceholders` | template filling of `{{name}}`, failing on placeholders without data |
| `replaceUnderHeading` | replace everything under a heading (by text or index) |
| `pageBreak` | page break at an offset |
| `tableDelete` | delete a table |
| `watermark` | set or remove a text watermark |
| `revisionAccept` / `revisionReject` | accept or reject one tracked change or all |
| `trackChanges` | turn tracking off (or on). A document that tracks changes accepts only these three operations, so no edit is ever made silently untracked; before, such documents could not be opened for editing at all |
| `documentProperties` | title, subject, author, keywords, description, category, company |
| `citationInsert` / `citationUpdate` / `citationDelete` / `citationUnlink` | Zotero citations as native `ADDIN ZOTERO_ITEM CSL_CITATION` fields that Zotero refreshes |
| `bibliographyInsert` / `bibliographyUpdate` | Zotero bibliography fields |

Read commands (CLI and MCP):

| Command / tool | Gap it closes |
| --- | --- |
| `doc find` / `office_find` | search with the same matcher, returning the selectors that `replaceText`/`runFormat` take; without a search text it lists the formats in use; also searches spreadsheets |
| `doc check` / `office_check` | lint before handing on: unfilled placeholders, broken cross-references, empty headings, broken citations, formula errors after recalculation, broken names, images without alt text, pending changes; each issue with a suggested fix operation |
| `doc diff` / `office_diff` | compare two documents of any readable format |
| `inspect` | now also lists tracked changes (ids), Zotero citations and bibliographies, and document properties |

Spreadsheet (`xlsx.*`):

| Operation | Gap it closes |
| --- | --- |
| `rangeValues`, `rangeFormula` | write a 2D block; fill a formula with relative references (ExcelLLMAddin `write_range`, `write_formula`) |
| `rangeFormat`, `numberFormat`, `cellFormat` (+ italic, font, wrap, number format) | ExcelLLMAddin `set_format`, `set_number_format`; italic was not writable before; number formats on imported styles were lost before |
| `rangeClear` | clear contents, formats or both |
| `sheetAdd`, `sheetDelete`, `sheetCopy`, `sheetHidden`, `sheetTabColor` | ExcelLLMAddin `add_worksheet`; sheet management |
| `rowsInsert`, `rowsDelete`, `columnsInsert`, `columnsDelete` | with formulas, names, rules, filters and charts adjusted |
| `sort`, `autoFilter`, `printArea` | |
| `dataValidation`, `conditionalFormat` | including colour scales, data bars, top/bottom, duplicates |
| `definedName`, `cellComment`, `cellHyperlink`, `findReplace` | |
| `chartAdd` | ExcelLLMAddin `create_chart` (column, bar, line, pie; one series) |
| `mergeCells` (`center`), `columnWidth` (`chars`), `rowHeight` (`pt`) | ExcelLLMAddin units |

ExcelLLMAddin steering tasks (`{"ops": [...]}`, as `excel-steer` and
`run_steering` use them) are accepted wherever a plan is; `assert` ops are
checked against the result before anything is written.

## Still open

Ranked by value to agents:

- Rendering pages and slides to PNG, and a slide layout audit (overflow,
  overlap), so agents can check their work visually.
- Native charts in DOCX and PPTX, multi-series and scatter/area charts in
  XLSX, and pivot tables.
- Cell borders, underline and vertical alignment in XLSX (the style writer
  cannot emit them yet); list validations from a cell range.

- Receipts that can revert an edit are not needed for files (inputs are never
  changed; outputs are new files), but live-app editing would need them.
- Edits recorded as tracked changes (redlining by the agent itself); today
  edits are direct and existing changes can be accepted or rejected.
- Comparing two documents into a redline DOCX (today: a text diff).
- Zotero citations in ODT (reference marks); convert to DOCX first.
- Rendering citations with CSL styles: callers pass the rendered text (Zotero
  formats it, e.g. through a Zotero MCP server).
- Page images (render a page to PNG), equations, watermarks, document
  protection, mail merge with many records, pivot tables, slicers.
