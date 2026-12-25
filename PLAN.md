# CrispOffice Active Plan

Lean, actionable todo list. All completed Phases 1–4 tasks (Tasks 1–29) are archived in [HISTORY.md](HISTORY.md).

**Status legend:** `[ ]` Planned · `[~]` In progress · `[x]` Done (move to [HISTORY.md](HISTORY.md) upon completion)

---

## Next

Taken on 25 December 2026 by `claude/zen-faraday-sl211x`:

- [ ] **Fidelity oracles**: every step of `tool/fidelity/check.sh` passes locally now. See whether the workflow does on `main`, too; it had stopped at an outdated list since 20 December.
- [ ] **Accounts on a phone, the rest**: reading, writing, answering, events, contacts, server rules, keys and account settings were gone through. Left are search folders, outbox, archive and templates, and the Exchange mailbox.
- [ ] **Texts in English only**: outside of mail and accounts, about 180 are left. Most are in the list of shortcuts, the live view of productivity data, the downloads for spelling and grammar, and the linguistic analysis. The badges for signed and encrypted mail in `quds_mail_ui` belong to them. Extend `studio_productivity_strings_test.dart` with each file.

---

## Optional Future / Environment-Gated Items

- [ ] **Live Interactive OAuth Qualification (Microsoft 365 Graph & Google)**
  - Run read-only smoke verification against real M365 Graph & Google accounts once interactive browser OAuth client registrations are configured.
- [ ] **Live JMAP & VPN-Gated EWS Qualification**
  - Run read-only smoke verification against a live JMAP server (e.g., Fastmail/Stalwart) and EWS `GetInboxRules` / Public Folders / Streaming Push while connected to corporate VPN.
- [ ] **Optional Non-Core Protocols (Low Priority)**
  - RSS/Atom feeds, NNTP newsgroups, XMPP/Matrix chat, or an optional server-side Web relay if browser-hosted mail is ever required.
