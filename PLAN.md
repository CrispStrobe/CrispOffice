# CrispOffice Protocol Parity Plan

Created **20 December 2026**. Tracks scoped engineering tasks to bring CrispOffice's
Mail, Calendar, Contacts, Tasks, and Notes protocol stack to full desktop-client
parity (comparable to eM Client and Thunderbird) across native desktop and mobile
platforms while keeping browser entry points Web-safe.

## Status Legend
- `[ ]` Planned
- `[~]` In progress
- `[x]` Implemented & verified (unit + live read-only where credentials exist)

---

## Task 1 — CardDAV Contacts (`RFC 6352`)
**Status:** `[x]`

- **Scope:**
  - Add a Web-safe CardDAV contact configuration & provider factory (`createCardDavContactProvider`) implementing `EwsContactProvider` (list, search, create, update, delete) using vCard 3.0/4.0 (`VCARD`) parsing & serialization (`FN`, `N`, `ORG`, `TITLE`, `EMAIL`, `TEL`, `UID`, `ETag` conditional writes).
  - Support well-known discovery (`/.well-known/carddav`), `PROPFIND` principal/addressbook-home discovery, `addressbook-query` / `addressbook-multiget` `REPORT`, `PUT` with `If-Match`/`If-None-Match`, and `DELETE`.
  - Wire CardDAV accounts into Studio Contacts (`StudioContactsPage` / `studio_contacts.dart`) alongside Exchange EWS/ActiveSync.
- **Verification:**
  - Unit tests with a local TLS mock CardDAV server (discovery, vCard 3.0/4.0 parsing, CRUD, `If-Match` conflict detection, bounded limits).
  - Live read-only smoke test against `dav.mailbox.org` using `MBOX_LOGIN`/`MBOX_PW` from `../.env` (never mutating live contacts).

---

## Task 2 — Microsoft 365 Graph Parity (Calendar, Contacts, OOF, Folders)
**Status:** `[x]`

- **Scope:**
  - Expand `MailOAuthConfiguration` (`packages/quds_mail_transport/lib/src/cloud/configuration.dart`) with explicit opt-in scopes (`includeCalendar`, `includeContacts`, `includeMailboxSettings`) so existing minimal-scope mail grants stay unchanged.
  - Implement `MailOofProvider` (`/me/mailboxSettings` `automaticRepliesSetting`) and `MailFolderManagementProvider` (`/me/mailFolders` `POST`/`PATCH`/`DELETE`) and `MailMeetingResponder` (`/me/messages/{id}` / `/me/events/{id}` RSVP) on `CloudMailProvider` for Microsoft Graph.
  - Add `GraphCalendarReader` (implementing `EwsCalendarCategoryWriter` + `EwsCalendarMeetingResponder` over `/me/calendars`, `/me/calendarView`, `/me/events`, `accept`/`tentativelyAccept`/`decline`) and `GraphContactProvider` (implementing `EwsContactProvider` over `/me/contacts` + `/users` org directory search).
  - Expose Web-safe factories `createGraphCalendarReader` and `createGraphContactProvider` and wire into Studio Calendar/Contacts.
- **Verification:**
  - Unit tests with mock Graph HTTP transport covering OOF, Folder CRUD, Calendar agenda/CRUD/RSVP, Contacts CRUD/directory, and scope guards.

---

## Task 3 — Google Calendar & People (Contacts)
**Status:** `[x]`

- **Scope:**
  - Add explicit opt-in scopes on `MailOAuthConfiguration` for Google Calendar (`calendar` / `calendar.readonly`) and Google People (`contacts` / `contacts.readonly`), plus allowlisted hosts `www.googleapis.com` and `people.googleapis.com` in `cloud/native/http.dart`.
  - Implement `GoogleCalendarReader` (`EwsCalendarWriter` + `EwsCalendarMeetingResponder` over Calendar API v3 `/calendar/v3/users/me/calendarList` and `/calendars/{id}/events`) and `GoogleContactProvider` (`EwsContactProvider` over People API v1 `/v1/people/me/connections`, `createContact`, `updateContact`, `deleteContact`, `searchContacts`).
  - Expose Web-safe factories `createGoogleCalendarReader` and `createGoogleContactProvider`.
- **Verification:**
  - Unit tests with mock Google Calendar v3 & People v1 HTTP responses covering pagination, all-day vs timed events, RSVP attendee status update, contact CRUD, and ETag conflicts.

---

## Task 4 — Exchange Hybrid Auth, EWS Streaming Push & Autodiscover / Autoconfig
**Status:** `[x]`

