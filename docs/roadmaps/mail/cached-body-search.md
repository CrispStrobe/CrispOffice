# Cached plain-text body search

**Status:** implemented 22 November 2026. Local-only; no provider search,
attachment extraction, HTML rendering or new storage migration.

## User path

Saved-mail search still searches headers by default. The explicit `body:` field
searches the plain-text body retained by **Cache message**:

```text
body:"delivery address"
from:shop body:parcel
subject:invoice AND NOT body:returned
```

An unqualified term such as `parcel` never reads or searches a body. `body:`
appears in the English, German and Arabic search help. The search dialog remains
a saved-mail workflow and does not download missing bodies.

## Contract

- `MailHeaderSearchDocument.body` is optional retained plain text. It defaults
  to empty; callers that have no retained body do not claim a body observation.
- `MailHeaderSearchQuery.searchesBody` is true when the parsed expression
  contains at least one `body:` term. Hosts use it to decide whether body text
  must be supplied.
- A quoted `body:` phrase must occur within the retained plain-text projection.
- `body:` is independent of `recipient:`/`participant:`; a bare term remains
  limited to subject and sender.
- Search works over the existing bounded saved-header window. It does not scan
  messages that were never cached, attachments or HTML-only content.
- Missing bodies simply do not match `body:`. The result is not proof that the
  provider mailbox does not contain the text.
- No schema migration, network request, body download or provider construction
  is added.

## Implementation

| Layer | Change |
| --- | --- |
| `quds_mail_core` | Body field, `body:` parser term, `searchesBody`, portable matching |
| `quds_mail_store` | Loads retained plain text only when `searchesBody`; passes it to the portable matcher |
| Studio | Search help/about and an example query in EN/DE/AR |
| Live tool | `packages/quds_office_editor/example/tool/mail_live_body_search.dart` |

## Verification

- `quds_mail_core`: full suite **674/674** passed.
- `quds_mail_store`: `cached_header_search_test.dart` **23/23** passed.
- Studio cached-search dialog: **23/23** passed.
- Live IMAP against mailbox.org: connected, discovered INBOX, fetched a message
  with a real plain-text body, cached it locally, matched `body:"…"`, and
  confirmed that an unqualified term did not search the body.
- `dart analyze` on changed files: no issues.

The full store suite's two SIGKILL timing tests passed when re-run individually;
the full parallel run timed out in those process-termination tests. This is
recorded as a test-harness timing limitation, not evidence for or against body
search. The unrelated EWS HTTP suite has pre-existing failures in this
environment and is not used to qualify this local search feature.


## Attachment search

Use **Search saved mail** with `filename:invoice.pdf` to search attachment
names or `attachment:"purchase order"` to include supported extracted text.
The reader offers **Open**, **Save attachment**, and **Save all** for retained
MIME parts. Text previews stay in CrispOffice. Native opening uses a copy at
the chosen save location. Save All resolves duplicate names and preserves
files already in the destination.

The per-message local index covers filenames and bounded plain text, CSV, TSV,
Markdown, JSON, XML, inert HTML, supported OOXML and OpenDocument files, and
PDFs with embedded text.
Newly cached messages update the index
with the cached body. An attachment search can also read a bounded set of
eligible text parts from older caches. The repository keeps up to 32 decoded
projections in memory so repeated queries can reuse the same data. The
projections are scoped to the account, message and cached digest and are
cleared on profile mutations or close. Search stays read-only and queries do
not download missing parts.
PDF indexing reads bounded page text. Scanned, encrypted, damaged, and
out-of-budget PDFs remain searchable by name.

The repository can accept recognized text from a local worker. OCR storage
starts disabled per account. Once enabled, the repository accepts results
only for the matching cached message and attachment digests, with an
extractor version and bounds of four parts per message and 4,096 UTF-16
units per result. The indexed text counts against cache quotas and appears
in `attachment:` searches. Disabling OCR deletes those results. Replacing
or evicting the underlying cache entry also expires its OCR text.

## Per-account cache management

Mail Sync exposes the account's cached message count, logical cache size and
indexed attachment text size. Retention and browsing prefetch are separately
configurable. The account's message and size limits apply to all new cache
writes, including explicit offline downloads. Lowering a limit pauses growth
while existing copies remain available. Clear Cache deletes expendable
offline copies and their indexed attachment text while preserving authoritative
headers and editor-pinned data. Drafts, Outbox and the durable archive have
separate lifecycles.

## Reading cached messages

A retained message opens from the local cache when it is eligible for reuse.
The connected reader's **Reload message from server** action fetches the
selected message again. The open copy remains visible during the request.
CrispOffice checks the returned identity before displaying or saving the new
body. If saving fails, the previously stored copy remains available offline.

## Encrypted cache, OCR and CrispSorter

1. Keep CrispOffice as the exclusive owner of each account database. Qualify
   a SQLCipher build with FTS5, encrypted WAL/journal and memory-only temporary
   storage. Store a random per-account key in the private, nonsync macOS Data
   Protection Keychain. Give the durable archive a separate key.
