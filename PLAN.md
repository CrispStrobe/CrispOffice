# CrispOffice Active Plan

- [x] Zotero archive parity — Native Dart verification and field-level comparison for portable libraries alongside item selection and CSL export.
- [ ] Zotero document validation — Confirm citation refresh after restoring to a new Zotero profile, including changed local identities.

Lean, actionable todo list. All completed Phases 1–4 tasks (Tasks 1–29) are archived in [HISTORY.md](HISTORY.md).

**Status legend:** `[ ]` Planned · `[~]` In progress · `[x]` Done (move to [HISTORY.md](HISTORY.md) upon completion)

---

## Next

- [ ] **Portable Zotero libraries** — Qualify the new ZIP picker in installed desktop and web editors, including cancellation, file-provider streaming and collection selection. Check linked user and group items against the original Zotero profile. See [Zotero support](docs/zotero-support.md#portable-crispzotlib-libraries).

Taken on 25 December 2026 by `claude/zen-faraday-sl211x`:

- [ ] **Fidelity oracles on `main`**: the four causes of the failure on 25 December are fixed ([HISTORY.md](HISTORY.md)). See whether the workflow passes once they are there.
- [ ] **Reasons in English only**: what a download, the native analysis or a mail server reports as the cause of a failure (`StateError`, `SpacyUnavailableException`, the hosts of the downloads) is shown as it is, in English and with `Bad state:` before it.
- [ ] **Language at the first start**: Studio begins in English on a German or Arabic system, too, until somebody finds the menu. Begin in the system's language and keep a choice once made.

## Vowel points and accents by a model (`packages/crisp_marker`)

- [ ] **Try the marks on real devices**: Studio in a browser on a phone, and the time that a document of ten pages takes.

## Optional Future / Environment-Gated Items

- [ ] **Live Interactive OAuth Qualification (Microsoft 365 Graph & Google)**
  - Run read-only smoke verification against real M365 Graph & Google accounts once interactive browser OAuth client registrations are configured.
- [ ] **Live JMAP & VPN-Gated EWS Qualification**
  - Run read-only smoke verification against a live JMAP server (e.g., Fastmail/Stalwart) and EWS `GetInboxRules` / Public Folders / Streaming Push while connected to corporate VPN.
- [ ] **Optional Non-Core Protocols (Low Priority)**
  - RSS/Atom feeds, NNTP newsgroups, XMPP/Matrix chat, or an optional server-side Web relay if browser-hosted mail is ever required.
