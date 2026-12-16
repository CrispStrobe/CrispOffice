# crispoffice_doc

The shared core behind `crispoffice doc` and `crispoffice mcp`. It reads,
checks, edits, compares and converts office documents and PDFs in pure Dart, on
top of `quds_office_engine`, without Flutter, FFI or credential stores. Only the
Zotero functions use the network, and only to reach Zotero.

Each command is one function that returns a `DocOutcome` (a JSON-ready
`result` and warnings) or throws a `DocException` with a stable `error.code` and
exit code. The CLI prints the outcome as an envelope; the MCP server returns
the same `result` as `structuredContent`.

```dart
final outcome = await docExtract('report.docx');
print(outcome.result['text']); // markdown

await docCompare('v1.docx', 'v2.docx', output: 'redline.docx');
```

## Functions

| Function | Command | What it does |
| --- | --- | --- |
| `docInfo`, `docExtract` | `info`, `extract` | Kind and counts; text as markdown, plain text or JSON |
| `docInspect` | `inspect` | The structure operations address (paragraph anchors, tables, content controls, sheets, shapes) and a `revision` hash |
| `docFind` | `find` | Matches by text, regex or formatting, with operation selectors |
| `docCheck` | `check` | Lint with suggested fix operations; package integrity; slide layout |
| `docDiff`, `docStructureDiff` | `diff` | Text diff and structural change list |
| `docOperations`, `operationSchema` | `operations` | Every operation with its JSON Schema |
| `docValidate`, `docApply` | `validate`, `apply` | Run a plan (DOCX, XLSX, PPTX, ODT) to a new file |
| `docCompare`, `docConsolidate` | `compare` | Redline of two versions; several reviewers merged into one |
| `docMerge` | `merge` | Mail merge from JSON, CSV or XLSX |
| `docSplit`, `docJoin` | `split`, `join` | One file per chapter/section/page; documents appended into one |
| `docConvert`, `docCreate` | `convert`, `create` | Format conversion (including Word to HTML); new files from markdown, rows or an outline |
| `docRender` | `render` | One page or slide as a PNG |
| `docVba` | `vba` | Run VBA source against a document |
| `docZoteroLookup`, `docCite` | `zotero`, `cite` | Zotero lookups in a CSL style; citations and bibliography inserted as Zotero fields |
| `serveDocMcp` | `crispoffice mcp` | The MCP server over stdio, confined to one root folder |

Every function takes `DocLimits` (input size, time, plan steps). Writing
functions write through a temporary file and never overwrite their input.

The contract (`crispoffice-doc/1`) and the design are described in
[`docs/roadmaps/document-cli-and-mcp.md`](../../docs/roadmaps/document-cli-and-mcp.md),
what was added after comparing other office servers in
[`docs/roadmaps/document-operations-gaps.md`](../../docs/roadmaps/document-operations-gaps.md).
The command line is documented in
[`packages/crispoffice_cli/README.md`](../crispoffice_cli/README.md#documents).
