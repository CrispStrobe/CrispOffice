# CrispOffice iOS 1.0 — reply to Guideline 2.1 (18 December 2026)

Apple App Review notice **Guideline 2.1 - Information Needed - New App
Submission**, received for:

- App: CrispOffice (Apple app ID `6837406661`, bundle id
  `com.crispstrobe.crispoffice`)
- Platform/version: iOS 1.0, build **55** (build 55 is `VALID`; iOS listing and
  screenshots are complete)
- Submission ID: `e7b853f5-0a4b-4181-83f4-cbdbc2cb7d60`, submitted
  17 December 2026 3:21 PM PST
- Current submission state: `UNRESOLVED_ISSUES` (awaiting this reply)

This is a metadata/review-evidence request, not an app-code defect. The app's
local editing flow works without an account; the missing piece is a physical-
device screen recording and one consolidated reply placed in App Store Connect
and in App Review Information → Notes.

## Status of Apple's seven requested items

| # | Apple request | Status |
| --- | --- | --- |
| 1 | Screen recording on a physical device from launch through the typical flow (accounts, UGC reporting/blocking, paid content if present) | **Blocked — recording required.** No physical iPhone/iPad is connected to this Mac (`iPad (3)` and `iPhoneKE` are offline). A simulator recording from GitHub Actions does not satisfy Apple's explicit physical-device wording. Follow the recording script below on a real device with build 55. |
| 2 | Purpose, target audience, problem solved, value | Ready in the reply text below. |
| 3 | Setup and access instructions, demo account or sample files | Ready: no account, no demo credentials; bundled sample DOCX/XLSX/PPTX/PDF open at launch. |
| 4 | External services, tools, platforms | Ready: no CrispOffice backend, analytics, ads or tracking; optional AI, Tavily, Hugging Face, mail/calendar/task providers, Zotero and link-safety lists are listed below. |
| 5 | Regional differences or confirmation of consistency | Ready: no region-specific features/content; English, German, Arabic UI. |
| 6 | Regulated industry or third-party protected material | Ready: general productivity app, no regulated service, bundled samples are CrispOffice-generated, open-source licences listed in-app. |
| 7 | In-app purchases | Ready: none; no IAP, subscriptions, restore purchases or paid content in the app. |

## Apply the response

Do not send the Resolution Center reply until the physical-device recording is
attached and the App Review Information notes name it.

1. Record the video on a physical iPhone/iPad running **build 55** using the
   script below. Use the built-in iOS Screen Recording control from Control
   Center and start from the Home Screen so the launch is visible. Keep the
   video continuous (no cuts) and avoid notifications, personal documents,
   account passwords or API keys.
2. Attach the video in App Store Connect → **App Review Information** →
   Attachment. Alternatively, host the file at a direct HTTPS URL and run the
   repository workflow, which uploads it through the App Store Connect API and
   updates the notes automatically:

   ```sh
   gh workflow run macos-app-weekly.yml \
     --repo CrispStrobe/CrispOffice --ref ci/apple-store-20261217 \
     -f sign=attach-review \
     -f review_attachment_url='https://example.invalid/CrispOffice-iOS-1.0-build55-physical-iPhone.mp4' \
     -f review_attachment_name='CrispOffice-iOS-1.0-build55-physical-iPhone.mp4'
   ```

   The attachment filename in the notes comes from the uploaded file. If you
   attach through the App Store Connect website instead, upload the same file
   and then refresh the notes so section 1 names the attached file:

   ```sh
   gh workflow run macos-app-weekly.yml \
     --repo CrispStrobe/CrispOffice --ref ci/apple-store-20261217 \
     -f sign=ios-review-notes
   ```

   `ios-review-notes` detects a completed attachment on the iOS review detail
   and writes "Attached: `<filename>`…" into section 1. The file can also be
   uploaded directly by the script's owner with
   `python3 .github/apple_release.py attach-review <path>` when the `ASC_KEY_*`
   environment variables are present.
