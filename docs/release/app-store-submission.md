# CrispOffice — Mac App Store submission package

App Store Connect app id 6837406661, bundle id `com.crispstrobe.crispoffice`,
recorded category Productivity. Draft prepared 20 November 2026; updated
16 December 2026 for the optional BYOK writing assistant. Items marked
**owner** need a decision or information only the owner has. Code blocks are
proposed listing and policy text, subject to release review.

**Release revalidation required:** the assistant changes the feature and data
flow facts underlying the earlier submission. Before submitting a build that
includes it, the owner must review the current App Store Connect questionnaires,
category, age rating, territories, App Privacy declarations and encryption
answers against the shipped build and the platform's current requirements.
Historical answers below are not approvals for the new release. The linked
English and German public privacy policies also need a separate website update
before release; this draft does not publish those changes.

## 1. Availability and China compliance

- The earlier draft recommended excluding China mainland. **Owner**: review
  the actual availability selection and any applicable filing or assessment
  requirements before changing or confirming distribution there.
- The previous answers about security assessment and AIGC services must be
  revalidated. CrispOffice now includes an optional conversational assistant
  that generates and revises text through a user-configured inference endpoint.
  It does not bundle an LLM or supply a shared inference account, but those
  implementation choices do not establish an answer to either questionnaire.
- The existing local proofing tools (Hunspell, Harper, spaCy, language
  identification and Arabic morphology) remain separate from this assistant.
  No new Yes/No compliance answer is prescribed by this draft.

## 2. Listing text (English, primary)

Name (30): `CrispOffice`

Subtitle (30):
```
Documents, mail and proofing
```

Promotional text (170):
```
Write, check and send in one app: Word, Excel and PowerPoint documents, a mail client, and offline spelling and grammar checking for English, German and Arabic.
```

Description (4000):
```
CrispOffice is an office suite for the Mac with local document editing and proofing, mail, and an optional AI writing assistant.

DOCUMENTS
• Open, edit and save Word (.docx, legacy .doc), Excel (.xlsx) and PowerPoint (.pptx) files.
• Faithful page layout with headers, footers, footnotes, tables, lists, sections and comments.
• Right-to-left text and mixed Arabic/Latin documents.
• Citations and bibliographies from your Zotero library.
• Run VBA-style macros on documents.

PROOFING, OFFLINE
• Spelling for many languages using Hunspell dictionaries you choose in the Downloads manager.
• English grammar and style checking.
• German grammar: agreement, case after prepositions and verb position.
• Arabic: hamza and ta marbuta spelling, verb mood and number–gender agreement, with context-aware word analysis.
• Automatic language detection per paragraph.
• These spelling and grammar checks run on your Mac.

OPTIONAL AI WRITING ASSISTANT
• Draft, rewrite, shorten, translate or summarize text using your chosen provider and model, with your own API key when required.
• Choose selected text, document text or no document context, and inspect the shared text before sending.
• Send passes your message, chosen context and recent conversation directly to the configured endpoint. Load models separately requests its model catalog. Neither happens automatically on startup or while typing.
• Review an insertion or replacement before applying it as one undoable edit. AI answers can contain errors; check them before use.
• Provider charges, processing locations and data policies depend on the service and account you choose.

MAIL
• Connect your existing accounts (IMAP/SMTP, Microsoft 365, Exchange, Gmail).
• Read, write, reply and forward with attachments; work offline with a local outbox.
• Credentials use your selected storage: the system keychain, a chosen macOS keychain, an encrypted vault, or session memory.

PRIVACY
CrispOffice has no tracking, no analytics and no account with us. Language packs are downloaded when you choose them. Connected features communicate directly with their providers, including mail, Zotero and the optional AI endpoint; there is no shared CrispOffice inference proxy. Review the chosen provider's terms before sending confidential or personal information.
```