2. Migrate by exporting to an encrypted database, validating records and search,
   then atomically switching to it. Verify rollback and restart on interruption,
   wrong or locked keys, and every supported release signature. Account removal
   must revoke grants and delete cache key material. Existing drafts and the
   Outbox must survive migration and cache resets.
3. On Apple silicon, install LightOnOCR 2 from the shared Downloads manager
   alongside the spelling and grammar packages. The manager streams and checks
   the fixed model digest before publishing the file. The signed app bundles
   the CrispEmbed runtime used by CrispSorter and a worker helper.
   The Mail cache manager enables OCR per account. New cached messages and
   reopened saved messages can schedule recognition without waiting for it.
   The helper keeps one model loaded, receives bounded image/PDF bytes over
   pipes, and gives CrispEmbed pixels in memory. Engine diagnostics are
   discarded because the runtime can emit recognized text. The worker receives
   no database or Keychain handles. Cache resets and opt-out cancel work and
   invalidate pending results. **Scan saved attachments** in Mail Cache
   starts an account-wide, cancellable scan of retained messages. The scan
   reads up to 32 message identities per page and one eligible attachment at
   a time. It keeps running when the settings dialog closes and reports
   checked messages, new OCR results, and attempts that returned no text.
   A restart reuses indexed results. Pausing, cache eviction, account closure
   and opt-out cancel the active scan. Automatic scheduling of whole-account
   backfill and additional platforms remain separate increments.
   The initial local fixtures recovered text from a PNG and an image-only
   PDF. The worker now reuses embedded text on pages with at least 24
   alphanumeric characters in the bounded prefix and rasterizes sparse or
   image-only pages. It keeps the three-page limit for both paths. OCR can
   take minutes on a busy M1, so it remains off the read path.
4. Let the signed native CrispSorter app request account-scoped search and
   snippets through a revocable XPC grant while CrispOffice is open. Verify
   the caller's signing requirement against its audit identity and check
   the account grant on every request. Keep keys, the database path and
   provider credentials private to CrispOffice. Test grant revocation and
   cross-account isolation with signed Debug, Developer ID and TestFlight
   builds before enabling the integration.

### OCR model qualification