3. Verify with the read-only inspection workflow:

   ```sh
   gh workflow run macos-app-weekly.yml \
     --repo CrispStrobe/CrispOffice --ref ci/apple-store-20261217 \
     -f sign=inspect
   ```

   The log must show `Guideline 2.1 notes present: True` and
   `physical-device recording attached: True`, plus the attachment listed as
   `COMPLETE`.
4. Open App Store Connect → CrispOffice → App Review → the unresolved iOS
   submission → Reply, paste the reply text below (section 1 must name the
   attached file), and send it. App Store Connect's public API has no endpoint
   for posting Resolution Center replies, so this final send is a web-UI step.
5. If the notes still show the "Not yet attached" wording (for example because
   the notes were saved by `prepare-ios` before recording), re-run
   `ios-review-notes` after attaching the video and before sending the reply.

## Physical-device recording script (2–4 minutes)

Requirements: a physical iPhone or iPad on a current iOS/iPadOS version with
CrispOffice 1.0 build 55 installed (internal TestFlight or a release build).
Use only the built-in sample documents. Network is optional; local editing
works offline.

Start the screen recording, then immediately show the Home Screen and tap the
CrispOffice icon so the recording includes launch.

| Time | Action | What Apple should see |
| --- | --- | --- |
| 0:00 | Home Screen → tap **CrispOffice** | App launches directly into Documents with the bundled `CrispOffice product brief.docx` open. No sign-in, paywall or account prompt. |
| 0:10 | Tap in the document body and type a short sentence (for example `Reviewed on iPhone.`); select a word and apply **Bold** or a font-size change from the Home ribbon; undo and redo. | Real on-device editing and formatting updates immediately. |
| 0:35 | Open **File → Save As…**, save a copy into Files (for example On My iPhone), confirm the save, then use **File → Share…** and show the iOS share sheet before dismissing it. | Files integration, saving and sharing work without an account. |
| 1:00 | Tap **Spreadsheets** in the title-bar workspace switcher. Tap a cell in `Budget.xlsx`, enter a number or formula (for example `=SUM(...)` over a visible range), and confirm the result/selection. | Spreadsheet editing and formula calculation work. |
| 1:25 | Tap **Presentations**, open `Studio deck.pptx`, select a slide and edit its title text; show the slide thumbnail selection. | Presentation editing works. |
| 1:50 | Tap **PDF**, open the sample PDF and scroll to a later page; if the PDF ribbon offers annotation tools, add a highlight or note, otherwise show page navigation/search. | PDF viewing and available PDF actions work. |
| 2:10 | Return to **Documents**. Tap the **gear** → **Downloads**, show the spelling/grammar/language pack list. Optionally install an English spelling pack and type a misspelled word in the document to show the proofing underline (skip the download if offline; showing the catalog is enough). | Settings and optional on-demand downloads are visible; core editing already works without them. |
| 2:40 | Tap the **person** icon → show **Local account** and **About**; open **Open-source licences** briefly and also point out the Privacy Policy link. | There is no account creation, login or account deletion. |
| 3:00 | (Optional, only if no private key is present) Tap the **sparkle** to show the optional AI assistant panel and its settings/provider prompt. Do not send any request containing private data or keys. | AI is optional and off until the user configures a provider. |
| 3:20 | Return to Documents and stop the recording. | App remains responsive at the end of the flow. |

Do not show notification banners, personal files, email addresses, API keys or
provider passwords. Name the finished file consistently, for example
`CrispOffice-iOS-1.0-build55-physical-iPhone.mp4`, and verify it plays before
uploading. If the upload rejects the size, trim pauses or record at 1080p/30 fps.

## Reply / App Review Information notes (paste after recording is attached)

The same text is stored in `.github/apple_release.py` (`IOS_REVIEW_RESPONSE`)
and written to App Review Information by `prepare-ios`, `ios-review-notes` and
`attach-review`. Replace `CrispOffice-iOS-1.0-build55-physical-iPhone.mp4` with
the actual attached filename if different. The text is kept under Apple's
4000-byte Notes-field limit.

