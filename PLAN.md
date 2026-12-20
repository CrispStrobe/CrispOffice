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
**Status:** `[~]`

- **Scope:**
  - Add explicit opt-in scopes on `MailOAuthConfiguration` for Google Calendar (`calendar` / `calendar.readonly`) and Google People (`contacts` / `contacts.readonly`), plus allowlisted hosts `www.googleapis.com` and `people.googleapis.com` in `cloud/native/http.dart`.
  - Implement `GoogleCalendarReader` (`EwsCalendarWriter` + `EwsCalendarMeetingResponder` over Calendar API v3 `/calendar/v3/users/me/calendarList` and `/calendars/{id}/events`) and `GoogleContactProvider` (`EwsContactProvider` over People API v1 `/v1/people/me/connections`, `createContact`, `updateContact`, `deleteContact`, `searchContacts`).
  - Expose Web-safe factories `createGoogleCalendarReader` and `createGoogleContactProvider`.
- **Verification:**
  - Unit tests with mock Google Calendar v3 & People v1 HTTP responses covering pagination, all-day vs timed events, RSVP attendee status update, contact CRUD, and ETag conflicts.

---

## Task 4 — Exchange Hybrid Auth, EWS Streaming Push & Autodiscover / Autoconfig
**Status:** `[ ]`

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
**Status:** `[ ]`

- **Scope:**
  - Add `MailFolderPushProvider` on `NativeMailImapProvider` using IMAP `IDLE` (RFC 2177) with bounded heartbeat timeout and clean `DONE` cancellation.
  - Add `MailFolderManagementProvider` on `NativeMailImapProvider` (`CREATE`, `RENAME`, `DELETE` with mailbox name safety validation and Inbox protection).
  - Add optional `MailImapAuthentication.xoauth2` (SASL `XOAUTH2` for IMAP & SMTP) using host-supplied bearer tokens from the credential vault.
- **Verification:**
  - Unit tests with a local TLS fake IMAP server covering `IDLE` notification & cancellation, `CREATE`/`RENAME`/`DELETE` folder management, and `XOAUTH2` SASL handshake.
  - Live read-only smoke test against `imap.mailbox.org` using `MBOX_LOGIN`/`MBOX_PW` from `../.env` (connect, list folders, `IDLE` + clean `DONE`, zero mutations).

---

## Task 6 — JMAP Core Mail (`RFC 8620`/`8621`) & S/MIME / OpenPGP Foundation
**Status:** `[ ]`

- **Scope:**
  - **JMAP Mail (`quds_mail_transport/lib/src/jmap/`):** Add Web-safe `MailJmapConfiguration` + `createMailJmapProvider` implementing `MailProvider`, `MailSubmissionProvider`, `MailFolderManagementProvider`, and `MailProviderSearch` over JMAP session discovery (`/.well-known/jmap`), `Mailbox/get`, `Mailbox/set`, `Email/query`, `Email/get`, `Email/changes` delta sync, `Email/set`, `Blob/download`, `Blob/upload`, and `EmailSubmission/set`.
  - **S/MIME & OpenPGP Security Inspection (`quds_mail_core` / `quds_mail_mime`):** Add structured MIME cryptographic envelope inspection (`MailCryptoStatus`: none, smimeSigned, smimeEncrypted, pgpMimeSigned, pgpMimeEncrypted, pgpInlineSigned, pgpInlineEncrypted) detecting `multipart/signed`, `application/pkcs7-mime`, `application/pkcs7-signature`, `application/pgp-encrypted`, `application/pgp-signature`, and armored PGP blocks, plus honest status badges in the mail reader model without fabricating cryptographic verification.
- **Verification:**
  - Unit tests with a local TLS mock JMAP server (session discovery, mailboxes, delta sync, search, mutations, blob download/upload, submission).
  - Unit tests for S/MIME & OpenPGP MIME classification across signed, encrypted, malformed, and mixed messages.