Keywords (100, comma-separated, no spaces):
```
word,docx,excel,xlsx,powerpoint,pptx,spell checker,grammar,arabic,german,mail,email,office,zotero
```
(Check the length in App Store Connect; drop `zotero` first if over 100.)

What's New (first version): `First release.`

## 3. Listing text (German, optional localization)

Subtitle: `Dokumente, Mail und Korrektur`

Promotional text:
```
Schreiben, prüfen und senden in einer App: Word-, Excel- und PowerPoint-Dokumente, ein Mailprogramm und Rechtschreib- und Grammatikprüfung offline für Deutsch, Englisch und Arabisch.
```

Description: translate section 2 when the English text is approved (**owner**:
include German and Arabic localizations?).

## 4. URLs and contact

- Support URL: `https://www.crispstro.be/en/apps/crispoffice/` (app page with
  a Support section: e-mail, GitHub issues, privacy link; German page
  `/de/apps/crispoffice/`).
- Marketing URL (optional): the same app page.
- Privacy Policy URL: `https://www.crispstro.be/en/crispoffice-privacy/`
  (German: `https://www.crispstro.be/de/crispoffice-datenschutz/`). The app's
  About dialog links it (guideline 5.1.1), alongside the provider and contact
  details that every CrispStrobe app shows there.
- **Release prerequisite — separate website work:** revise and review both
  public policies before releasing the assistant. The pre-assistant claims
  that documents always stay on the Mac and that no personal data is shared
  do not describe an explicit request to an external AI provider. Section 6
  supplies proposed replacement text, including an optional-AI paragraph for
  the German policy. Neither public page has been changed by this document.
- Copyright: **owner** (e.g. `2026 Christian Ströbele`).
- Review contact name, phone and email: entered in App Store Connect only.

## 5. App Privacy ("nutrition label")

**Owner revalidation required.** Do not reuse the previous "No, we do not
collect data from this app" answer without reassessing the current form,
its definitions and the actual release configuration. Relevant code facts:

- No analytics, crash reporting, advertising or tracking SDK in the app or its
  packages (no Firebase, Sentry, Crashlytics or similar).
- Connected destinations include the user's mail providers (including
  Microsoft Graph and the Gmail API), Hugging Face for chosen language packs,
  Zotero, and the user-configured AI inference endpoint. Assistant requests
  go directly to that endpoint; CrispOffice supplies no shared inference proxy.
- Explicit **Send** transmits the prompt, chosen document context and bounded
  recent conversation. Included document context contains the chosen text,
  scope and truncation flags; filenames, document IDs, revision counters and
  selection coordinates stay local. **No document context** omits that document
  payload, but the prompt
  and recent conversation are still sent. **Load models** sends a separate
  authenticated catalog request when authentication is configured; it does not
  send document text. Opening the app or typing does not start model requests.
- Native keys use the selected credential backend: OS storage, a chosen macOS
  keychain, an encrypted vault or session memory. Browser assistant keys use
  session memory by default. Non-secret preferences are stored separately.
  Authentication sends the configured API key to the selected endpoint when
  required; keys are not written into documents or conversation messages.
- Accepted assistant fragments store self-declared origin information in DOCX
  and ODT: chosen endpoint origin, model names, task, observation time and
  hashes. This record excludes keys, prompts, filenames and source text, but
  document recipients can inspect it. Explicit copying with AI information
  includes the answer and record in a portable JSON bundle; text-only copying
  omits the record. These records are unsigned and do not authenticate origin.
- The receiving provider can process the request and its network metadata.
  Retention, model-training use, onward processing and processing location
  depend on the selected endpoint, account settings and provider terms. This
  draft makes no claim that an external provider collects no data.

The final App Privacy answers must account for these flows using the current
platform definitions and any applicable exceptions. BYOK, direct connections
and an optional feature do not by themselves determine those answers. Revisit
them when providers, telemetry, sync, relays or other data flows change.

## 6. Privacy policy (draft, host publicly)

