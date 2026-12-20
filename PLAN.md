# CrispOffice Active Plan

Lean, actionable todo list. All completed Phases 1–3 tasks (Tasks 1–24) are archived in [HISTORY.md](HISTORY.md).

**Status legend:** `[ ]` Planned · `[~]` In progress · `[x]` Done (move to [HISTORY.md](HISTORY.md) upon completion)

---

## Optional Future / Environment-Gated Items

- [ ] **Live Interactive OAuth Qualification (Microsoft 365 Graph & Google)**
  - Run read-only smoke verification against real M365 Graph & Google accounts once interactive browser OAuth client registrations are configured.
- [ ] **Live JMAP & VPN-Gated EWS Qualification**
  - Run read-only smoke verification against a live JMAP server (e.g., Fastmail/Stalwart) and EWS `GetInboxRules` / Public Folders / Streaming Push while connected to corporate VPN.
- [ ] **Native iOS/Android Runner Glue for Background & Mobile OAuth Channels**
  - Add Swift (`ASWebAuthenticationSession`, `BGTaskScheduler`, APNs) and Kotlin (Android Custom Tabs, `WorkManager`, FCM) native plugin implementations behind the existing `crispoffice/mobile_oauth` and `crispoffice/background_sync` MethodChannels when cutting mobile store builds.
- [ ] **Optional Non-Core Protocols (Low Priority)**
  - RSS/Atom feeds, NNTP newsgroups, XMPP/Matrix chat, or an optional server-side Web relay if browser-hosted mail is ever required.
