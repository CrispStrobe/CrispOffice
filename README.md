# CrispOffice

CrispOffice is an office workspace for documents, spreadsheets, presentations,
PDF, mail, tasks, and calendars. Its pure-Dart document engine also powers the
Flutter editing surfaces and report designer.

CrispOffice began as a fork of
[Quds Office Suite](https://github.com/MohammedAsaadAsaad/quds_office_suite) by
Mohammed Asaad Asaad. The engine is also used by
[CrispCloud](https://github.com/CrispStrobe/CrispCloud).

**Try it in the browser:** <https://crispstrobe.github.io/CrispOffice/> — the
workspace compiled to WebAssembly. It installs as a PWA and keeps working
offline after the first visit. Local document, spreadsheet, presentation and
PDF work runs in the browser; native integrations such as direct mail account
connections remain desktop-only.

## Workspace

| Area | What you can do |
| --- | --- |
| **Documents** | Edit DOCX, use comments and tracked changes, work with tables and fields, and manage citations with Zotero. Paste formatted text and images, or drop images onto the page. |
| **Spreadsheets** | Edit XLSX, calculate formulas, make charts, and use conditional formatting and validation. Import legacy XLS and exchange ODS files. |
| **Presentations** | Edit PPTX slides, shapes, and text, with animations, transitions, and a presenter view. |
| **PDF** | Read, annotate, fill forms, and organise pages. |
| **Mail, Tasks, Calendar, and Contacts** | Connect accounts and work in dedicated views. Contacts needs an Exchange account. Read, write, and sync capabilities depend on the provider. |
| **Reports and automation** | Design band reports for PDF, XLSX, or DOCX export. Use the documented MCP bridge and supported macro subsets. |
| **Command line and AI agents** | `crispoffice doc` and `crispoffice mcp` read, check, edit (tracked or not), compare, mail-merge, split, join, render and convert documents without the app. See the [CLI documentation](packages/crispoffice_cli/README.md#documents). |

Web links in mail, Word documents, and PDFs are checked on the device before
opening. In **Downloads → Link-safety data**, you can turn warnings on or off,
install additional domain lists, update them, or remove them. The
[shared Dart package and CLI](packages/crisp_link_safety) explain the built-in
rules and starter list.

## In-app writing assistant

In **Documents**, open **AI Assistant** beside the ribbon tabs to draft,
rewrite, shorten, translate, summarize, or ask questions about the open document.
Choose your own provider, API key and text model: presets include **Nebius,
Scaleway, Hetzner**, local **Ollama**, and other OpenAI-compatible services.
Model discovery and custom API roots are supported.

Choose selected text, document text, or no document context before sending.
Explicit assistant requests send the prompt, chosen context and bounded recent
conversation directly to the configured inference endpoint. This optional
feature can use a remote service; ordinary document editing remains local.
Review a proposed insertion or replacement, then apply it as one undoable edit.
The assistant shares the document operation contracts used by the CLI and MCP.
Filenames and local edit guards stay off the inference request. Accepted text
can retain self-declared AI-origin information in DOCX/ODT; inspect it in the
panel, with `crispoffice doc origin`, or through the read-only
`office_ai_origin` MCP tool. Explicit JSON copying carries the answer and its
record together. These unsigned records do not authenticate the provider or
establish that unmarked text was written by a person.
See the [assistant guide](docs/roadmaps/document-assistant.md) for setup,
credential storage, supported editing ranges, and browser behavior.
The [EU AI Act assessment](docs/roadmaps/document-assistant-ai-act.md) records
the remaining output-marking and publication work before a public release of
the assistant. The current implementation is not a compliance certification.

## Screenshots

Captured from CrispOffice using sample documents.

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/crispoffice/documents.png" alt="CrispOffice Documents editing a sample brief"/><br/><b>Documents</b></td>
    <td width="50%"><img src="docs/screenshots/crispoffice/spreadsheets.png" alt="CrispOffice Spreadsheets with a budget and chart"/><br/><b>Spreadsheets</b></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/crispoffice/presentations.png" alt="CrispOffice Presentations editing a sample slide"/><br/><b>Presentations</b></td>
    <td><img src="docs/screenshots/crispoffice/pdf.png" alt="CrispOffice PDF with a page preview sidebar"/><br/><b>PDF</b></td>
  </tr>
</table>

## Desktop shortcuts

| Action | macOS | Windows and Linux |
| --- | --- | --- |
| Paste with source formatting | Cmd+V | Ctrl+V |
| Paste as plain text | Cmd+Shift+V | Ctrl+Shift+V |
| Insert a line break inside a cell | Option+Enter | Alt+Enter |
| Print with preview | Cmd+P | Ctrl+P |
| Export to PDF with preview | Cmd+Shift+P | Ctrl+Shift+P |

Print and PDF export share controls for paper size, orientation, margins,
scaling, borders, and page range.

## Run from source

Use the Flutter SDK version in [.fvmrc](.fvmrc).

```bash
git clone https://github.com/CrispStrobe/CrispOffice.git
cd CrispOffice
flutter pub get
cd packages/quds_office_editor/example
flutter run -d macos
```

On Windows or Linux, select the corresponding desktop device.

On Windows, this script also builds from a long path and limits the load on the
computer:

```powershell
powershell -ExecutionPolicy Bypass -File tool\build_windows.ps1 -Jobs 2 -Hunspell
```

A full clone downloads about 700 MB, and checking it out adds another 1.1 GB.
Most of that is archived validation evidence, which building and running the
app do not need. This clone leaves it out and takes about 270 MB in total. On
Windows, run it in Git Bash:

```bash
git clone --filter=blob:none --no-checkout https://github.com/CrispStrobe/CrispOffice.git
cd CrispOffice
git config core.longpaths true   # Windows only
printf '%s\n' '/*' '!/docs/validation/' '!/docs/evidence/' \
  '!/packages/legacy_doc_parser/doc/evidence/' |
  git sparse-checkout set --no-cone --stdin
git checkout main
```

Git fetches an omitted file when a command needs it. `git sparse-checkout
disable` restores the complete tree.

## Engine and packages

- [quds_office_engine](packages/quds_office_engine) provides document models,
  file I/O, formulas, layout, and PDF export in pure Dart.
- [quds_office_editor](packages/quds_office_editor) provides Flutter editing
  surfaces for documents, spreadsheets, presentations, and PDF.
- [quds_reports](packages/quds_reports) and
  [Report Studio](apps/quds_report_studio) provide report templates, editing,
  and export.
- [crispoffice_cli](packages/crispoffice_cli) manages accounts and calendars,
  including holidays in Baden-Württemberg, from a terminal. Its `doc` commands
  read, check, edit, compare, merge, split, join, render and convert office
  documents and PDFs without the app, and `crispoffice mcp` offers the same to
  AI agents over MCP ([documents](packages/crispoffice_cli/README.md#documents)).
- [crispoffice_doc](packages/crispoffice_doc) is the shared core of those
  commands: one Dart function per command, with tracked edits, redlines,
  Zotero citations and mail merge.
- The [Mail](docs/roadmaps/mail/README.md) and
  [Tasks](docs/roadmaps/tasks/README.md) roadmaps track provider capabilities
  and sync coverage.

Layout can vary between applications, especially for complex documents.
See the [format fidelity record](docs/office-capabilities-20261114.md) and
[remaining gaps](docs/office-remaining-gaps.md) for details.

## Contributing and licence

See [CONTRIBUTING.md](CONTRIBUTING.md) for development and verification.
CrispOffice is distributed under the [MIT licence](LICENSE).