- **Scope:**
  - **Hybrid Modern Auth (HMA):** Allow `MailEwsAuthentication.bearer` on ActiveSync (`EasTransport`) so on-premises Exchange Hybrid and Entra-backed ActiveSync endpoints accept OAuth2 `Authorization: Bearer <token>` over verified TLS.
  - **EWS Push (`MailFolderPushProvider`):** Implement `Subscribe` (`StreamingSubscriptionRequest`) + `GetStreamingEvents` + `Unsubscribe` on `NativeMailEwsProvider` so EWS gets instant inbox push notifications matching ActiveSync `Ping`.
  - **Account Discovery (`discoverMailServer`):** Implement Web-safe `MailServerDiscovery` supporting:
    1. Thunderbird Autoconfig (`https://autoconfig.<domain>/mail/config-v1.1.xml` and `https://<domain>/.well-known/autoconfig/mail/config-v1.1.xml`)
    2. Exchange Autodiscover v2 (`https://autodiscover-s.outlook.com/autodiscover/autodiscover.json/v1.0/<email>?Protocol=ActiveSync|EWS` and `https://autodiscover.<domain>/...`)
    3. RFC 6186 DNS SRV hints (`_imaps._tcp`, `_submissions._tcp`, `_caldavs._tcp`, `_carddavs._tcp`)
    Strictly HTTPS-only, explicit user confirmation before applying, never transmitting passwords during discovery.
- **Verification:**
  - Unit tests for ActiveSync Bearer auth, EWS streaming push subscribe/events/unsubscribe, Autoconfig XML, and Autodiscover JSON v2 parsing.
  - Live read-only smoke tests against `EWS_SERVER` (EWS streaming subscribe + ActiveSync), `autoconfig.mailbox.org` (Autoconfig XML), and `O365_LOGIN` (Autodiscover v2).

---

## Task 5 — IMAP `IDLE` Push, `XOAUTH2`, & IMAP Folder Management
**Status:** `[x]`

- **Scope:**
  - Add `MailFolderPushProvider` on `NativeMailImapProvider` using IMAP `IDLE` (RFC 2177) with bounded heartbeat timeout and clean `DONE` cancellation.
  - Add `MailFolderManagementProvider` on `NativeMailImapProvider` (`CREATE`, `RENAME`, `DELETE` with mailbox name safety validation and Inbox protection).
  - Add optional `MailImapAuthentication.xoauth2` (SASL `XOAUTH2` for IMAP & SMTP) using host-supplied bearer tokens from the credential vault.
- **Verification:**
  - Unit tests with a local TLS fake IMAP server covering `IDLE` notification & cancellation, `CREATE`/`RENAME`/`DELETE` folder management, and `XOAUTH2` SASL handshake.
  - Live read-only smoke test against `imap.mailbox.org` using `MBOX_LOGIN`/`MBOX_PW` from `../.env` (connect, list folders, `IDLE` + clean `DONE`, zero mutations).

---

## Task 6 — JMAP Core Mail (`RFC 8620`/`8621`) & S/MIME / OpenPGP Foundation
**Status:** `[x]`

- **Scope:**
  - **JMAP Mail (`quds_mail_transport/lib/src/jmap/`):** Add Web-safe `MailJmapConfiguration` + `createMailJmapProvider` implementing `MailProvider`, `MailSubmissionProvider`, `MailFolderManagementProvider`, and `MailProviderSearch` over JMAP session discovery (`/.well-known/jmap`), `Mailbox/get`, `Mailbox/set`, `Email/query`, `Email/get`, `Email/changes` delta sync, `Email/set`, `Blob/download`, `Blob/upload`, and `EmailSubmission/set`.
  - **S/MIME & OpenPGP Security Inspection (`quds_mail_core` / `quds_mail_mime`):** Add structured MIME cryptographic envelope inspection (`MailCryptoStatus`: none, smimeSigned, smimeEncrypted, pgpMimeSigned, pgpMimeEncrypted, pgpInlineSigned, pgpInlineEncrypted) detecting `multipart/signed`, `application/pkcs7-mime`, `application/pkcs7-signature`, `application/pgp-encrypted`, `application/pgp-signature`, and armored PGP blocks, plus honest status badges in the mail reader model without fabricating cryptographic verification.
- **Verification:**
  - Unit tests with a local TLS mock JMAP server (session discovery, mailboxes, delta sync, search, mutations, blob download/upload, submission).
  - Unit tests for S/MIME & OpenPGP MIME classification across signed, encrypted, malformed, and mixed messages.

---

# Phase 2 — CLI + Studio GUI Parity, Push/iTIP/SMTP, Rules & Crypto Details

## Task 7 — CLI Parity: Discovery, Mail, Contacts & Multi-Provider Calendar (`crispoffice_cli`)
**Status:** `[x]`

