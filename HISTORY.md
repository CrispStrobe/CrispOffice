# CrispOffice Completed Plan History

Archive of completed tasks moved out of [PLAN.md](PLAN.md) so the active plan remains a lean, actionable todo list.

---

## Phase 1 — Transport & Protocol Parity (Completed 20 December 2026)

- **[x] Task 1 — CardDAV Contacts (`RFC 6352`)** (`011f8f9aa`)
  - Web-safe `CardDavConfiguration`, lossless vCard 3.0/4.0 codec (`packages/quds_mail_transport/lib/src/carddav/vcard.dart`), native `NativeCardDavContactProvider` (`PROPFIND Depth:1` + batched `addressbook-multiget` with ETag caching + `If-Match`/`If-None-Match` CRUD), Studio Contacts wiring (`studio_contacts.dart`), unit + live read-only test against `https://dav.mailbox.org/`.
- **[x] Task 2 — Microsoft 365 Graph Parity (Calendar, Contacts, OOF, Folders)** (`4ab5e809d`)
  - Opt-in OAuth scopes (`includeCalendar`, `includeContacts`, `includeMailboxSettings`), `MailOofProvider` + `MailFolderManagementProvider` + `MailMeetingResponder` on `ApiMailCloudProvider`, `ApiGraphCalendarReader`, `ApiGraphContactProvider`, Web-safe factories, unit tests (`254/254`).
- **[x] Task 3 — Google Calendar v3 & People v1** (`82981061a`)
  - Allowlisted `www.googleapis.com` & `people.googleapis.com`, `ApiGoogleCalendarReader`, `ApiGoogleContactProvider`, Web-safe factories, unit tests (`60/60`).
- **[x] Task 4 — Exchange Hybrid Auth, EWS Streaming Push & Discovery** (`4dfae7434`)
  - ActiveSync `MailEwsAuthentication.bearer`, EWS `MailFolderPushProvider` (`Subscribe` `StreamingSubscriptionRequest`, `GetStreamingEvents`, `Unsubscribe`), HTTPS-only credential-free `discoverMailServer` (Autoconfig XML, Autodiscover v2 JSON, RFC 6186/6764 DNS SRV). Unit + live read-only verified against `autoconfig.mailbox.org` & `autodiscover-s.outlook.com`.
- **[x] Task 5 — IMAP `IDLE` Push, `XOAUTH2`, & IMAP Folder Management** (`9b202c0fa`)
  - `MailFolderPushProvider` (`IDLE`/`DONE`), `MailFolderManagementProvider` (`CREATE`/`RENAME`/`DELETE` with `INBOX` protection), and `XOAUTH2` SASL on `NativeMailImapProvider`. Unit + live read-only verified against `imap.mailbox.org`.
- **[x] Task 6 — JMAP Core Mail (`RFC 8620`/`8621`) & S/MIME / OpenPGP Inspection** (`4fab95e9f`)
  - `createMailJmapProvider` (`Mailbox/get`/`set`, `Email/query`/`get`/`changes`/`set`/`import`, `Blob/download`/`upload`, `EmailSubmission/set`), `MailCryptoStatus` MIME envelope classification.

---

## Phase 2 — CLI + Studio GUI Parity, Push/iTIP/SMTP, Rules & Mobile OAuth (Completed 20 December 2026)

- **[x] Task 7 — CLI Parity (`crispoffice_cli`)** (`d748bd960`)
  - Extended `AccountCatalog` and `calendar_client.dart` for `carddav`, `jmap`, `imap`, `graph`, `google`; added `accounts discover`, `mail` (`folders`, `list`, `read`, `search`, `oof`, `folder-create`, `folder-rename`, `folder-delete`, `watch`), `contacts` (`list`, `search`, `add`, `delete`). Unit + live read-only verified against `mailbox.org`.
- **[x] Task 8 — iCalendar `.ics` iTIP Invites, JMAP `EventSource` SSE Push & SMTP `XOAUTH2`** (`0c56df002`)
  - RFC 5545/6047 `.ics` `METHOD:REQUEST` parser & `METHOD:REPLY` MIME builder (`quds_mail_mime/lib/src/ical_invite.dart`), JMAP `EventSource` SSE `MailFolderPushProvider`, verified TLS/STARTTLS SMTP submission provider (`PLAIN`, `XOAUTH2`, `OAUTHBEARER`).
- **[x] Task 9 — Studio GUI Wiring & Reader Crypto Badge** (`5b15e09e1`)
  - Surfaced `MailCryptoStatus` badge + tooltip in `quds_mail_ui`, wired `graph` & `google` into `studio_calendar.dart`, `studio_contacts.dart`, `studio_productivity_accounts.dart`, added **Auto-detect** + **Add CardDAV / JMAP** to `studio_connections_dialog.dart`.
- **[x] Task 10 — Server-Side Inbox Rules (EWS + Graph) & Deep CMS / OpenPGP Metadata** (`e7d2a58a6`)
  - `MailServerRulesProvider` on Graph & EWS + `crispoffice mail rules` CLI, bounded ASN.1 DER CMS/PKCS#7 signer CN/email/digest parser and RFC 4880 OpenPGP packet header parser in `crypto_inspect.dart`.
- **[x] Task 11 — Mobile OAuth2 PKCE Custom-Scheme Hook & Phase 2 Verification** (`1005cf9e2`)
  - `authorizeMobileMailCloud` / `authorizeMobileOAuthSession` enforcing RFC 8252 reverse-DNS custom schemes, PKCE S256, and strict state/callback validation. Full test suite + `CRISPOFFICE_LIVE_TESTS=1` pass.
