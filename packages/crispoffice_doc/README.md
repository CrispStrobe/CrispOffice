# crispoffice_doc

The shared core behind `crispoffice doc` and `crispoffice mcp`. It reads office
documents and PDFs in pure Dart, on top of `quds_office_engine`, without
Flutter, FFI, credential stores or network access.

Each command is one function that returns a `DocOutcome` (a JSON-ready
`result` and warnings) or throws a `DocException` with a stable `error.code` and
exit code. The CLI prints the outcome as an envelope; the MCP server returns
the same `result` as `structuredContent`.

```dart
final outcome = await docExtract('report.docx');
print(outcome.result['text']); // markdown
```

The contract (`crispoffice-doc/1`), the commands and the phases are described
in [`docs/roadmaps/document-cli-and-mcp.md`](../../docs/roadmaps/document-cli-and-mcp.md).
The command line is documented in
[`packages/crispoffice_cli/README.md`](../crispoffice_cli/README.md#documents).