```
CrispOffice Privacy Policy

CrispOffice works without a CrispOffice account and does not include analytics, advertising or tracking. It stores your working data locally and connects to optional services that you configure or request.

Document editing and the installed spelling and grammar checks run on your Mac. Connected features can send information outside your device as described below.

When you add a mail account, CrispOffice connects directly from your Mac to that mail provider. Mail, addresses and attachments are processed by that provider and stored in the app's local mail data.

The optional AI writing assistant uses the provider, model and API endpoint you select. When you choose Send, your prompt, chosen document context and a bounded portion of the recent conversation are sent directly to that endpoint. Included document context contains the selected or bounded document text, its scope and truncation flags. Filenames, local document identifiers, revision counters and selection coordinates are not sent as context metadata. You can inspect the shared text, choose No document context, or leave the assistant unused. No document context still sends your prompt and recent conversation. Load models separately requests the endpoint's model catalog, with your API key if configured, but sends no document text. The app does not make model requests automatically on startup, when you open a document or while you type. CrispOffice supplies no shared inference proxy. The selected provider receives these requests and ordinary network metadata; its terms and your account settings determine processing, retention, training use, onward processing and location. Review them before sending confidential or personal information. Provider charges may apply. You decide whether to apply an answer, and accepted edits can be undone. Accepted text can store self-declared AI-origin information in DOCX/ODT metadata: the chosen endpoint origin, requested and optional provider-reported model names, task, observation time and content hashes. That metadata contains no keys, prompts, filenames or source-document text, but recipients of the document can inspect it. Copy with AI information explicitly includes the answer and its record in a JSON bundle; ordinary text copying omits that record. These unsigned records do not authenticate the provider or establish legal compliance.

API keys, passwords and tokens use your selected native credential backend: the system credential store, a chosen macOS keychain, an encrypted vault or session memory. The browser assistant uses session memory for API keys by default. API keys authenticate requests to the configured endpoint; they are not included in document files or conversation text. Non-secret provider and model preferences are stored separately. You can remove a saved assistant key in its settings. Assistant conversation is held in panel memory and cleared when you clear or close the panel or change the open document. This does not delete requests or outputs already retained by the provider.

When you choose to download a dictionary or language model, CrispOffice fetches it from a public file host (Hugging Face). That host receives the download request and ordinary network metadata.

If you connect Zotero, CrispOffice reads your library through Zotero to insert citations.

Deleting the app and its container (~/Library/Containers/com.crispstrobe.crispoffice) removes data held in that container. Credentials kept in a system or custom keychain, documents saved elsewhere and data held by connected providers require separate removal through the relevant app controls, storage tools or provider.

Contact: <support address>
```

Proposed optional-AI paragraph for the German public policy; the rest of that
policy must also be reconciled with the English draft before publication:

```
Der optionale KI-Schreibassistent verwendet den von Ihnen gewählten Anbieter, das Modell und den API-Endpunkt. Erst wenn Sie „Senden“ wählen, übermittelt die App Ihre Nachricht, den gewählten Dokumentkontext und einen begrenzten Teil des bisherigen Gesprächs direkt an diesen Endpunkt. Der Dokumentkontext kann ausgewählten oder begrenzten Dokumenttext sowie Dokumentmetadaten enthalten. Sie können den freigegebenen Text prüfen, „Kein Dokumentkontext“ wählen oder den Assistenten ungenutzt lassen. Ohne Dokumentkontext werden weiterhin Ihre Nachricht und die letzten Gesprächsbeiträge übertragen. „Modelle laden“ ruft den Modellkatalog ab, gegebenenfalls mit Ihrem API-Schlüssel, und sendet keinen Dokumenttext. Beim App-Start, Öffnen eines Dokuments oder Tippen werden keine Modellanfragen automatisch ausgelöst. CrispOffice betreibt keinen gemeinsamen Inferenz-Proxy. Der gewählte Anbieter erhält die Anfragen und übliche Netzwerkmetadaten. Seine Bedingungen und Ihre Kontoeinstellungen bestimmen Verarbeitung, Speicherung, Nutzung zum Modelltraining, Weiterverarbeitung und Verarbeitungsort. Prüfen Sie diese vor der Übermittlung vertraulicher oder personenbezogener Inhalte. Es können Kosten beim Anbieter entstehen. Änderungen am Dokument übernehmen Sie erst nach Ihrer Prüfung und können sie rückgängig machen. API-Schlüssel nutzen in der nativen App den von Ihnen gewählten Zugangsdaten-Speicher; im Browser hält der Assistent sie standardmäßig nur im Arbeitsspeicher der Browsersitzung. Das Löschen des lokalen Gesprächs entfernt keine bereits beim Anbieter gespeicherten Daten.
```

