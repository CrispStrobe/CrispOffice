# Quds Office Suite — PDF program (Phase 6)

Canonical plan for adding **PDF as a first-class format**: open, display,
annotate, fill, and save — without changing Word, Excel, PowerPoint, or the
existing PDF **writer**.

This document is the Phase 6 contract. Implementation lives under
`packages/quds_office_engine/lib/src/pdf/file/` and
`packages/quds_office_editor/lib/src/editor_pdf/`. Do not skip remaining
honesty items in [STANDARDS.md](STANDARDS.md). Do not leave `TODO` stubs,
`dynamic`, or placeholder return values.

Companion docs: [MISSION.md](MISSION.md), [ROADMAP.md](ROADMAP.md),
[STANDARDS.md](STANDARDS.md).

---

## 1. Goal

Ship three host-facing products on top of one pure-Dart model:

| Product | Widget / API | Mutations | Typical host |
| --- | --- | --- | --- |
| **Engine** | `PdfFile`, isolate open/save, extract, find, print | Model only | CLI, server, isolates |
| **Viewer** | `QudsPdfViewer` | None | Read-only embed, preview pane |
| **Editor** | `QudsPdfEditor` | Annotations, form values, page ops (defined below) | Full PDF workspace |

The viewer is **not** a crippled editor. It is the same canvas in
`OfficeInteractionMode.viewing` / `selecting`, published as its own widget so
a host can depend on display-only APIs.

Existing `OfficePdfExport` / `PdfDocument` (the **compiler**) stay the write
path from OOXML and `PdfReportBuilder`. `pdf_widgets.dart` is a constraint-layout
composer on that writer (`Widget.layout` → `PdfCanvas`). It does not edit
`PdfFile` content streams. PDF-as-a-file is a **parallel** stack.

---

## 2. Non-negotiables

| Rule | Meaning |
| --- | --- |
| Engine stays pure Dart | No `dart:ui`, no Flutter, no platform channels in `quds_office_engine` |
| Editor stays RenderBox | No `TextField`, `TextFormField`, `EditableText`, `SelectableRegion`, `ListView`, `SingleChildScrollView`, `InteractiveViewer` on the page |
| Isolation | New types live under `lib/src/pdf/file/` (read/edit model). Do not reuse or rename the writer’s `PdfDocument` / `PdfPage` / `PdfCanvas` |
| No OOXML coupling | A PDF file is not a `WmlDocument`. Conversion Word↔PDF remains export-only unless a later, explicit translator is added |
| Type safety | No `dynamic`, no untyped maps. COS values are a closed typed union |
| Incremental honesty | If a feature is not implemented, the API returns a typed unsupported result — never silent drop of user edits |
| General-purpose only | No customer-specific or document-specific branches |
| Languages and directions | Unicode extract, visual selection from the display list, logical copy via ToUnicode / ActualText. LTR, RTL, and mixed runs as the file stored them |

---

## 3. Standards map

The suite **targets** these specifications. “Target” means we implement a
documented subset and test against it — not that every optional clause ships
in the first wave.

### 3.1 Core file format

| Spec | Role in this program |
| --- | --- |
| **ISO 32000-1:2008** (PDF 1.7) | Primary read/write dialect. Matches the existing writer. |
| **ISO 32000-2:2020** (PDF 2.0) | **Read** compatible (ignore unknown keys; honor 2.0 encryption revisions when present). **Write** stays 1.7 unless a later wave opts in. |
| Adobe implementation notes (xref repair, hybrid files) | Repair heuristics only, documented in STANDARDS |

Required syntax (engine open must succeed when present):

- Header `%PDF-1.x` / `%PDF-2.0`
- Body of indirect objects (`n g obj` … `endobj`)
- Cross-reference **table** (`xref`) and **stream** (`/Type /XRef`, PDF ≥ 1.5)
- Trailer / trailer-in-xref-stream; `startxref` (last occurrence wins)
- **Incremental updates** (ISO 32000-1 §7.5.6): parse the newest section, keep the original byte prefix for later incremental save
- **Object streams** (`/Type /ObjStm`)
- Generation numbers; free-list entries
- Linearized hint dictionaries: **open as a normal file** (ignore hint tables; do not require linearization on save)

### 3.2 Filters (ISO 32000-1 §7.4)

| Filter | Wave | Notes |
| --- | --- | --- |
| `/FlateDecode` (+ `/DecodeParms` predictor) | P6.1 | Shared OOXML `RawDeflate` through `PdfFlate`; TIFF 1/2/4/8/16-bit and PNG predictors |
| `/ASCIIHexDecode`, `/ASCII85Decode` | P6.1 | |
| `/RunLengthDecode` | P6.1 | |
| `/DCTDecode` | P6.2 | Bounded engine-side 8-bit gray/RGB baseline and progressive JPEG, PDF Decode and ColorTransform; four-component/non-device color remains host fallback |
| `/CCITTFaxDecode` | P6.2 | Group 3 1-D, mixed 1-D/2-D and Group 4; bounded strict row decoding (uncompressed extensions and damaged-row recovery not supported) |
| `/LZWDecode` | P6.3 | |
| `/JBIG2Decode` | P6.5 | Bounded pure-Dart `jbig2` adapter; MMR, arithmetic, symbol/text, refinement and global dictionary streams |
| `/JPXDecode` | P6.5 | Bounded `j2k` Part 1 JP2/raw J2K; RGB/Gray/CMYK device samples and `/SMaskInData`; advanced color spaces and Part 2 extensions remain unsupported |
| `/Crypt` | P6.1 | After the security handler decrypts the stream |

Unsupported filters must yield `PdfFilterUnsupported` on that stream, not a
crash. The page still paints everything else.

### 3.3 Encryption (ISO 32000-1 §7.6, ISO 32000-2)

