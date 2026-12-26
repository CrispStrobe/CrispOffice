# CrispOffice Active Plan

Lean, actionable todo list. All completed Phases 1–4 tasks (Tasks 1–29) are archived in [HISTORY.md](HISTORY.md).

**Status legend:** `[ ]` Planned · `[~]` In progress · `[x]` Done (move to [HISTORY.md](HISTORY.md) upon completion)

---

## Next

Taken on 25 December 2026 by `claude/zen-faraday-sl211x`:

- [ ] **Fidelity oracles**: every step of `tool/fidelity/check.sh` passes locally now. See whether the workflow does on `main`, too; it had stopped at an outdated list since 20 December.
- [ ] **Explanations in mail dialogs**: on a phone, the paragraph at the top of the outbox, the drafts and the search in saved mail takes a fourth of the window each time. Show it once, or behind a question mark.
- [ ] **Texts in English only**: outside of mail and accounts, about 180 are left. Most are in the list of shortcuts, the live view of productivity data, the downloads for spelling and grammar, and the linguistic analysis. Extend `studio_productivity_strings_test.dart` with each file.

## Vowel points and accents by a model (`packages/crisp_marker`)

- [ ] **Try the marks on real devices**: Studio in a browser on a phone, and the time that a document of ten pages takes.

## Optional Future / Environment-Gated Items

- [ ] **Live Interactive OAuth Qualification (Microsoft 365 Graph & Google)**
  - Run read-only smoke verification against real M365 Graph & Google accounts once interactive browser OAuth client registrations are configured.
- [ ] **Live JMAP & VPN-Gated EWS Qualification**
  - Run read-only smoke verification against a live JMAP server (e.g., Fastmail/Stalwart) and EWS `GetInboxRules` / Public Folders / Streaming Push while connected to corporate VPN.
- [ ] **Optional Non-Core Protocols (Low Priority)**
  - RSS/Atom feeds, NNTP newsgroups, XMPP/Matrix chat, or an optional server-side Web relay if browser-hosted mail is ever required.
