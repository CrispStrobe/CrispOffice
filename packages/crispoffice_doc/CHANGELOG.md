# Changelog

## Unreleased

- Add a browser-safe writing-assistant contract for bounded body/selection
  context, literal text proposals, and atomic edits through the same operation
  handlers used by the document CLI and MCP tools. Prioritize selected text
  within a shared context budget and reject stale or truncated replacement
  sources. Support multiline insertion, same-paragraph replacement, and whole
  adjacent plain-paragraph rewrites with reversible history snapshots. Keep
  credentials, provider requests, filesystem access and edit approval in the
  host. Protect unsupported story targets, fields, tracked changes, signatures,
  index marks and paragraph ownership.

## 0.1.0

- Shared document inspection, extraction, editing, conversion, creation, VBA
  plan compilation and workspace-rooted MCP tools using `crispoffice-doc/1`.