The Mail Downloads catalog offers LightOnOCR 2 Q4_K (654,593,120 bytes),
PP-OCRv6 Small F16 (15,963,776 bytes), and compact Tesseract LSTM packages
for English, German, Arabic, French, Spanish, Italian, Dutch, Portuguese
and Classical Latin with CrispEmbed 0.17.19. **Use for Mail** selects the installed package for future
recognition. The worker keeps one package resident. Existing index results
remain searchable when you change the selected package.
[Pinned LightOnOCR artifact](https://huggingface.co/cstr/lightonocr-GGUF/tree/f7c097777d5e971df3813e6b28a4ab5647553ffd)

PP-OCRv6 Small targets fast printed-text indexing. A macOS ARM64 probe with the
same CrispEmbed release recovered both fixture lines exactly
(`Invoice Aurora 7421` and `Überweisung am 2. Dezember`). Aligned input on the
M1 took 4.29 seconds for the first pass and 2.12 seconds for the next pass,
plus 0.69 seconds for model loading. These timings apply to the two-line
fixture.
[Pinned detector](https://huggingface.co/cstr/PP-OCRv6-small-det-GGUF/tree/a4d2cee6b6370e6219cbccc41ca8757fd9092145),
[pinned recognizer](https://huggingface.co/cstr/PP-OCRv6_small_rec-GGUF/tree/7bcdd84946a8046c40fab8c383b274ca2cdf04d9)

The in-memory helper pads detector input to a 32-pixel stride and
recognizes bounded line crops with either PP-OCRv6 or the selected
Tesseract LSTM recognizer. Each compact package verifies both files
before publishing them together. An installed copy of the verified
detector can supply the detector for the next install.
[Pinned Tesseract weights](https://huggingface.co/cstr/tesseract-lstm-GGUF/tree/e5ec90633b66bc683cb18d941d4f9816ac51127a)

The additional packages use Apache-2.0 weights and range from 5.2 to 6.5 MiB
including the shared detector. Latin uses a bundled 1,872,448-byte F16
conversion of the official Tesseract Latin model. The conversion retains
the network and character set and omits the optional dictionaries.
Arabic recognition converts visual line order to logical order for indexing
using macOS ICU, including lines containing left-to-right digit runs.
[Latin source model](https://github.com/tesseract-ocr/tessdata_best/blob/e12c65a915945e4c28e237a9b52bc4a8f39a0cec/lat.traineddata),
[upstream license](https://github.com/tesseract-ocr/tessdata_best/blob/e12c65a915945e4c28e237a9b52bc4a8f39a0cec/LICENSE),
[ICU bidirectional transforms](https://unicode-org.github.io/icu/userguide/transforms/bidi.html).

Additional synthetic checks kept both PP-OCRv6 fixture lines exact
after a four-degree skew and retained all seven lines in reading order on
a 768 by 1024 invoice. The full-page fixture took 13.16 seconds on the warm
pass. The next qualification should use real scanned pages with mixed
reading order, small text and broader script coverage.

`packages/quds_office_editor/example/tool/test_macos_ppocrv6.cpp` reproduces
the two-line test with the release's `ppocrv6_det.h`, `ppocrv6_ocr.h`,
and `ocr_crop.h`, the pinned macOS dylibs, the two weights, and an 8-bit RGB
P6 fixture with dimensions divisible by 32. The PDF fast path has a
separate native fixture in `test_macos_ocr_pdf.swift`.

References: [Apple Keychain guidance](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains),
[Apple code-signing requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)
and [SQLCipher design](https://www.zetetic.net/sqlcipher/design/).

## Cache-first mailbox opening

Authenticated mailbox opening and refresh can show a retained header window
and its available bodies while the live provider fetch is pending. A
synchronized local window may supplement the browse cache. The temporary
reader uses local account identities and exposes no server mutation actions.
An open cached message stays readable when the live window arrives. Returning
to the list then exposes the live folder and its verified actions.

### macOS SQLCipher feasibility

A disposable synthetic database exported successfully using SQLCipher 4.6.1
Community on macOS. The encrypted copy retained drafts, Outbox bytes, FTS5
matches and an explicitly copied schema version. Correct-key integrity and
reopen checks passed. Missing and wrong keys failed, and the synthetic body
markers were absent from the encrypted database and an active WAL. This
qualified the export approach on the local CLI.

### Native keyed stores and migration staging

The native Mail store accepts a 32-byte key when opened with SQLCipher 4 and
FTS5. The keyed connection uses memory-only temporary storage and rejects a
wrong key. A stock SQLite build rejects a keyed request before creating any
profile files.

The staging API acquires the normal exclusive profile lock and reads the
plaintext source through a read-only attachment. It writes a separate
encrypted snapshot, copies the schema version, and reopens the snapshot to
check its profile identity, page integrity, foreign keys and FTS. Other
operations can resume after the lock is released, so cutover must check for
changes since the snapshot.

The macOS cutover holds this same lock from the source checkpoint through
the atomic replacement. It settles the plaintext WAL and rollback journal,
exports a fresh verified copy beside the original, syncs the encrypted
database through SQLite, replaces the canonical filename, then syncs the
directory. A retry with the same key checks the canonical file. It exports
again from a plaintext source or validates the already-encrypted database.
There is no intermediate canonical path that contains an empty database or
points at the staged copy. The caller must persist the key before cutover.

### Keychain-backed host activation

CrispOffice's native account opener can enable the protected path with the
`--mail-encryption` option in
`packages/quds_office_editor/example/tool/build_macos_app.sh`. In the release
checkout, set the following in the workspace root `pubspec.yaml` before
building with `--sign appstore` or `--sign developer-id` and the matching
provisioning profile.

```yaml
hooks:
  user_defines:
    sqlite3:
      source: sqlcipher
```

The packaging gate checks Flutter's generated defines, the signed app's
private Keychain entitlement, and the embedded profile. It follows Flutter's
native assets manifest, checks for the SQLCipher key API in every executable
architecture, and runs an FTS5 search on the build host's bundled SQLCipher 4
slice before creating an installer or submitting for notarization.

The ordinary debug configuration leaves cache encryption off.
Cache encryption uses a separate versioned service from provider
passwords. The cache key is device-only and uses the account fingerprint,
and key creation uses an atomic add followed by a read-back. If another
process wins, both processes read the same stored key. A locked Keychain or
an encrypted profile with a missing key fails closed. The opener checks
SQLCipher and FTS5 before asking for a key or touching the profile.

Native tests exercise protected opens and migration retries with a
disposable key provider. Flutter tests cover the channel contract and
error handling. Before rollout, launch an installed, provisioned build with a
disposable Mail profile. Verify migration, restart the app, and verify that
the app reopens the encrypted profile through the Data Protection Keychain.
The account opener covers the
mail cache, drafts and Outbox. The separate durable archive, plaintext
exports and historical backups have their own storage lifecycles.

[Apple Keychain accessibility attributes](https://developer.apple.com/documentation/security/ksecattraccessiblewhenunlockedthisdeviceonly)
and [macOS Data Protection Keychain provisioning](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains).

Run `packages/quds_mail_store/tool/test_native_cipher.sh` to qualify the
pinned Dart SQLCipher asset in a disposable package configuration. The macOS
tests cover the full Mail schema, including message bytes, cached attachments,
body and attachment text search, drafts, Outbox bytes, encrypted WAL,
recognized attachment text, wrong and missing keys, and an unchanged
plaintext source for staging. The
runner also compiles a separate macOS process that exits immediately before
or after the rename. Recovery validates both outcomes and retains a draft
written after a pre-rename interruption. These are process interruption
checks. Physical power-loss behavior and app signing remain release checks.

References: [SQLite checkpoint modes](https://www.sqlite.org/pragma.html#pragma_wal_checkpoint)
and [Darwin atomic rename](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man2/rename.2.html).

Received attachments now expose their actions directly on short lists. Image
and PDF previews use decoded MIME bytes in the message reader. Supported
image filenames open in the reader even when the provider supplies a generic
`application/octet-stream` media type. Original
attachments can be exported through the existing file and folder pickers.