## 7. Age rating (as submitted 20 November 2026)

**Historical record, not the rating for an assistant-enabled release. Owner**:
rerun the current questionnaire, including its treatment of AI-generated text,
chat capabilities and content, against the shipped configuration. Review the
resulting age rating, category and any available controls; do not assume the
previous 4+ result still applies.

Recorded step 1, in-app controls and capabilities:

| Question | Historical answer | Historical basis |
|---|---|---|
| Parental Controls | No | none in the app |
| Age Assurance | No | none in the app |
| Unrestricted Web Access | No | links open in the user's browser; HTML mail is converted to static styled text (`quds_mail_ui` reader presentation), nothing loads remotely |
| User-Generated Content | No | nothing users create is distributed through the app |
| Social Media | No | no feed or publishing |
| Social Media Disabled for Users Under 13 | No | not applicable |
| Messaging and Chat | **Yes** | the mail client lets users write to other people |
| Shared Location | No | |
| Advertising | No | |

Recorded content steps: **None / No** throughout (profanity, horror,
alcohol/drugs, dating, violence, sexual content, gambling, contests, medical).
The previous rationale considered user documents and mail rather than
AI-generated answers; it must be reassessed for the assistant.

Recorded result: **4+** calculated; age category **Not Applicable** (not Made
for Kids), no override, no age suitability URL.

## 8. Export compliance (encryption)

The app uses only standard cryptography:

