# CrispOffice Active Plan

- [x] Zotero archive parity — Native Dart verification and field-level comparison for portable libraries alongside item selection and CSL export.
- [x] Zotero transfers — Linux desktop bridge to the native CrispZotLib host. Compare, verify, export and restore archives, then explicitly load the restored CSL.
- [x] CLI-20 citation matching — Preview and explicitly reconnect complete basic citations between verified local exports. Check URI replacement against real Zotero archives from the three CLI hosts.
- [ ] CLI-20 desktop validation — Run the restore and reconnect widget tests in the full editor, including cancellation, undo and save/reopen of a DOCX.

Lean, actionable todo list. All completed Phases 1–4 tasks (Tasks 1–29) are archived in [HISTORY.md](HISTORY.md).

**Status legend:** `[ ]` Planned · `[~]` In progress · `[x]` Done (move to [HISTORY.md](HISTORY.md) upon completion)

---

## Next

- [ ] **Portable Zotero libraries** — Qualify the new ZIP picker in installed desktop and web editors, including cancellation, file-provider streaming and collection selection. Check linked user and group items against the original Zotero profile. See [Zotero support](docs/zotero-support.md#portable-crispzotlib-libraries).

Taken on 26 December 2026 by `claude/zen-faraday-sl211x`:

- [ ] **Latin letters to Arabic, word by word**: `LatinToArabic` knows several spellings of most words, but the command "Convert" takes the first one of each. Offer them in the same review as the marks (`studio_marks_review_dialog.dart`), the ambiguous words first.
- [ ] **Fidelity oracles on `main`**: on 26 December the workflow stopped at its first step, at an entry of `output_manifest.json` in the wrong list. That is put right, and `tool/ci/test_plan.py` reads both lists in every pull request. See whether the whole workflow passes after the merge.

## Vowel points and accents by a model (`packages/crisp_marker`)

- [ ] **Try the marks on real devices**: Studio in a browser on a phone, and the time that a document of ten pages takes.

## Optional Future / Environment-Gated Items

- [ ] **Live Interactive OAuth Qualification (Microsoft 365 Graph & Google)**
  - Run read-only smoke verification against real M365 Graph & Google accounts once interactive browser OAuth client registrations are configured.
- [ ] **Live JMAP & VPN-Gated EWS Qualification**
  - Run read-only smoke verification against a live JMAP server (e.g., Fastmail/Stalwart) and EWS `GetInboxRules` / Public Folders / Streaming Push while connected to corporate VPN.
- [ ] **Optional Non-Core Protocols (Low Priority)**
  - RSS/Atom feeds, NNTP newsgroups, XMPP/Matrix chat, or an optional server-side Web relay if browser-hosted mail is ever required.
