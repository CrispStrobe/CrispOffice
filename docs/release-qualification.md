# Release qualification

[The qualification workflow](../.github/workflows/release-qualification.yml)
runs before release builds, with full CI and on demand. The normal Studio job
discovers its complete test directory on affected changes. To see which jobs
a change triggers, run `python3 tool/ci/plan.py --base origin/main`.

## Reproduce the release measurements

Use Flutter from `.fvmrc` with its bundled Dart SDK, Python 3, Node, Chrome
or Chromium and Poppler's `pdftoppm`. Set `CHROME_EXECUTABLE` if Chromium
is outside the default search path. Run from the repository root in Bash.

```bash
set -eo pipefail
flutter pub get --enforce-lockfile
(cd packages/quds_office_engine && dart run tool/fidelity/release_roundtrip.dart)
cd packages/quds_office_editor/example
node --test tool/custom_service_worker_test.mjs
dart test -p chrome tool/recovery_browser_test.dart
QUDS_TYPING_BENCHMARK=1 flutter test --no-pub -r expanded \
  test/studio_typing_proofing_benchmark_test.dart \
  --plain-name 'typing benchmark (' | tee typing.log
python3 ../../../tool/perf/release_budgets.py \
  ../../quds_office_engine/build/release-roundtrip/report.json typing.log
```

The engine edits DOCX, XLSX and PPTX fixtures, checks preserved content,
then compares every rendered page across two saves at 72 dpi. Failed
comparisons leave PDFs and raster images in `build/release-roundtrip`.
The separate Office fidelity workflow checks external interoperability.

The initial Linux runner limits allow 60 seconds for the 1,200-paragraph
save, reopen and pagination test and 1,536 MiB peak process RSS. For 300
debug-mode keystrokes, the 95th percentile must stay within 300 ms for
handlers and 40 ms for frames. Missing metrics fail qualification. Use
comparable machine loads when investigating regressions. Debug timings
include instrumentation and differ from end-user release builds.

## Local baseline on 27 December 2026

A macOS arm64 run with Flutter 3.47.8 produced identical page images for one
DOCX page, two XLSX pages and two PPTX pages across saves. The large document
produced 67 pages in 11,567 ms with a process peak of 948 MiB.

Before the editor update, three debug runs typed 300 characters across the same multilingual
21-page workload. The last run had no other repository tests in progress.
The machine was still heavily loaded. Values are in milliseconds.

| Run | Handler p50 | Handler p95 | Frame p50 | Frame p95 | Layout p95 |
| --- | ---: | ---: | ---: | ---: | ---: |
| First | 8.09 | 18.83 | 11.23 | 42.74 | 13.85 |
| Concurrent checks | 15.21 | 141.88 | 24.27 | 193.09 | 117.20 |
| Standalone | 8.38 | 127.60 | 12.08 | 204.33 | 96.77 |

All three runs exceeded the Linux frame budget. Each rebuilt the workspace and
ribbon nine times and invoked proofing providers 32 or 33 times. The wall
times vary too much to attribute the slow frames to a specific change.
Use a dedicated Linux run to assess release readiness. The [earlier hosted
measurements](performance/typing-proofing-20261120.md) provide context for
the initial limits.

After the canvas and status updates, both local runs rebuilt the Word editor
and status line nine times each, down from 309 and 213. Each made 32 provider
calls and reported 65 findings. The first run measured 193.95 ms frame p95
under high load. With lower system load, frame p95 was 34.07 ms and handler
p95 was 21.91 ms. The latter passed the unchanged budgets. These are local
measurements and timing still depends on runner load.

## Provider and citation coverage

CI uses local fixtures for IMAP, EWS, Graph, Google and JMAP. The Studio
suite exercises offline inboxes and calendar integration. The Zotero editor
test imports a nested collection and a PDF attachment from a 501-reference
fixture. [PLAN.md](../PLAN.md) describes the multi-host restore exercise.

### Restore a disposable library through Zotero

Install Zotero 11, set `ZOTERO_BIN` to its executable and build the plugin
in a separate [CrispZotLib checkout](https://github.com/CrispStrobe/CrispZotLib).
From the CrispOffice repository root, run

```bash
python3 packages/quds_office_editor/tool/test_zotero_restore.py ../CrispZotLib/scripts/zotero-cli.py
```

This opt-in check uses synthetic items and a repository PDF. The launcher
uses disposable profiles and temporary library directories. The script expands
a single exported book into 501 records, adds a nested collection to the
manifest, asks Zotero to restore it, then exports the restored library and
checks all 501 CSL records and the
PDF bytes. A Flutter test injects the fresh ZIP into the citation dialog
and selects the child collection. It leaves the desktop library alone.

The restore passed on macOS and Linux with Zotero 11. The installed Linux
editor cancelled and reopened the GTK chooser, then loaded only the one source
in the child collection. The release WebAssembly build also handled the browser
file input's cancellation event and loaded the same source by streaming the ZIP.
The PDF round trip was verified separately because this picker imports citation
metadata. Live user and group library links still need qualification.

Live probes are opt-in. Use an authorized account in a private environment.
The smoke tests can also read a local environment file outside the checkout.
Keep account settings and raw logs out of commits and artifacts. To run
only the mail transport read-only smoke tests from the repository root, use

```bash
(cd packages/quds_mail_transport && CRISPOFFICE_LIVE_TESTS=1 \
  dart test --plain-name 'Live read-only' test/phase3_live_smoke_test.dart)
```

Record skipped checks separately. A missing credential, disabled service or
access denial leaves the corresponding live capability unverified.