- **Scope:**
  - Extend `Account` / `AccountCatalog` (`packages/crispoffice_cli/lib/src/accounts.dart`) for `carddav`, `jmap`, `imap`, `graph`, and `google` accounts while preserving compatibility with Studio's shared `crispoffice.tasks.accounts.v2` catalog.
  - Add `crispoffice accounts discover <email>` (HTTPS-only Autoconfig XML, Autodiscover v2, DNS SRV; human + `--json` output, never sending passwords).
  - Add `crispoffice accounts add` support for `carddav`, `jmap`, and `imap` alongside `ews`, `caldav`, `google`, `graph`.
  - Add `crispoffice contacts` command group (`list`, `search`, `add`, `delete`) across EWS, ActiveSync, CardDAV, Microsoft Graph, and Google People.
  - Add `crispoffice mail` command group (`folders`, `list`, `read` with `cryptoStatus`, `search`, `oof`, `folder-create`, `folder-rename`, `folder-delete`, `watch` via ActiveSync `Ping`/EWS Streaming/IMAP `IDLE`/JMAP SSE) across EWS, ActiveSync, IMAP, and JMAP.
  - Wire `graph` and `google` accounts into `crispoffice calendar` (`calendar_client.dart`).
- **Verification:**
  - Unit tests (`packages/crispoffice_cli/test/cli_parity_test.dart`) with local TLS mock servers.
  - Opt-in live read-only CLI smoke tests (`CRISPOFFICE_LIVE_TESTS=1`) against `dav.mailbox.org`, `imap.mailbox.org`, `autoconfig.mailbox.org`, `O365_LOGIN`, and `EWS_SERVER`.

---

## Task 8 — iCalendar `.ics` iTIP Invites, JMAP `EventSource` Push & SMTP `XOAUTH2`
**Status:** `[x]`

- **Scope:**
  - Add RFC 5545/6047 iTIP invite parser & `METHOD:REPLY` generator in `quds_mail_mime` (`src/ical_invite.dart`) so IMAP/JMAP/Gmail accounts can read `.ics` `METHOD:REQUEST` invites and generate `ACCEPTED`/`TENTATIVE`/`DECLINED` replies.
  - Add JMAP `EventSource` SSE push (`MailFolderPushProvider`, RFC 8620 §7.3) on `NativeMailJmapProvider`.
  - Add native SMTP submission provider (`createMailSmtpSubmissionProvider`) in `quds_mail_transport` supporting verified TLS/STARTTLS with `password`, `xoauth2`, and `oauthBearer` SASL auth.
- **Verification:**
  - Unit tests for `.ics` iTIP parsing & reply generation, JMAP `EventSource` push notification + cancellation, and loopback TLS SMTP `XOAUTH2` submission.

---

## Task 9 — Studio GUI Wiring: Calendar, Contacts, Crypto Badge, Discovery & JMAP/CardDAV Setup
**Status:** `[~]`

- **Scope:**
  - Surface `MailCryptoStatus` in `quds_mail_ui` (`MailReaderPresentation` + `MailMessageView`) with honest unverified/details badges for S/MIME and OpenPGP.
  - Wire `'graph'` (Microsoft 365) and `'google'` (Gmail) into `studio_calendar.dart`, `studio_contacts.dart`, and `studio_productivity_accounts.dart`.
  - Wire `discoverMailServer` ("Auto-detect settings" with explicit confirmation preview), CardDAV & JMAP account setup, and OAuth scope opt-ins (`includeCalendar`, `includeContacts`, `includeMailboxSettings`) into Studio account setup / connections dialogs.
- **Verification:**
  - Unit & widget tests in `packages/quds_mail_ui/test/` and `packages/quds_office_editor/example/test/`.

---

## Task 10 — Server-Side Inbox Rules (EWS + Graph) & Deep S/MIME / OpenPGP Metadata Parsing
**Status:** `[ ]`

- **Scope:**
  - Add `MailServerRulesProvider` (`listRules`, `createRule`, `deleteRule`) on Microsoft Graph (`/me/mailFolders/inbox/messageRules`) and Exchange EWS (`GetInboxRules` / `UpdateInboxRules`), plus `crispoffice mail rules` CLI subcommand.
  - Add ASN.1 DER CMS/PKCS#7 parser (signer certificate subject/issuer, digest algorithm, validity window) and RFC 4880 OpenPGP packet header parser (key ID, signature/cipher algorithm, hash algorithm) in `quds_mail_mime`, surfaced on `MailCryptoStatus` without fabricating CA/WoT trust.
- **Verification:**
  - Unit tests with DER PKCS#7 & RFC 4880 OpenPGP binary fixtures and mock Graph/EWS Inbox Rules responses.

---

## Task 11 — Mobile OAuth2 Callback Hook (`iOS`/`Android`) & Full CLI + GUI + Live Verification
**Status:** `[ ]`

- **Scope:**
  - Enable `authorizeMailCloud` on iOS/Android via an explicit host-provided `customRedirectUri` + `waitForCallback` hook (preserving PKCE S256, random state, and exact redirect verification for `ASWebAuthenticationSession` / Android Custom Tabs).
  - Run full regression tests across `quds_mail_core`, `quds_mail_mime`, `quds_mail_transport`, `quds_mail_ui`, `crispoffice_cli`, and Studio tests, plus live read-only CLI & transport verification against `.env` endpoints.
- **Verification:**
  - Mobile OAuth callback unit tests + full workspace test suite + live read-only smoke test pass.
