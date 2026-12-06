# Safe formatted HTML mail

**Status:** implemented 22 November 2026 for the native CrispOffice Studio
reader. The plain-text projection remains the fallback and the source of
find/copy values.

## Why the old view was not enough

The previous reader projected HTML into styled text. Paragraphs, bold text and
links survived, but tables, spacing, colours and inline images did not. That is
safe, but it is not a usable rendering of a transactional or marketing email.

## Rendering model

Studio opts into `MailMessageView(richHtml: true)`. The reader then uses a
bounded Flutter HTML renderer for the admitted HTML body. The existing text
projection and source views remain available through **Show plain text**.

Standalone `text/rtf` and `application/rtf` body parts can supply formatted mail
and a plain-text fallback. Existing HTML takes precedence, and a supplied
plain-text alternative remains the source for quotes. The projection preserves
basic text and paragraph styles. Standard RTF tables use the same inert grid
renderer as HTML mail. Rows can supply their dimensions before or after their
cells or inherit them from the previous row. The reader uses authored column
widths as layout hints within the reading pane and preserves header cells,
cell alignment, solid fills and supported cell borders. It builds a common grid
from cell boundaries across rows and preserves horizontal and vertical merges.
Nested tables, inconsistent merge continuations and grids with more than 64
columns fall back to a text projection with cell and row separators.
Images and embedded objects are ignored. Unsupported or oversized RTF remains
available as an attachment, and the original message bytes are preserved.

The rich view is not a browser and has no network port:

- scripts, stylesheets with external resources, forms, frames, objects, SVG,
  MathML, media, templates and active elements are removed;
- event-handler, `srcset`, background, poster and form-action attributes are
  removed;
- links are accepted only through the existing `http`/`https`/`mailto`
  allowlist and the host's approval callback;
- CSS containing `url()`, `@import`, `@font-face`, `expression`, `behavior`,
  `-moz-binding`, `javascript:`, `vbscript:` or `data:` is discarded; positioning
  rules are removed;
- the sanitizer enforces the HTML node budget plus a 2 MiB sanitized-markup
  cap. The default HTML depth limit is 256 so deeply nested transactional
  tables render instead of rejecting the entire message; explicit smaller
  budgets still reject.
- images are emitted with `data-mail-cid` or `data-mail-remote` metadata and
  **no `src` attribute**. The custom image widget can render only bytes already
  admitted to `MailReaderPresentation.images`; otherwise it shows a local
  placeholder. There is no URL fetcher in the renderer.

## Layout

The sanitizer preserves common mail structure, including paragraphs, headings,
lists, blockquotes, tables, table cells, colours, inline widths/heights and safe
inline styles. It unwraps unknown non-active wrappers so their text is not lost.
Safe `<style>` blocks are retained when they contain no external resource.

## Interaction

- Web links in connected mail, saved mail and cached readers go through Studio's
  offline link checker. For a mismatched anchor, the warning shows the displayed
  hostname and the destination hostname. Cancel leaves the link unopened.
  Open anyway passes the checked URI to the system browser. The checker uses
  local rules and datasets available under Downloads → Link-safety data.
  Mailto links use the system mail handler. Recognized plain-text addresses
  retain the original text for selection and copying.
- Inline CID images render from validated static PNG/JPEG bytes.
- Explicitly loaded remote images appear at the original image position.
  A failed placeholder shows a bounded reason and offers to retry that image.
  Moving to plain text cancels the formatted view’s outstanding load.
  Use **Load external image** for that URL or **Load all external images**
  for the remaining URLs in the open message. Inline images stay alongside
  text, and pixel dimensions, percentage width limits and centered blocks
  preserve aspect ratio within the available width.
- Tables are forced to the available reader width with safe auto layout so
  fixed-width transactional-mail tables cannot collapse into letter-wide
  columns.
- The rich selection region owns the reader viewport so dragging at an edge
  scrolls and extends the selection. Plain text supports the same mouse
  interaction and keeps the existing find, select-all and copy controls.
  Both views support Shift-click. Find highlights are available in plain text.

## Verification

- `quds_mail_ui` full suite: **303/303 passed**.
- Regression coverage includes 100-level transactional div/table markup in both
  the plain-text projection and sanitized rich view; neither is rejected under
  the default budget.
- New sanitizer and rich-widget tests cover script/event removal, CSS URL
  removal, safe tables, CID/remote image metadata, link filtering and the
  no-`src` image invariant.
- Studio saved/cached Mail host tests: **113/113 passed**.
- Live IMAP mailbox.org: fetched a real HTML message, built the sanitized view,
  asserted no scripts/event handlers/active image `src`, and rendered it through
  `MailMessageView(richHtml: true)`.

The live test is
`packages/quds_office_editor/example/test/live_mail_html_render_test.dart` and
requires `MBOX_LOGIN`/`MBOX_PW`.