- TLS for remote assistant endpoints and secured network connections (Dart's
  built-in TLS, not only Apple's APIs). Local loopback endpoints can use HTTP.
- AES-256-GCM with PBKDF2-HMAC-SHA256 (pointycastle) to protect stored
  credentials locally.
- NTLM/HMAC for Exchange authentication.
- No proprietary algorithms, no end-to-end messaging encryption, no S/MIME or
  OpenPGP yet.

**Owner**: revalidate encryption declarations against the release binary and
current questionnaire. The previous draft recorded these answers; they are not
a new export determination:

1. *Type of encryption:* **Standard encryption algorithms instead of, or in
   addition to, using or accessing the encryption within Apple's operating
   system.**
2. Distribution in France: **owner** must review the current follow-up and
   any documentation request before confirming availability. This draft does
   not determine whether a filing or supporting document is required.

Once the determination is accepted, set `ITSAppUsesNonExemptEncryption` in
`Runner/Info.plist` to match, so later uploads skip the question. Re-check
when S/MIME or OpenPGP is added.

## 9. Notes for the reviewer

```
CrispOffice supports local document editing and installed proofing offline. No CrispOffice account is needed. Mail, Zotero and the optional AI writing assistant connect to services configured by the user.

To try proofing: open the Downloads manager (toolbar), install "English (US)" spelling and the English grammar pack, then type in a new document; misspellings are underlined after a short pause.

Mail requires the reviewer's own IMAP/SMTP account. Local document editing and proofing do not require a mail account.

To inspect the assistant: open Documents, choose AI Assistant beside the ribbon tabs, then Connect provider. Choose a compatible endpoint and text model, and supply your own API key if that endpoint requires one. The assistant does not bundle an LLM or provide a shared service account. Load models requests the catalog; Send transmits the prompt, chosen document context and recent conversation directly to that endpoint. No model request occurs automatically on startup or while typing. The user can inspect or omit document context and must review an insertion or replacement before applying it. Local editing and proofing work without configuring AI.

The separate AI Assistant tools dialog is available in Documents, Sheets,
Slides, and PDF. Native Studio can use a directory selected by the user for
file tools. In Mail, Calendar, and Tasks the assistant uses a time-limited
view grant. Sending a prompt shares it with the configured provider, along
with the available tool names and argument schemas. Studio presents individual
tool requests for review before executing them. Studio separately presents
the tool result and provider endpoint before forwarding the result. Approved
results can include relative filenames, document content, form values, mail
subjects or plain text, or calendar and task data within the grant. Account
credentials and the live grant ticket stay in the local host.

Entitlements: network.client for mail, pack downloads, Zotero and explicitly requested assistant provider calls; network.server only for two temporary listeners on the loopback address 127.0.0.1: the OAuth sign-in redirect (Microsoft 365 and Gmail accounts) and the optional "Live MCP access" that a user grants to a local client for at most 10 minutes; user-selected read-write and app-scoped bookmarks to reopen documents the user picked.
```
(`network.server`: the listeners are the OAuth loopback in
`quds_mail_transport` `cloud/native/authorization.dart` and the productivity
grant in `quds_office_engine` `automation/productivity_grant.dart`.)

### Rejection of 12 December 2026 (automated check)

1. *Non-public API* (`ubiditransform_*`): the OCR helper linked the ICU library
   of macOS. It now uses SheenBidi from the bundled CrispEmbed runtime, and
   `build_macos_app.sh` fails if a binary in the app imports ICU functions.
   This needs a new build with a higher build number.
2. *`network.server`*: the app needs the entitlement. Without it, Microsoft 365
   and Gmail sign-in cannot receive the browser redirect. **Owner**: send this
   reply in App Store Connect before the old submission is cancelled, and put
   the same text in the App Review notes:

```
CrispOffice needs com.apple.security.network.server. It listens for incoming connections in two cases, both only on the loopback address 127.0.0.1, on a random port, and only for a short time. It never accepts connections from the network.

1. Sign-in to Gmail and Microsoft 365 mailboxes (OAuth 2.0 for native apps, RFC 8252, section 7.3). After the user clicks "Sign in with browser", the app opens a local listener and the default browser. Google or Microsoft then redirects the browser to http://127.0.0.1:<port> (Google) or http://localhost:<port> (Microsoft) with the sign-in result. The listener closes as soon as the result arrives, or when the user cancels. Without the entitlement the sandbox blocks this listener and users cannot add these accounts.

2. "Live MCP access" in Mail, Calendar and Tasks. The user can grant a program on the same Mac temporary read access to the items that are currently shown. The app then answers that program's requests on 127.0.0.1. The grant requires a random secret, expires after 10 minutes and can be revoked at any time.

To see the first case: open Mail, add a Gmail or Microsoft 365 account, enter a mailbox address and an application client ID, and click "Sign in with browser". While the app waits for the browser, "lsof -nP -iTCP -sTCP:LISTEN" lists CrispOffice on 127.0.0.1.

The non-public ICU functions (ubiditransform_open, ubiditransform_transform, ubiditransform_close) have been removed in the new build.
```

## 10. Screenshots

Mac App Store: 1 to 10 screenshots, 16:10, one of 1280×800, 1440×900,
2560×1600 or 2880×1800. Planned set, rendered on GitHub Actions (no GUI
automation on a personal machine), 2880×1800:

1. Word document with mixed English/Arabic text and proofing underlines.
2. German grammar suggestion popover ("Die Katzen auf dem Sofa schläft").
3. Excel workbook.
4. PowerPoint slide editing.
5. Mail reader with a message and attachment.
6. Downloads manager with language packs.
