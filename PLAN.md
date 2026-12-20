# CrispOffice Active Plan (Phase 3)

Lean, actionable todo list of remaining gaps. Completed tasks are archived in [HISTORY.md](HISTORY.md).

**Status legend:** `[ ]` Planned · `[~]` In progress · `[x]` Done (move to [HISTORY.md](HISTORY.md) upon completion)

---

## 1. Studio GUI Wiring Gaps

- [ ] **Task 12 — JMAP in Studio Mail**
  - Wire `createMailJmapProvider` into Studio Mail (`studio_mail_ews.dart` / `studio_mail_native.dart` / `studio_mail_mailbox_session.dart`) so saved JMAP accounts connect, browse, search, watch (SSE push), and send mail in Studio Mail.
  - Unit/widget tests covering JMAP provider instantiation and session handling in Studio.

- [ ] **Task 13 — `.ics` iTIP RSVP Bar for IMAP / JMAP / Gmail in Studio Mail**
  - Detect `.ics` `METHOD:REQUEST` invites via `extractCalendarInvite` in Studio Mail reader when provider is not `MailMeetingResponder` (IMAP/JMAP/Gmail), display inline Accept / Tentative / Decline RSVP bar, and send `buildCalendarInviteReplyMime` via the account's submission transport.
  - Unit/widget tests verifying invite detection, RSVP bar rendering, and reply MIME submission.

- [ ] **Task 14 — Server-Side Inbox Rules UI in Studio**
  - Extend `studio_mail_rules_dialog.dart` with a Server Rules tab/section wired to `MailServerRulesProvider` (list, create, toggle/delete Exchange EWS & Microsoft Graph server rules alongside local tag rules).
  - Widget/unit tests with mock `MailServerRulesProvider`.

- [ ] **Task 15 — SMTP `XOAUTH2` in Studio Mail Send**
  - Wire `createMailSmtpSubmissionProvider` (TLS/STARTTLS + `password` / `xoauth2` / `oauthBearer`) into `studio_mail_submission.dart` and Studio's IMAP/SMTP send path.
  - Unit tests verifying submission delegation and `XOAUTH2` auth propagation.

- [ ] **Task 16 — Interactive OAuth Scope Checkboxes & Mobile Web-Auth Hook in Studio**
  - Expose opt-in `includeCalendar`, `includeContacts`, `includeMailboxSettings` checkboxes in Studio's interactive OAuth sign-in flow and wire mobile `ASWebAuthenticationSession` / Android Custom Tabs callback hooks into `authorizeMobileMailCloud`.
  - Unit/widget tests for scope selection persistence and mobile auth hook invocation.

---

## 2. CLI Gaps (`packages/crispoffice_cli`)

- [ ] **Task 17 — `crispoffice mail send`, `mail reply`, and `mail rsvp`**
  - Add `mail send` (via SMTP/`XOAUTH2`, EWS, ActiveSync, Graph, Gmail, JMAP), `mail reply` (threading `In-Reply-To`/`References`), and `mail rsvp` (native `MailMeetingResponder` or `.ics` iTIP `METHOD:REPLY` submission).
  - Unit tests with mock transport servers.

- [ ] **Task 18 — `crispoffice tasks` and `crispoffice notes`**
  - Add `tasks` (`lists`, `list`, `add`, `done`, `delete`) wired to `quds_tasks_caldav`, `quds_tasks_graph`, `createGoogleTaskReader`, and `createEwsTaskReader`.
  - Add `notes` (`list`, `read`, `add`, `delete`) wired to `EwsNotesProvider`.
  - Unit tests with mock backends.

---

## 3. Real S/MIME & OpenPGP Cryptography

- [ ] **Task 19 — Real S/MIME & OpenPGP Verification, Decryption, Signing/Encryption & Keyring**
  - Implement real cryptographic signature verification (CMS/PKCS#7 RSA/ECDSA verification against explicit PEM/DER trust anchors + OpenPGP RFC 4880 RSA/Ed25519 signature verification against explicit keyring), message decryption (S/MIME CMS EnvelopedData / OpenPGP PKESK+SEIPD), and outbound signing & encryption in `quds_mail_mime` / `quds_mail_core`.
  - Add local keyring/certificate store management in CLI (`crispoffice mail keys`) and Studio Mail reader/compose UI (verified/unverified badge + sign/encrypt toggles).
  - Unit tests with freshly generated RSA/ECDSA/Ed25519 keys verifying sign→verify, encrypt→decrypt, tamper detection, and untrusted-key rejection.

---

## 4. Architecture, Protocol & Platform Gaps

- [ ] **Task 20 — True Multi-Account Concurrent Mail Sync in Studio**
  - Implement a multi-account session manager (`studio_mail_multi_account_sync.dart`) wired into `studio_mail_unified_inbox.dart` so all configured mail accounts sync and push concurrently into Unified Inbox rather than holding one active provider at a time.
  - Unit tests covering concurrent multi-account sync, error isolation, and unified inbox aggregation.

- [ ] **Task 21 — OS Background Sync & Mobile Push Hooks**
  - Add a platform-channel background sync & push wake bridge (`packages/quds_mail_transport/lib/src/background/` + native iOS `BGTaskScheduler`/APNs & Android `WorkManager`/FCM registration stubs and Dart dispatcher) that triggers bounded delta sync on OS wakeups.
  - Unit tests for scheduler registration, deduplicated wake dispatch, and cancellation.

- [ ] **Task 22 — Exchange Enterprise Edge Cases (SPNEGO, Public Folders, Multi-Mailbox)**
  - Add `MailEwsAuthentication.negotiate` (SPNEGO/Kerberos token provider hook), Exchange Public Folders (`EwsPublicFolderProvider` over `FindFolder`/`FindItem` with `publicfoldersroot`), and multi-mailbox / shared-calendar mounting support in Studio + CLI (`--mailbox`).
  - Unit tests with mock EWS SOAP responses.

- [ ] **Task 23 — Secondary Protocols (ManageSieve, JMAP Contacts/Calendars, POP3)**
  - Add ManageSieve (`RFC 5804`) client (`MailServerRulesProvider` / script CRUD) for IMAP/Dovecot servers.
  - Add JMAP Contacts (`RFC 9610` `ContactCard/*` implementing `EwsContactProvider`) and JMAP Calendars (`CalendarEvent/*` implementing `EwsCalendarReader`/`Writer`).
  - Add POP3 (`RFC 1939` over TLS/STLS, `USER`/`PASS`/`UIDL`/`RETR`/`DELE`) read-only/fetch provider (`createMailPop3Provider`).
  - Unit tests with loopback TLS mock servers for ManageSieve, JMAP Contacts/Calendars, and POP3.

---

## 5. Live-Server Qualification & Verification

- [ ] **Task 24 — Expanded Opt-In Live Read-Only Qualification & Final Cleanup**
  - Expand `CRISPOFFICE_LIVE_TESTS=1` read-only smoke tests (EWS `GetInboxRules` & Streaming Push when reachable, SMTP TLS `EHLO`/`AUTH` capability check without sending mail, JMAP/Graph/Google when opt-in tokens exist, plus CLI & Studio regression suite).
  - Run `dart analyze` & full test suites across all affected packages, archive all completed items into [HISTORY.md](HISTORY.md), and leave [PLAN.md](PLAN.md) lean.