```text
Response to Guideline 2.1 - Information Needed (iOS 1.0, build 55)

1. Device screen recording
Attached: CrispOffice-iOS-1.0-build55-physical-iPhone.mp4, a continuous screen recording made on a physical iPhone or iPad with build 55, starting at app launch from the Home Screen. It shows the complete local workflow below and contains no account, IAP or UGC flow.

2. Purpose, audience, value
CrispOffice is a local-first office workspace for iPhone and iPad. Users open, view and edit Word (.docx), Excel (.xlsx), PowerPoint (.pptx) and PDF files and save or export copies, without a CrispOffice account or Microsoft Office. Audience: individuals, students and small teams doing quick reviews and edits on iPhone/iPad. Value: files stay where the user chooses (device or Files); editing and layout run locally; proofing and AI are optional.

3. Setup and testing
No account, registration, login, demo credentials or subscription is needed. At launch the app opens bundled samples: "CrispOffice product brief.docx" (Documents), "Budget.xlsx" (Spreadsheets), "Studio deck.pptx" (Presentations) and a sample PDF. Use the Documents/Spreadsheets/Presentations/PDF buttons in the title bar to switch. The File menu (document icon) has New, Open..., Save, Save As..., Share..., Print..., Export PDF... and, in Word, Export ODT. Open/Save use the iOS Files picker. The gear opens Settings; Settings > Downloads installs optional spelling, grammar, language and OCR packs. The person icon is only "Local account" and About; there is no sign-up, login or account deletion. The sparkle opens the optional AI assistant, inactive until the user configures an OpenAI-compatible endpoint, model and key (or local Ollama). First Send asks permission, naming provider and data scope; edits are reviewed before applying. Web search is off by default and needs a separate Tavily key. Local editing needs no AI.

4. External services/tools/platforms
No CrispOffice backend, analytics, advertising or tracking. Network access occurs only on user action or to user-configured services:
- AI assistant: user-chosen OpenAI-compatible endpoint (presets: Nebius, Scaleway, Hetzner, OpenAI, Mistral, OpenRouter, Groq, Together AI, Cerebras, Google Gemini, Cohere, Hugging Face, Requesty, local Ollama, or custom URL), called directly with the user's key. Optional web search calls Tavily (api.tavily.com).
- On-demand downloads from Hugging Face (huggingface.co) for spelling, grammar, language and OCR packs; optional link-safety lists from raw.githubusercontent.com (phishdestroy/destroylist) and hole.cert.pl (CERT Polska).
- Optional Mail, Calendar, Tasks and Contacts: only accounts the user adds with their own providers (IMAP/SMTP, Gmail, Microsoft 365/Exchange or compatible servers), connected directly from the device.
- Optional Zotero library access for citations.
- Links open crispstro.be (support/privacy) or github.com (source).
No analytics, crash, advertising or social SDKs. System services: Files picker, share sheet, printing, photo picker only when inserting a photo (Info.plist).

5. Regional differences
None. No region-specific features, content or behavior; the app works the same in every territory where offered. Interface languages: English, German, Arabic.

6. Regulated industry / protected material
General-purpose productivity app, not a regulated medical, financial, legal or gambling service; gives no regulated advice or credentials. It opens user-supplied files and bundles no third-party copyrighted content or templates; built-in samples are generated by CrispOffice. Open-source components and licences are in Account > About > Open-source licences and the public repository. Microsoft, Word, Excel and PowerPoint are named only for file-format compatibility; CrispOffice is independent and not affiliated with Microsoft.

7. In-app purchases
None. No in-app purchases, subscriptions, restore purchases or paid content; all features are included with the app download.
```

## Why simulator CI screenshots are not a substitute

The repository's existing screenshot workflows (`app-store-screenshots.yml` and
`app-store-ipad-screenshots.yml`) render Mac screenshots from a widget test and
capture iPhone/iPad simulator screenshots with `flutter drive` on a GitHub
Actions macOS runner. That matches sibling repositories (CrispTuner,
CrisperWeaver, cometbeat, CrispCloud, CrispMath), which all produce store
screenshots from simulators or rendered widget trees and explicitly label them
as simulator evidence, not physical-device proof. None of those workflows runs
on a physical iPhone or iPad, and Apple's request here explicitly asks for a
recording of the app running on a physical device. Use them for listing art
and regression checks, not as the Guideline 2.1 recording.