| Item | Wave | Notes |
| --- | --- | --- |
| Standard security handler, Rev 2–4 (RC4 / AES-128) | P6.1 | Password open in Studio and the engine |
| AES-256 (Rev 5/6, Acrobat X+ / PDF 2.0) | P6.3 / P6.6 | Password open, Unicode preparation, Revision 6 permission validation, and cleartext metadata |
| Empty user password / owner-only | P6.1 | Studio opens automatically when the empty user password is accepted |
| Permissions flags (print, copy, modify, annotate) | P6.1 | Studio checks copying and distinguishes no printing, low-resolution printing, and full-quality printing. Encrypted documents are read-only until encrypted writing is supported |
| Public-key (PKCS#7) encryption | Later | Typed unsupported |
| Write encryption of a new or incremental file | P6.6 | Optional; not required for annotation save if the source was unencrypted |
| Certificate / custom handlers | Out | |

Never execute PDF JavaScript. Never follow `/Launch` automatically.

Open an encrypted PDF normally. A password prompt stays open after an
incorrect attempt and can be canceled to return to the previous work.
**Save As** preserves the encrypted bytes. **Document properties → Details**
shows the security revision and the document's declared restrictions.
**File → Print…** respects the PDF's printing permission. With low-resolution
permission, choose the pages in preview and send an image-only job at up to
150 DPI. The raster uses the page's rotated crop and physical dimensions,
including /UserUnit. Print-layer usage and printable annotation appearances
are applied to the preview and job. Preparation can be stopped between pages.
The spool contains page images and generic job metadata. The vector spool
requires full-quality permission.
Independently generated qpdf fixtures cover all three print permissions,
including a rotated, cropped, two-page low-resolution PDF.
[Adobe Acrobat printing permissions](https://helpx.adobe.com/acrobat/desktop/protect-documents/protect-with-passwords/restrict-printing-editing-and-copying-pdfs.html)
[ISO 32000-2 encryption corrections](https://pdf-issues.pdfa.org/32000-2-2020/clause07.html)

### 3.4 Graphics and text (ISO 32000-1 §8–9)

Content-stream interpreter produces a **display list** (device-independent
ops), not a Flutter Scene.

**Must interpret (P6.2):**

- Graphics state: `q`/`Q`, `cm`, `w`, `J`, `j`, `M`, `d`, `ri`, `i`, `gs`
- Path construction + painting: `m`, `l`, `c`, `v`, `y`, `h`, `re`, `S`, `s`, `f`, `f*`, `F`, `B`, `B*`, `b`, `b*`, `n`
- Clipping: `W`, `W*`
- Color: `g`/`G`, `rg`/`RG`, `k`/`K`, `cs`/`CS`, `sc`/`SC`/`scn`/`SCN`
- Color spaces: `/DeviceGray`, `/DeviceRGB`, `/DeviceCMYK` (ICC-less CMY→RGB), `/ICCBased` (use `/N` as Gray/RGB/CMYK; **no** ICC apply)
- XObjects: `/Image` (JPEG, Flate+Predictor RGB/Gray, `/SMask`), `/Form` (nested content)
- Text: `BT`/`ET`, `Tm`, `Td`, `TD`, `T*`, `Tc`, `Tw`, `Tz`, `TL`, `Tr`, `Ts`, `Tf`, `Tj`, `TJ`, `'`, `"`
- External graphics state from `/ExtGState` (line params, `ca`/`CA`, `BM` subset: Normal, Multiply, Screen)
- Inline images (`BI`…`EI`) for small images

**Should interpret (P6.4–P6.5):**

- Soft masks (`/SMask`) on Flate RGB/Gray and supported gray/RGB JPEG XObjects compose in-engine; `softMaskJpeg` remains for legacy host JPEG paths. Transparency groups: honor nested Form only
- Shadings (`sh`) Type 2 axial + Type 3 radial strips (landed). Type 1/2/3 patterns stay unsupported
- Type 3 fonts (bitmap `CharProcs`, landed)
- Optional content (`/OCProperties`, `BDC`/`EMC` with `/OC`) — `PdfFile.setLayerVisible` / editor toggle (landed)

**Typed unsupported (paint placeholder or skip, never invent geometry):**

- 3D / RichMedia / Sound / Movie
- Reference XObjects (`/Ref`)
- PostScript XObjects

### 3.5 Fonts (ISO 32000-1 §9)

| Kind | Wave | Role |
| --- | --- | --- |
| Type 0 / CIDFont Type 2 + `/FontFile2` (glyf) | P6.2 | Primary; reuse `SfntParser` / `OfficeFontSet` |
| Simple TrueType + WinAnsi / MacRoman / PDFDocEncoding | P6.2 | |
| `/ToUnicode` CMap | P6.2 | Extract, find, copy, search |
| `/ActualText` (marked content) | P6.3 | Landed: overrides extract/copy; glyphs still paint |
| CIDFont Type 0 + `/FontFile3` (CFF/OTF) | P6.4 | Raw CFF wrapped as OTTO for the host (`PdfCffHost`). Engine does not rasterize CFF |
| Type 1 / MMType1 + `/FontFile` | P6.4 | PFB stays host-unsupported (no wrap) |
| Type 3 | P6.5 | |
| Standard 14 (Times, Helvetica, Courier, Symbol, ZapfDingbats) | P6.2 | Metric tables shipped as data in-engine (no Flutter) |

Missing glyph → `.notdef` / tofu in the display list, never a thrown error
during paint.

### 3.6 Document structure and navigation

| Feature | Spec | Wave | Viewer | Editor |
| --- | --- | --- | --- | --- |
| Page tree + inherited `/Resources`, `/MediaBox`, `/Rotate` | §7.7.3 | P6.2 | Yes | Yes |
| Boxes: Media, Crop, Bleed, Trim, Art | §14.11.2 | P6.2 | Crop for paint; others queryable | Same |
| Page labels (`/PageLabels`) | §12.4.2 | P6.3 | Status / outline | Yes |
| Outlines (`/Outlines`) | §12.3.3 | P6.2 | Jump | Edit titles/targets in P6.5 |
| Named destinations | §12.3.2.3 | P6.2 | Resolve GoTo | Yes |
| Viewer preferences | §12.2 | P6.3 | `PdfFile.viewerPrefs` (direction, fit, hide chrome) | Honor |
| Document info + XMP | §14.3 | P6.1 | Read | Edit Info/XMP in P6.5 |
| Tagged PDF / StructTreeRoot | §§14.7–14.9, PDF/UA | P6.6 | Bounded tag parser, reading-order pane, and explicit reading-order copy | Preserve the tag tree in incremental updates |
| Article threads, collections | — | Out / later | | |

### 3.7 Annotations (ISO 32000-1 §12.5)

Markup and navigation annotations are the **editor’s primary mutation
surface**. Content-stream rewriting is **not** a P6 goal.

| Subtype | Wave | Viewer | Editor |
| --- | --- | --- | --- |
| `/Link` (URI, GoTo, GoToR) | P6.2 | Hit + callback | Same + create/edit |
| `/Text` (sticky note) | P6.3 | Show icon + popup text | Create/edit/delete |
| `/FreeText` | P6.3 | Paint `/AP` or generate | Create/edit |
| `/Highlight`, `/Underline`, `/Squiggly`, `/StrikeOut` | P6.3 | Paint quad points | Create from text selection |
| `/Ink`, `/Square`, `/Circle`, `/Line`, `/Polygon`, `/PolyLine` | P6.3 | Paint | Create/edit |
| `/Stamp`, `/Caret`, `/Stamp` (custom appearance) | P6.4 | Paint `/AP` | Create |
| `/Caret`, `/FileAttachment`, `/Sound` | P6.5 / later | Icon | Optional |
| `/Widget` | P6.4 | See forms | See forms |
| `/Popup` | P6.3 | Owned by parent | Same |
| `/Watermark` (annotation or OCG) | P6.5 | Paint | Optional |
| `/PrinterMark`, `/TrapNet`, `/3D` | Out | | |

Every created annotation **must** have an appearance stream (`/AP /N`) we
generate, so Adobe/LibreOffice show the same ink. Incremental save must
preserve unknown annotation keys.

The Annotate ribbon offers highlight, underline, strikeout, and squiggly
markup for the current text selection. CrispOffice shares vector appearances
between editing, saving, and printing for these marks, ink, notes, squares,
and circles. Existing appearances are reused. Standalone markup is painted
in page coordinates even when the page content leaves a transform or clip
active. New annotations print by default. Existing Hidden and NoView flags
are respected.

### 3.8 Interactive forms (ISO 32000-1 §12.7)

| Item | Wave | Notes |
| --- | --- | --- |
| AcroForm catalog, `/Fields` tree, `/NeedAppearances` | P6.4 | |
| `/Tx` (text, multiline, password, comb) | P6.4 | Custom IME on the PDF canvas — not `TextField` |
| `/Btn` (checkbox, radio, push) | P6.4 | |
| `/Ch` (combo, list) | P6.4 | Host chrome may draw the dropdown **outside** the page; the value is written to the field |
| `/Sig` | P6.6 | Display existing appearance. macOS Studio checks eligible detached CMS signatures and reports certificate trust separately |
| Calculate / validate / format JS | Never | Do not run JS. Optional host callback for “field changed” |
| XFA (`/XFA`) | Out | Deprecated; `PdfAcroForm.hasXfa` only — extract nothing |
| FDF / XFDF import-export | P6.5 | |

Filling a form is an editor feature. The viewer may show field appearances
and, in `selecting` mode, copy field values — it does not commit new values.

### 3.9 Conformance families (honest scope)

| Family | Spec | Stance |
| --- | --- | --- |
| **PDF/A-1b, A-2b, A-3b** | ISO 19005 | Writer already emits *oriented* extras. Reader: detect profile from XMP/OutputIntent; **do not claim certification**. Incremental save of a PDF/A file must not strip OutputIntent/XMP; adding annotations may make the file fail a validator — document that. |
| **PDF/A-2u / A-3u** | Unicode mapped text | Follows ToUnicode work in P6.2 |
| **PDF/UA-1 and UA-2** | ISO 14289 | Inspect declared profiles and basic file-level requirements, expose tagged reading order. Authoring and conformance validation remain separate |
| **PDF/X** | ISO 15930 | Out of core (print prepress). Boxes and OutputIntent remain readable |
| **PDF/E, PDF/VT** | — | Out |
| **PAdES / ISO 32000 signatures** | ETSI | P6.6 verify; create later |

---

## 4. What already exists (do not break)

| Existing | Keep doing |
| --- | --- |
| `PdfDocument` + `PdfPage` + `PdfCanvas` | OOXML → PDF 1.7 compile |
| `OfficePdfExport` | Word / sheet / slide / notes pages |
| `PdfReportBuilder` | Direct PDF reports |
| `PdfSaveOptions` (`pdfA`, `tagged`) | Writer-only flags |
| `OfficeFontSet`, glyf subset, `/SMask` on export | Shared **font/image primitives** may be *called* from the reader; types stay in `src/fonts` and `src/pdf` writer files |
| Flate codec | Shared |

**Forbidden:** renaming writer types, routing Office export through `PdfFile`,
or putting parse state on `PdfDocument`.

### 4.1 Naming

| Name | Package | Meaning |
| --- | --- | --- |
| `PdfDocument` | engine (existing) | Compiler / in-memory write job |
| `PdfFile` | engine (new) | Opened PDF (COS + page tree + annots + forms) |
| `PdfOpenPayload` | engine (new) | Isolate result: file + display lists |
| `PdfDisplayList` | engine (new) | Per-page paint ops + text + links |
| `PdfViewerController` | editor (new) | Load, zoom, selection, find, follow link |
| `PdfEditorController` | editor (new) | Extends viewer + mutations + save |
| `QudsPdfViewer` | editor (new) | Embeddable view/select surface |
| `QudsPdfEditor` | editor (new) | Embeddable edit surface |
| `RenderPdfCanvas` | editor (new) | Shared `RenderBox` |

Optional library (keeps the default engine export lean until P6.2 is solid):

```dart
import 'package:quds_office_engine/pdf_file.dart';
```

Promote selected types onto `quds_office_engine.dart` only when the public
surface is stable (end of P6.2).

---

## 5. Architecture

```text
Uint8List
    │
    ▼
PdfCosReader ── incremental xref ── PdfFile (COS graph)
    │
    ├── PdfSecurity.open(password?)
    ├── PdfPageTree
    ├── PdfOutline
    ├── PdfAnnotStore
    └── PdfAcroForm
    │
    ▼
PdfInterpreter ── PdfDisplayList[]   (pure Dart)
    │
    ├── OfficeTextExtractor / OfficeFind / OfficeTextStats
    ├── OfficePrint (range → replay list or pass-through bytes)
    └── isolate: OfficeIsolateOpen.pdf / OfficeIsolateSave.pdf
    │
    ▼
RenderPdfCanvas (Flutter, editor package only)
    ├── QudsPdfViewer   (viewing | selecting)
    └── QudsPdfEditor   (editing)  ── incremental save ── Uint8List
```

Host chrome (ribbons, outline pane, find pane, properties) stays in the host
or studio example — same rule as Word.

### 5.1 Engine package layout (new)

```text
packages/quds_office_engine/lib/
├── pdf_file.dart                         public open/save/display API
└── src/pdf/file/
    ├── cos/
    │   ├── pdf_cos.dart                  PdfCosNull, Bool, Int, Real, Name,
    │   │                                 String, HexString, Array, Dict, Ref
    │   ├── pdf_cos_reader.dart           tokenizer + parser
    │   ├── pdf_xref.dart                 table + stream + incremental
    │   ├── pdf_objstm.dart
    │   └── pdf_repair.dart               startxref scan, damaged xref
    ├── crypto/
    │   └── pdf_security.dart             standard handler
    ├── decode/
    │   └── pdf_filters.dart
    ├── model/
    │   ├── pdf_file.dart
    │   ├── pdf_page_tree.dart
    │   ├── pdf_resources.dart
    │   ├── pdf_annot.dart
    │   ├── pdf_form.dart
    │   └── pdf_outline.dart
    ├── interp/
    │   ├── pdf_interpreter.dart
    │   ├── pdf_display_list.dart
    │   └── pdf_font_load.dart
    ├── text/
    │   ├── pdf_tounicode.dart
    │   └── pdf_extract.dart
    └── io/
        ├── pdf_incremental_save.dart
        └── pdf_isolate.dart              hooks for OfficeIsolateOpen.pdf
```

Writer files (`src/pdf/pdf_document.dart`, `office_pdf_export.dart`, …)
**do not move**.

### 5.2 Editor package layout (new)

```text
packages/quds_office_editor/lib/src/
├── editor_pdf/
│   ├── render_pdf_canvas.dart            shared RenderBox
│   ├── paint_pdf_display_list.dart       Dart list → Canvas
│   └── pdf_annot_handles.dart
└── embed/
    ├── pdf_controller.dart               viewer + editor controllers
    └── (office_editors.dart exports QudsPdfViewer / QudsPdfEditor)
```

---

## 6. Engine functions (complete set)

All of these are in-scope for Phase 6. Waves assign **when**, not **whether**,
unless marked Later / Out.

### 6.1 Open and repair

- `PdfFile.open(Uint8List, {String? password})`
- `OfficeIsolateOpen.pdf` + progress stages: `xref`, `decrypt`, `pages`, `display`
- Detect linearized / incremental / hybrid xref
- Repair: scan last `startxref`, rebuild xref from `obj` markers when the
  table is truncated (same honesty as OOXML repair)
- Typed errors: `PdfOpenError.badHeader`, `.badXref`, `.encrypted`,
  `.wrongPassword`, `.unsupportedFilter`, `.unsupportedHandler`

### 6.2 Query

- Page count, per-page boxes, rotation, labels
- Outlines as a typed tree (`PdfOutlineNode`)
- Embedded files (`/EmbeddedFiles` name tree) — list + extract bytes (P6.5)
- Document Info + XMP (read P6.1; write P6.5)
- Permissions and encryption metadata (never log the password)

### 6.3 Display list

- `PdfFile.displayList(int pageIndex)` / `displayLists()`
- Ops: fill/stroke path, clip, text run (font id, matrix, glyphs, fill),
  image blit, form xobject instance, link/annot hotspot, optional-content mark
- Coordinates: PDF user space, origin bottom-left in the model; the editor
  flips Y once at paint time
- Rotation applied in the list builder so the viewer sees upright pages

### 6.4 Text

- Extract page / document text (`OfficeTextExtractor` gains `kind: pdf`)
- Reading order: structure tree if tagged, else display-list Y/X cluster
- Find / replace **in extractable text**: find is P6.2; **replace** of page
  content is **Out** (would rewrite streams). Replace of *annotation* /
  *form* values is in-scope
- `OfficeTextStats` for PDF (pages, words, characters)
- Copy: Unicode via ToUnicode / ActualText; selection ranges are
  `(page, runIndex, start, end)` — not `dynamic` maps

### 6.5 Navigation and actions

In Studio, **View → Navigation** provides first, previous, next and last page
controls, plus **Previous view** and **Next view**. History restores the page,
zoom and scroll position of explicit jumps through bookmarks, links, search
results and page controls. Continuous scrolling and page snapping leave
history alone. On macOS use Command+[ and Command+]. On Windows and Linux use
Alt+Left and Alt+Right.

Use **Go To…** or F5 to enter a page label, physical page number or named
destination. Label mode checks printed labels first and lists the matching
physical pages when a label occurs more than once. Physical numbers accept
Arabic-Indic and Eastern Arabic-Indic digits. In label mode, a signed offset
such as `+3` or `−2` moves from the current page. The dialog also offers
first-page and last-page buttons. Named destination mode lists searchable
targets from both the name tree and the legacy destination table.

Local fragments such as `#page=3&zoom=125,40,70`, `#page=3&view=FitH,20`,
`#page=3&viewrect=40,70,100,150`, and `#nameddest=…` work in Go To. Offsets
follow the displayed page after cropping and rotation. Right-click a
thumbnail or bookmark to copy a page number, label, or page fragment.
Bookmark actions also copy the title and, when representable, a fragment
that includes its view. [PDF fragment parameters](https://www.rfc-editor.org/rfc/rfc3778.html#section-3)

The outline honors the source's initial expansion state and builds visible
rows on demand. Page previews retain their aspect ratios in uniformly sized
rows so moving to a distant page avoids measuring intervening thumbnails.
Scrolling within one page updates the viewer independently of Studio's ribbon
and status controls. Inserting a page or deleting an earlier page preserves
the view on the same surviving page. Deleting the active page moves to the
next page, or to the previous one at the end of the document. Structural
edits retire search hits and selections tied to the old page order.
Internal destinations handle crop and rotation on both axes, including XYZ
zoom and rectangle fit. Content-fit destinations use the crop box when
content bounds are unavailable.
[ISO 32000-1 destination modes](https://opensource.adobe.com/dc-acrobat-sdk-docs/standards/pdfstandards/pdf/PDF32000_2008.pdf#page=374)

In PDF editing mode, **View → Bookmarks and numbering** adds a bookmark or
opens page numbering. Command+D on macOS and Ctrl+D on Windows and Linux open
the bookmark editor. A bookmark can capture the current view, jump to a
physical page, or serve as a heading. Existing bookmarks keep their target
when you rename them. From a bookmark's menu you can edit its target, add a
child, change its order or nesting, or delete its branch. **Find bookmarks**
matches titles and target page labels or physical page numbers. Enter
opens a single matching destination. Ancestors stay visible, and renaming an
authored branch preserves its expansion.

**Page numbering** changes the displayed labels for an inclusive page range.
Choose decimal, Roman, alphabetic, or fixed labels, with an optional prefix and
starting number. The same dialog can restore physical numbering for a range.
The labels feed **Go To**, the page previews, and the status bar.

Undo and Redo cover bookmark and label changes. Save appends a PDF revision
containing the edited navigation metadata, leaving the original page streams
intact. Editing these fields requires an unencrypted PDF with modification
permission and without a certification signature that protects the catalog.

Resolve, do not execute unsafe actions:

| Action | Engine | Viewer |
| --- | --- | --- |
| `/GoTo` in-doc | Resolve page + dest | Jump + scroll |
| `/URI` | Return URI | `onFollowLink` |
| `/GoToR` | Return file + dest | Host opens |
| `/Named` | Resolve | Jump |
| `/Launch`, `/ImportData`, `/JavaScript`, `/SubmitForm` | Typed ignore / host | Never auto |

#### Document properties

Open **File → Document properties…** or choose **Properties** from the PDF
canvas menu. On macOS press Option+Command+I. On Windows and Linux press
Ctrl+Alt+I. Details shows the effective PDF version, original byte size,
declared profiles, permissions, and the active page’s label, rotation, and
physical dimensions. Visible dimensions include cropping and rotation.
Copy details and Copy XMP honor the PDF copy permission.
In editing mode, change the title, author, subject, keywords, creator
application, or default document language. Reset restores the values shown
when the dialog opened. Apply focuses the first invalid field or makes a
single undoable change. Save appends a PDF revision and keeps unrelated
metadata and the original page streams.

The engine updates the PDF information dictionary and corresponding document
XMP properties. It writes the default language to the catalog. Encryption,
certification, and unreadable metadata may make the dialog read-only.
[PDF 32000-1 document metadata](https://opensource.adobe.com/dc-acrobat-sdk-docs/standards/pdfstandards/PDF32000_2008.pdf#page=557)

### 6.6 Print

- `OfficePrint` for PDF: page range, copies
- Default: replay display lists through the **existing writer** (new
  `OfficePdfExport.pdfFile`) so print looks like the viewer
- Pass through unencrypted PDF bytes for full-document output at original
  settings.
- Prepare restricted jobs as opaque images up to 150 DPI. Keep interpretation
  and compression in one desktop worker and rasterize one page at a time.
  Send the completed spool to the system print panel.

### 6.7 Save

| Mode | When | Behavior |
| --- | --- | --- |
| Incremental | Default after annotate/fill | Append new objects + xref; preserve original bytes and existing signatures as much as ISO allows |
| Full rewrite | Host opt-in / linearized request | New 1.7 file from COS graph; **drops** byte-identical signatures |
| No-op | Viewer | `saveBytes` is not on the viewer controller |

If permissions forbid modify/annotate, save fails with a typed error unless
the host passed `PdfSavePolicy.ownerOverride` after a successful owner
password.

### 6.8 Mutualisation with Office

- `OfficeFind.inPdf` / extract / stats / print follow existing Office helpers
- Do **not** invent a second BiDi stack: PDF paint uses the file’s glyph
  positions; extract uses Unicode. Shaping is only needed when the **editor**
  generates a FreeText / form appearance in a complex script (reuse
  `uax9_bidi` + Arabic shaping)

---

## 7. Viewer functions (complete set)

`QudsPdfViewer` + `PdfViewerController`.

Modes: `viewing` (pan/zoom/follow-link as host decides), `selecting` (text
selection + copy). No IME. No `saveBytes`.

| Function | Detail |
| --- | --- |
| Open | `fromBytes` / `loadBytesAsync` + password + isolate + progress |
| Pages | Stacked pages, side gutters, horizontal pan (same idea as Word landscape) |
| Zoom | Wheel + API; min/max like `VirtualViewport` |
| Fit | Width, page, actual size |
| Rotate view | View-only rotate without rewriting `/Rotate` |
| Navigation | Page number, outline jump, named dest, link hit-test |
| Selection | Glyph/run hit-test; multi-page drag; copy Unicode |
| Find | Highlight hits; next/prev; `OfficeFindOptions` (case, whole word) |
| Annot display | Paint `/AP` or engine fallback for markup we understand |
| Form display | Paint widget appearances; read-only |
| Layers | Toggle OCG when present (P6.5) |
| Night / theme | Recolor chrome only; page contents stay faithful unless host asks for a paper color |
| Print | Delegate to engine print |
| Errors | Undecoded image / font → placeholder box, not a gray ErrorWidget |
| Direction | Canvas chrome follows `OfficeSurfaceConfig.textDirection`; page content follows the file |

Host slots: `toolbarBuilder`, `statusBarBuilder`, optional outline/find
builders — same pattern as `QudsWordEditor`.

---

## 8. Editor functions (complete set)

`QudsPdfEditor` + `PdfEditorController` **extends** the viewer controller
(one canvas, one selection model).

### 8.1 In scope (Phase 6)

- All viewer functions
- Create / move / resize / delete markup annotations listed in §3.7
- Edit sticky-note contents and FreeText (custom IME)
- Highlight from a text selection (quad points from the display list)
- Ink with pressure-less polyline; optional stylus if Flutter delivers it
- Stamp from a small built-in set + host-provided image bytes
- Fill / reset AcroForm fields; regenerate `/AP`
- Insert / delete / rotate **pages** by rewriting the page tree (P6.5);
  incremental when possible
- Merge: append pages from another `PdfFile` (P6.5)
- Extract pages to a new `PdfFile` (P6.5)
- Studio page organizer for composing and extracting a separate PDF from
  selected pages across files
- Undo / redo of editor mutations (command pipeline, like Word)
- Clipboard: copy text; paste text into FreeText / text fields only
- `saveBytes()` incremental by default
- **Redact PDF…** reviews and burns content removal into a separate
  raster PDF on macOS (P6.6).

### 8.2 Local OCR in CrispOffice

On Apple silicon, open a PDF and choose **Recognize text** from the File or
Review ribbon. Choose an installed model and enter page numbers or a range.
An empty range scans the whole document. The command reuses selectable text
when present, with an option to OCR those pages as images as well. Cancellation
retains completed pages. The result can be selected, copied, or saved as UTF-8
text. The current PDF and its save state are preserved.

**Manage OCR models** opens the shared Downloads manager filtered to the
OCR packages. The manager verifies downloaded files and can remove them
from application storage. The 11.9 MB PP-OCRv6 package pairs its Tiny
detector with the Small recognizer. The Tiny recognizer's F16 and Q8 exports
both missed printed-text acceptance fixtures in the bundled runtime.
PP-OCRv6 Medium pairs the Medium recognizer with the shared Small detector
for an on-demand printed-text option under 44 MB. The PDF picker offers
packages below 400 MB. The choice for one PDF does not change Mail's
selected model.
[Paddle detector weights](https://huggingface.co/cstr/PP-OCRv6-tiny-det-GGUF/tree/ea48411f2f3ee9fc72578ddfebec57515a587ed1),
[Paddle recognizer weights](https://huggingface.co/cstr/PP-OCRv6_medium_rec-GGUF/tree/c67c83efd46f8efc4a0183fc26afbc06b6235ae7).

TrOCR Small Handwritten recovered the reference line in a scanned PDF
fixture. The unresolved upstream commercial-use question about the IAM
training data keeps that model out of the Downloads catalog.
[Upstream issue](https://github.com/microsoft/unilm/issues/1620).

The worker processes a temporary snapshot one page at a time and removes
the temporary file after completion or cancellation. **Save searchable PDF**
appends an invisible Unicode text layer to a copy. Existing page content,
links and document metadata are carried through the original PDF revision.
Only recognized lines with positions are added, and regions with existing
selectable text are skipped. The source stays open and can be saved separately.

The OCR layer uses measured whitespace gaps for word placement when the
recognized words align with the scan. The baseline uses the detected
quadrilateral and corrects residual tilt when the ink supports it.
Ambiguous gaps and right-to-left text use line
placement. For clearly separated columns, the OCR transcript and PDF text
stream follow column order and retain spanning headings and footers.

Clearly ruled scanned tables are read across each row. OCR preserves empty
cells and tabs in the transcript. **Save TSV…** exports one detected table as
a UTF-8 TSV file. **Save XLSX…** exports one detected table as a spreadsheet
and keeps its recognized values as text, including leading zeros. The searchable
PDF carries the recognized cells in row order with their page positions.

Aligned borderless tables use the same export when the scan has a recurring
numeric column. **Include text-only borderless tables** also accepts aligned
text columns on the selected pages. A single sparse row inside a detected
table retains its empty cells. OCR needs distinct text regions and visible
column gaps to infer cells.

Ruled tables can also contain rectangular merged cells. OCR uses the visible
internal separators to identify horizontal and vertical spans. TSV places
the merged cell's text in its first reading-order slot and leaves the covered
slots empty. XLSX preserves the rectangular merges and the detected reading
direction. The searchable layer uses the original positions on the page.

Table detection can reconnect short breaks in straight outer rules and
interior dividers when ink survives on both sides. A missing divider can still
identify a genuine merged cell. A long or ambiguous break can leave the table
unclassified, with the recognized text still available.

The reader recognizes PDF/A declarations in XMP attributes and elements. When
a source declares PDF/A, the OCR dialog asks the user to validate its searchable
copy before archiving. The searchable copy adds a PDF revision, which can affect
certification of signed documents.

The preservation test covers PDF/A-1b, 2b, 2u, 3b, and 3u. It uses veraPDF on
an independent archival scan, on the searchable copy, and on an ordinary scan
after the same OCR write. It uses Poppler to compare the rendered page and
verify that the Unicode text is searchable, including supplementary-plane
characters. For PDF/A-3, it also compares the embedded files listed by Poppler.
The OCR writer removes NUL, U+FEFF, and U+FFFE from text before building the
Unicode map. The reports record conformance for the supplied inputs.

In the PDF editor, **File → Convert → Images to PDF/A…** combines static PNG
and JPEG scans with decoded sRGB pixels into one PDF/A-2b document. Review the
page order before converting multiple scans. Drag rows or use the arrow
buttons to reorder. You can omit pages, restore removed pages, reverse the
order, or reset the list to the original selection. The exporter decodes and
compresses one scan at a time, keeps each image's pixel dimensions, composites
transparency on white, and sizes each page at 150 dpi within PDF/A page limits.
The writer embeds the generated LittleCMS sRGB profile shared with CrispEmbed.
Input and output byte limits and the PDF page limit apply to both archive
workflows. Desktop export checks every original source path before writing,
including images omitted during review. A failed image is identified by name.
Open the archive in the PDF editor to add a searchable OCR layer.

On macOS, **File → Convert → PDF to PDF/A…** opens a visual export of the
current unencrypted PDF. Choose all pages, the current page, or physical page
ranges such as `1–3, 5`. Overlapping ranges export each page once in document
order. The exporter renders the selected rotated crop boxes and visible PDFKit
appearances over white and writes an image-page PDF/A-2b at up to 150 dpi.
Each output page keeps its physical crop dimensions.
**Keep selectable text** is on by default. It adds an invisible Unicode layer
using PDFKit's visible crop selections and their estimated word positions.
Text intersecting a redaction annotation is omitted from this layer. To
archive a redacted document, first use **Redact PDF…** and open the resulting
copy as the input for PDF/A export. **Keep links and bookmarks** is also on
by default. It preserves visible HTTP and HTTPS links,
resolvable links to pages in the same file, and the bookmark hierarchy with
its internal destinations. Link areas and bookmark positions follow the
rotated crop boxes. Links intersecting redaction annotations are omitted.
Internal links and bookmarks are mapped to the exported page numbers.
Destinations outside the selection are omitted, and their bookmark headings
can remain as groups for surviving children. Export uses one raster at a time
and reports rendering, building, choosing a destination, and saving. Stop can
cancel during snapshot loading or between pages. A cancelled save or a source
path collision preserves the prepared archive for retry. Changing the export
options discards that prepared copy. If the source document changes, reopen
the export dialog to use the current document.
Keep the source
for forms, attachments, and signatures. Open image-only pages
in the archive to add OCR. Preserving editable content in PDF-to-PDF/A
conversion, tagged archival profiles, nonrectangular layouts, and more
extensive scan damage remain roadmap items.
[PDFKit page drawing](https://developer.apple.com/documentation/pdfkit/pdfpage/draw(with:to:))
and [PDFKit text selection](https://developer.apple.com/documentation/pdfkit/pdfselection)
and [PDFKit document outlines](https://developer.apple.com/documentation/pdfkit/pdfoutline)

Visual PDF/A export preserves displayed page labels, including Roman numerals,
prefixes, and explicitly blank labels. CrispOffice shows custom labels beside
physical page numbers in previews and the status bar.
[PDFKit page labels](https://developer.apple.com/documentation/pdfkit/pdfpage/label)

**Keep document properties** carries the current title, author, subject,
keywords, creator application, and language into a newly generated PDF/A
metadata packet. Clear the option to use the source filename stem as its
title and omit those source fields.

**Recognize text** keeps completed OCR pages in document order and reports
pages it could not read. A searchable copy adds a new invisible text layer
using usable line and word positions. Signed and certified PDFs offer text
and table export. Table exports normalize line endings and preserve recognized
cell values as text in XLSX.

From the repository root, run the test with two image-only PDFs after resolving
the workspace's Dart dependencies. Use an archival scan that matches the
selected profile and a regular PDF as the ordinary input. Use a PDF/A-3 source
with an associated file to exercise attachment preservation. The test overlays
the same positioned Unicode text on each source, so it can run without OCR
weights. veraPDF and Poppler must be available to the test process.

```sh
python3 tool/office-validation/test_ocr_pdfa_live.py \
  --profile 3u \
  --archival-scan "$archival_scan" --ordinary-scan "$ordinary_scan" \
  --artifacts "$report_directory"
```

The source and its searchable copy must pass the selected PDF/A profile. The
ordinary searchable copy must produce a valid report with failed rules.
The output directory keeps the PDFs and the full reports.
[veraPDF CLI validation](https://docs.verapdf.org/cli/validation/) and
[PDF/A-2 and PDF/A-3 Unicode mapping rules](https://github.com/veraPDF/veraPDF-validation-profiles/wiki/PDFA-Parts-2-and-3-rules)

### 8.3 Out of Phase 6

- Rewriting arbitrary body text as if it were Word (reflow, edit a paragraph
  in a magazine PDF)
- Creating a PDF from scratch inside the editor (hosts already have
  `PdfReportBuilder` / OOXML export)
- XFA
- Running SubmitForm / JS
- Full prepress (PDF/X color-managed print)
- 3D, video, sound playback
- PDF-to-Office design recovery. `PdfToOffice` places each line and each JPEG/PNG in a page-anchored box, turns a ruled grid into a table, and turns vector bars, wedges, or a polyline into a chart. An outline or a dot-leader list becomes a table of contents. It does not rebuild masters, read a chart that is only a picture, or read a scanned page

---

## 9. Public API sketch (normative names)

Names are binding. Signatures may grow with optional named args; do not
rename after P6.2 ships.

```dart
// engine: pdf_file.dart
final PdfFile file = PdfFile.open(bytes, password: password);
final PdfDisplayList list = file.displayList(0);
final PdfOpenPayload payload = await OfficeIsolateOpen.pdf(bytes);

final Uint8List saved = PdfIncrementalSave.write(
  originalBytes: bytes,
  file: file,
);

// editor
final viewer = PdfViewerController.fromBytes(bytes);
final editor = PdfEditorController.fromBytes(bytes);

QudsPdfViewer(controller: viewer);
QudsPdfEditor(controller: editor);
```

`PdfEditorController.saveBytes()` is the only PDF save on controllers.
`PdfViewerController` has `loadBytesAsync`, `find`, `copySelection`,
`goToPage`, `setScale` — no mutate/save.

---

## 10. Sub-phases (do not skip)

Each sub-phase ends with tests and an honest STANDARDS update.

### P6.1 — COS + security (engine only)

- Tokenizer, objects, xref table/stream, incremental, ObjStm
- Filters: Flate (+ predictor), ASCIIHex/85, RunLength, Crypt
- Standard handler Rev 2–4
- Info dictionary read
- Tests: official small fixtures + generated writer output **round-trip
  open** (our own `PdfDocument.save` bytes must open as `PdfFile`)

**Exit:** `PdfFile.open` on unencrypted writer output; encrypted sample with
password; typed error without.

### P6.2 — Display list + viewer

- Page tree, boxes, rotate, resources
- Interpreter subset in §3.4 “must”
- Fonts: glyf CID/TTF + Standard 14 + ToUnicode
- Images: JPEG, Flate RGB/Gray + SMask
- Links + outlines
- `QudsPdfViewer` + isolate open
- Extract / find / copy / stats
- Paint via `paint_pdf_display_list.dart`

**Exit:** studio can open a typical text+image PDF; select and copy; follow
URI; zoom/pan; our exported Word PDF is viewable.

### P6.3 — Markup editor + incremental save

- Annotation model + `/AP` generation
- `QudsPdfEditor`, undo/redo
- Highlight / notes / ink / shapes / FreeText
- Incremental save; reopen in engine + LibreOffice/Adobe smoke (manual)
- Permissions honored

**Exit:** annotate, save, reopen, appearances visible in a third-party viewer.

### P6.4 — AcroForm + CFF start

- Field tree, fill, appearances
- AES-256 open (if not finished in P6.1)
- CFF/`FontFile3` **or** a documented tofu policy if still incomplete —
  STANDARDS must say which

**Exit:** fill a standard IRS-style / government AcroForm sample; save;
values persist.

### P6.5 — Document surgery and richer graphics

- Insert/delete/rotate/extract/merge pages
- OCG layers, stamp, embedded files, XFDF
- LZW, more shadings; JBIG2/JPX placeholders become decoders or stay typed
- Bookmark editing, page numbering, and Info/XMP document properties are
  available in Studio.

**File → Organize pages…**, the PDF View ribbon, and the page preview context
menu open the visual organizer. Select pages with the grid or enter page
ranges such as `1–3, 5`. Drag, move the selection to either end, or reverse
the selected pages in their existing slots. Home, End, Page Up, and Page
Down navigate the grid. Enter or the platform Save shortcut creates the
copy from the grid.

Rotate, duplicate, or remove pages, insert A4 blanks, and add PDFs after the
last selected page. On desktop, imports are read as streams and validated
before entering the arrangement. Individual PDFs are limited to 256 MiB.
Hover over an import warning for the reason for each failed file. The
preview worker prioritizes recent viewport requests and keeps up to 36
previews. The active PDF reuses the editor's page display lists.

The organizer has separate undo and redo. Save the arrangement or extract
the selected pages as a separate PDF while the active document keeps its
edits, view, and history. Retrying an unchanged export reuses its prepared
copy. The export protects each source file from overwrite, including paths
that refer to the same file.

`PdfToolbox.organize` copies page content, fonts, images, boxes, and markup
without rasterizing. Custom page labels follow their pages and ordinary
numbering follows the new order. Local links and bookmark destinations are
updated to the new page positions. Targets removed from the arrangement are
dropped. Links to the same page follow each duplicate, and references from
other pages use the first copy. The output carries standard document fields
from the active PDF. The new catalog omits source document attachments,
tagged structure, and PDF/A claims. Page removal is a layout operation.
Use **Redact PDF…** for sensitive content removal.

Assembled copies preserve supported AcroForm fields and their widget
appearances, including field values and inherited field properties. Removing
a page prunes its widgets. Duplicate widgets share the same field value;
matching field names from different PDFs remain independent. **Form fields…**
in View or Insert edits text, checkboxes, radio buttons, and single choices.
Search matches the field name and the form author's alternate label. Editable
combo boxes offer their preset choices and accept typed values. Reset a field
or the entire form to the valid PDF defaults or permitted empty states. Edits
preview in the document and apply as one undoable operation. Multiple choice
values are carried through the organizer.

The XFDF API accepts nested field names, namespace-qualified XML, and escaped
or CDATA values. Password fields are excluded from exchange. Legacy XFDF from
CrispOffice can still be imported. The annotation subset includes notes,
basic shapes, ink and text markup using the exported rectangles. XFA, signatures, scripted
or calculated fields, and rich-text fields remain outside the organizer's
supported scope. The organizer requires unencrypted input.

Layered copies retain optional-content groups, membership, configurations,
visibility defaults, and local layer-toggle links. **Layers…** in View offers
the document default and authored alternate configurations. The panel respects
the configured order, shows named groups and sublayers, and searches their
labels. Locks and radio groups follow the active configuration. Reset restores
the states established when that configuration was selected. Switching or
resetting the view leaves the saved PDF and undo history intact.

The engine uses matching layer intents for rendering. It applies supported
static View rules on configuration activation and Print rules when building
the print display list. Zoom, language, and visible-page layer filtering
remain roadmap items.
[PDF 1.7 optional content and interactive forms](https://opensource.adobe.com/dc-acrobat-sdk-docs/standards/pdfstandards/pdf/PDF32000_2008.pdf)

The separate **PDF tools** dialog supports range-driven jobs, including split,
crop, numbering, and watermarking. Desktop input parsing and assembly run in
worker isolates. Multi-file results can be saved together in a fresh folder,
and opening a result asks before replacing an active document with unsaved edits.

Page ranges and reorder accept Arabic-Indic digits and pasted en dashes.
Crop measurements follow the visible edges after rotation. Watermarks,
headers, footers, and Bates labels follow that same orientation and use
isolated resources so the original page keeps its fonts, clipping, and paint.
The default font accepts WinAnsi text. Embedded stamps retain authored text
for extraction.

**Exit:** merge two files; toggle a layer; export XFDF.

### P6.6 — Conformance, redact, signatures

**View → Reading order** opens a text pane beside the PDF. Follow the
document's tags, or limit the view to the current page or headings. The
search field matches text, role labels, and page labels or physical page
numbers. Enter and Shift+Enter jump to the next or previous matching text
in the PDF, and Escape clears the focused search field. Select text in a
block or use its menu to copy the whole block or jump to its page position.
The pane indicates when it uses page-level fallback text. **Copy in reading
order** in the PDF canvas menu follows the tags for the selected text.
Copy commands respect the PDF's copy permission.

The reader resolves scoped marked-content references, annotation links,
role mappings, inherited language, alternate text, and ActualText. It
skips artifacts in tagged reading order, falls back to remaining page text
for incomplete coverage, and reports a truncated tag tree. An authored
replacement is used in selection copy when the full mapped span is selected.
Reading order follows existing page visibility and pending applied content
removal. Visual annotations and a reading view leave source content intact.
[PDF Association Tagged PDF guide](https://pdfa.org/resource/tagged-pdf-q-a/)

**Document properties → Standards** reports PDF/A and PDF/UA declarations
and limited file-level findings. It recognizes profile identification by
its namespace and leaves prescribed-prefix, page-content, and human checks
to external validation. After saving edits to a file with identification
metadata, Studio prompts for revalidation in the status message. veraPDF
can independently check machine-testable requirements. Semantic correctness
such as whether tag order matches the intended reading order needs review.
[veraPDF validation scope](https://docs.verapdf.org/validation/)

- Validate reading order on more real-world and primarily image PDFs.
- Author and repair PDF tags, including accessible alternatives and roles.
- AES-256 Revision 6 password opening qualified against qpdf fixtures.
- Low-resolution printing for protected PDFs through a bounded raster spool. Qualify print color management and physical printer behavior on representative hardware.
- Optional write encryption
**Document properties → Signatures** on macOS verifies eligible single-signer
detached CMS signatures. It checks that the ByteRange gap matches the
physical Contents token before Security.framework receives the signed bytes.
The tab reports the cryptographic result and the current macOS certificate
trust separately, with network fetching disabled.

A signature in an incremental PDF can be verified against an earlier
revision if its signed endpoint is linked by the file's cross-reference
history and its field and signature dictionary resolve in that revision.
The result names the field as it appeared in the signed revision and
explicitly scopes verification to that revision. Later updates are outside
the check.

After CMS verification, Studio can read DocMDP certification permissions
and FieldMDP locks from the signed revision. It compares supported saved
AcroForm values and decoded content streams on pages that exist in both
revisions. Findings identify restricted fields that changed or were removed
and certified pages whose content streams differ. The comparison covers
the two endpoints. Annotation changes, template instantiation, resource
changes, and changes reverted in intermediate revisions remain outside this
partial review.

Encrypted files, hybrid cross-reference histories, historical signatures
removed from the open form, trusted timestamps, online revocation,
PAdES profile validation, and signature creation remain open. The SDK's
legacy `PdfFile.signatures` digest status stays available for existing
callers. Use `signatureInputs()` and each input's signed endpoint for host
verification.
[PDF 2.0 signature and ByteRange corrections](https://pdf-issues.pdfa.org/32000-2-2020/clause12.html)

[Apple CMS verification](https://developer.apple.com/documentation/security/cmsdecodercopysignerstatus%28_%3A_%3A_%3A_%3A_%3A_%3A_%3A%29)
[RFC 5652 Cryptographic Message Syntax](https://www.rfc-editor.org/rfc/rfc5652.html)
**File or Review → Redact PDF…** opens the redaction review for an
unencrypted PDF on macOS. Drag rectangles on the page preview, or seed marks
with **Redact selected text…** in the canvas menu or **Redact search matches…**
in Find. The text commands propose whole intersecting text runs. Review those
rectangles before exporting. Select a mark in the list to locate its rectangle
on the preview. The mark menu can clear the editable marks on the current
page, and undo and redo restore edits across pages. Source marks stay locked.
The page field accepts physical numbers, unique labels and signed offsets.
The marked-pages menu shows counts and labels. Alt+Page Up and Alt+Page Down
(Option on macOS) jump between marked pages.

The preview and export use the same PDFKit rendering path with the default
layer visibility and annotation and form-widget appearances omitted. The
export paints the approved rectangles into opaque pixels and builds a fresh
image-only PDF at up to 150 DPI. Selectable text, source metadata, attachments,
interactive objects, and signatures are omitted. The source and its pending
edits stay open. The destination must be a different file.

The SDK's `PdfRedactMode.removeContent` queues regions. Ordinary save and page
grafting reject queued redactions. Use the reviewed raster workflow to apply
them. Vector-preserving redaction, sanitized searchable output, and a
cross-platform renderer remain open.

**Exit:** STANDARDS updated; no silent PDF/A claim.

### P6.7 — Polish

- Studio PDF workspace (File / View / Annotate / Form)
- `OfficeStrings` entries (English + existing locale table)
- Pana/doc comments, README sections for engine + editor
- PDF scrolling shares the Documents scroll motion for coarse wheel input and
  keeps precise input at its original resolution. Indexed page geometry limits
  layout and painting to the visible range, and the canvas repaints independently
  of Studio chrome. A bounded page raster cache waits for fonts and image
  decoding before storing a page.
- Scroll regression tests use a 4,096-page document in both stack directions.
  The Studio demo test samples all three page 7 gradients in the main view and
  thumbnail.
- Native PDF raster decoding converts large raw images and applies large JPEG
  soft masks on a shared worker queue. The canvas cancels obsolete image work
  and discards late results after a page leaves view. Raw and encoded images
  honor the output pixel budget, including very wide or tall rasters.
  In the paired Flutter test with a 7.2-megapixel JPEG and a soft mask, the
  median longest gap in a 2 ms UI-isolate timer fell from 205 ms to 26 ms.
  End-to-end image-ready time changed from 281 ms to 331 ms in that run.
- A thumbnail limits each decoded image and mask to 1 Mi pixels, and changing
  its source keeps unseen pages deferred until paint. Canvas and thumbnail
  image keys include alpha interpretation and the mask, so identical bytes
  can appear with distinct transparency. Protected printing decodes repeated
  placements of the same image once per page.
- The canvas retains image and font discovery results for the 24 most
  recently used pages. Repainting a page reuses its asset list instead of
  scanning all paint commands again.
- A document caches recent decoded image XObjects by source and opacity. Pages
  that reuse a picture share the same sample buffer and the canvas can reuse
  its decoded GPU image. The cache holds up to 48 entries and 32 MiB of
  samples. Placement, clipping and graphics state still come from each page.
  A ten-page AOT fixture with one shared 960 × 640 image and soft mask reduced
  unique decoded sample storage from 23.4 MiB to 2.34 MiB. In a paired run, median
  cold interpretation of the ten pages fell from 454 ms to 47 ms. These timings
  cover PDF interpretation separately from Flutter frame timing.
- The PDF viewer prepares its starting page during async open. The page stack
  receives all page dimensions immediately and interprets other pages on first
  use. A 24-page, 6.8 MB image-heavy AOT fixture took a median 22 ms to open
  and prepare the starting page, compared with 515 ms when interpreting every
  page on open. The measurement ends before Flutter rasterizes the first page.
- Find, Select All, Select Page and reading order use a text pass for pages
  that have not been rendered. It keeps selectable text positions and image ActualText while
  skipping image XObject decoding. On a 24-page AOT fixture with one image and
  text label per page, median cold text scanning fell from 618 ms to 1.1 ms,
  with the same 24 matches. The measurement excludes opening and painting.
- Find now reuses folded text across queries and builds highlight offsets only
  for pages with matches. In a paired Flutter test on an already extracted
  180-page text fixture, four query refinements took a median 21 ms, down from
  289 ms. A query returning 8,100 hits took 61 ms, down from 95 ms. The two
  implementations returned identical matches and highlight boxes on the fixture.
- The canvas prepares selection highlights for nearby pages and keeps geometry
  for up to eight pages of the current selection. For a synthetic 1,800-page
  selection with 120 runs per page, median highlight preparation for three
  nearby pages fell from 85.6 ms to 0.046 ms in the Flutter test runner. The
  visible rectangles matched, and the timing excludes text extraction and paint.
- PDF Find keeps a read-only result snapshot in page order while navigating.
  The canvas locates each visible page's hits by binary search. In a paired
  Flutter test with 120,000 hits, lookup for three visible pages returned the
  same 300 hit indices in a median 0.072 ms, down from 5.55 ms when grouping
  every result after a viewer rebuild. The timing covers lookup only.

#### Scroll timing for scanned pages

```bash
cd packages/quds_office_editor
QUDS_PDF_SCROLL_BENCHMARK=1 flutter test --no-pub \
  test/pdf_scroll_benchmark_test.dart --concurrency=1 -r expanded
```

The offscreen Flutter harness scrolls a 760 × 540 viewport across 29 pages of
1,600 × 2,200 raw image pixels alternating RGB and RGBA. It warms up the first
five pages and measures twelve cold frames of each format. It then measures
sixty precise scroll frames within the last page after eight warm-up events.
The `PDF_SCROLL_BENCHMARK` JSON line reports microsecond percentiles for input
dispatch through the first painted frame, time until a decoded page raster is
painted, and offscreen image readback. Run the same harness in a baseline
checkout to compare revisions and repeat runs to account for machine load.

On an Apple M1 with macOS 26.2 and Flutter 3.50.1, the median of three run
medians compared with `f6d944823` was:

| Metric | Baseline | Worker conversion |
|---|---:|---:|
| Cold RGB input through paint | 23.291 ms | 3.349 ms |
| Cold RGBA input through paint | 22.736 ms | 3.747 ms |
| Cold decoded page raster ready | 196.197 ms | 188.619 ms |
| Cached-page input through paint | 1.631 ms | 1.237 ms |
| Cached-page offscreen readback | 6.481 ms | 6.428 ms |

The main gain is first-frame responsiveness during scan loading. Completing and
presenting a new decoded page raster still takes around 190 ms in this workload.
These are debug Flutter engine measurements with simulated frame intervals.

The same harness emits `PDF_SCROLL_BURST_BENCHMARK` for eighteen consecutive
page jumps. It discards the first trial and records six trials per run. In two
offscreen runs on the same Mac, median latency from the last input frame to the
final cached scan was 432–495 ms on `5d1195934` and 158–199 ms with stale work
skipped. A later visit still decodes the original full-resolution pixels. The
other workload also reports standalone image decoding to distinguish that work
from viewport painting and raster installation.

The 4 December follow-up also measures first-render readiness separately for
opaque RGB and alpha-bearing RGBA pages. At 112.5% zoom, an opaque,
unrotated page containing just one full-page image can reuse its decoded
raster. The source must have no mask or blend operation and at most twice
the target width and height in pixels. Other pages use the normal page raster.
The cached source remains usable through nearby zoom changes.

Two alternating runs per revision on Flutter 3.47.8 compared the renderer
before and after this change. Values are ranges of per-run medians on the same
M1 Mac, with other compile work active:

| Offscreen workload | Before | Source raster reuse |
| --- | ---: | ---: |
| Opaque scan ready to display | 896–1,705 ms | 89–104 ms |
| Alpha-bearing scan ready to display | 953–1,686 ms | 941–1,094 ms |
| Cached opaque page readback | 10.0–16.3 ms | 7.5–9.1 ms |

The renderer skips a separate GPU image for qualifying scans. The test drives
injected scroll and offscreen readback. The elapsed times include scheduling
and do not measure display scanout.

#### Native macOS profile timing

Run in a separate checkout with enough room for the 760 × 540 logical-point
benchmark surface. The runner opens a synthetic PDF canvas in a native window.

```bash
cd packages/quds_office_editor/example
flutter drive -d macos --profile --no-pub \
  --dart-define=INTEGRATION_TEST_SHOULD_REPORT_RESULTS_TO_NATIVE=false \
  --driver=test_driver/pdf_scroll_profile_driver.dart \
  --target=integration_test/pdf_scroll_profile_test.dart
```

The report at `build/pdf_scroll_profile.json` contains build, raster, and total
frame times plus counts above the reported display budget. It covers first
visits to scanned pages, small movements on a cached page, and fast scrolling
through pages with 1,600 vector fills each. It verifies the final viewport
offset for every sequence. A separate motion test injects mouse wheel steps
at 96 ms intervals and trackpad pan updates at 120 Hz, independently of the
paint cadence. It reports displacement per painted frame, time between moving
frames, and the elapsed time before motion starts and finishes. Flutter records
frame durations in the native embedder. Physical trackpad delivery and display
scanout are outside this test.

A 60 Hz native profile comparison measured the 95th percentile of frames
associated with injected scroll input. Times below are in milliseconds.

| Workload | Build, before → after | Raster, before → after | Total, before → after |
| --- | ---: | ---: | ---: |
| First visits to scans | 0.41 → 0.51 | 1.97 → 1.12 | 4.08 → 2.52 |
| Cached scans | 0.43 → 0.24 | 1.29 → 0.64 | 2.34 → 1.03 |
| Dense vectors | 4.19 → 1.96 | 0.96 → 1.74 | 5.26 → 3.07 |

The change paints simple axis-aligned PDF paths directly as rectangles. In a
paired recording microbenchmark with 1,600 fills, median recording time fell
from 3.49 ms to 1.28 ms. Native first-visit and dense-vector runs still had
occasional frames over 16.67 ms. Reusing entire recorded pages and suppressing
painting of dense pages just outside the viewport were also tried. Neither
improved the native result consistently enough to ship.

#### Studio page crossings and wheel cadence

The 4 December 2026 follow-up mounted the Studio workspace as well as the
isolated canvas. The Studio viewport was 996 × 544 logical pixels at 2× and
60 Hz on an Apple M1 with macOS 26.2 and Flutter 3.50.1. Each Studio run drove
108 input frames across ten interior page crossings in the same vector PDF.
Values are medians across three runs per revision, with the prebuilt apps
rerun in alternating order after the first pair.

| Studio measurement | `226f3d8e5` | `8125d5370` |
| --- | ---: | ---: |
| Input frame build p95 | 15.96 ms | 5.72 ms |
| Input frame raster p95 | 10.98 ms | 10.42 ms |
| Input frame total span p95 | 36.57 ms | 13.19 ms |
| Input frames with total span above 16.67 ms | 25 | 2 |
| Observed workspace widget updates | 19 | 0 |
| Observed canvas widget updates | 19 | 0 |

PDF uses the Documents approach of keeping page changes in the viewport,
status and navigation consumers. The toolbar updates at the first and last
page boundaries. The viewport also reuses a bounded recording of the paper
backdrop. Embedded toolbars and status builders still receive page changes.

In the 40-pixel wheel test, per-frame displacement p95 fell from 20.35 to
12.23 logical pixels. The median time from the final input to the final painted
movement fell from 127 to 93 ms. The precise trackpad test retained 17 logical
pixels per moving frame at p95. Isolated dense-vector frame total-span p95
fell from 2.71 to 2.12 ms. First-visit scan total-span p95 varied with
scheduling across runs. These are native frame timings for injected input on
one test machine. They do not measure physical input timing or display scanout.

---

## 11. Tests and fixtures

- Golden display lists for a checked-in **general-purpose** fixture set
  (ISO 32000 examples, our writer output, one encrypted file, one form,
  one RTL/ToUnicode file). No customer documents.
- Round-trip: `OfficePdfExport.word` → `PdfFile.open` → extract contains
  known strings
- Incremental: annotate → save → open → annotation count and `/AP` present
- Permission matrix
- Repair: truncated xref
- Editor widget tests: open, select, copy, highlight, undo (mirrors
  `embed_test.dart` style)
- Never require network

---

## 12. Security

- Passwords only in memory; not logged; not written to COS extras
- No JS VM
- No automatic `/Launch` or remote GoToR
- Decode bombs: cap page count, stream size, nesting of Form XObjects,
  and image dimensions (typed `PdfOpenError.limit`)
- Viewer default: do not load embedded files until the host asks

---

## 13. Languages and writing directions

PDF stores **placed glyphs**. The viewer must:

- Paint them in the file’s visual order (no re-shaping of existing text)
- Map to Unicode with ToUnicode / ActualText for copy, find, and search
- Support mixed LTR/RTL documents (Arabic, Hebrew, Latin, CJK on one page)
- When **generating** appearances (FreeText, text fields), use the engine
  BiDi + Arabic shaping path and embed a covering glyf face
- Chrome / IME / outline pane follow `OfficeSurfaceConfig.textDirection`
  and `OfficeStrings` — same multilingual rule as Word

---

## 14. Studio and documentation (end of P6.7)

- New studio surface or File-type tab: Open PDF, outline, find, annotate
- Engine README: “Open PDF” section (English, no locale-specific sample
  prose)
- Editor README: `QudsPdfViewer` vs `QudsPdfEditor`
- STANDARDS.md: move “PDF import” from out-of-scope to the coverage table
  as each sub-phase lands

---

## 15. Acceptance (Phase 6 done)

Phase 6 is complete only when **all** of the following are true:

1. Engine opens ISO 32000-1 files (xref table + stream, incremental, ObjStm)
   with Standard encryption Rev 2–4 and documented Rev 5/6.
2. Viewer paints text, paths, JPEG/Flate images, links, outlines; select/copy/find work.
3. Editor markup + AcroForm fill + incremental save reopen correctly in-engine
   and in at least one third-party viewer (manual note in STANDARDS).
4. Page merge/extract/rotate exist and are tested.
5. Word / Excel / PowerPoint editors and `OfficePdfExport` have **no**
   required API breaks from this work.
6. Engine still has zero Flutter / `dart:ui` imports.
7. STANDARDS.md matches reality (including remaining CFF/JBIG2/signature
   limits).

---

## 16. Order reminder

```text
P6.1 COS + crypto
  → P6.2 display list + QudsPdfViewer
    → P6.3 annotations + QudsPdfEditor + incremental save
      → P6.4 AcroForm + deeper fonts
        → P6.5 page surgery + layers + XFDF
          → P6.6 PDF/A-UA honesty + redact + verify
            → P6.7 studio + README + perf
```

Do not start P6.3 before a host can embed `QudsPdfViewer` on real files.
Do not start content-stream editing — it is not in this program.
