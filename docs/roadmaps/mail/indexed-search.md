# Indexed search in Mail

**Search indexed mail** in the Mail ribbon searches the connected account's
saved folders. Choose **Current folder** to narrow the results. Enter words
from a subject, sender, recipient or cached plain-text message. A match
contains all of the entered words in the bounded local SQLite text index.
The existing **Search saved mail** workflow retains Boolean fields and
attachment-text search. Provider search remains available from its own action.

The folder search box filters loaded headers while typing. Press **Enter** to
search the selected saved folder when the account view has no inline server
search, including **Offline Mail** and the saved view shown during a refresh.
When Exchange offers server search, the indexed-mail icon beside the field
runs the same text against the local folder. The results can be broadened to
all saved folders for the current account.

Each result shows its saved folder or label names. A message captured in a
browse window, synchronized membership and multiple labels appears once.
Select a result to read its cached body and attachments. A header can match
before the message body is downloaded. The reader opens saved content
without submitting mark-read or fetch requests to the provider.

Coverage reports the number of matches, indexed messages out of distinct
saved messages in scope, and saved bodies. The body count describes retained
copies. The text index limits how much plain text it keeps per message.
The scope can omit messages and folders still on the server.

The query uses the existing FTS5 index and bounded stable-ID continuation.
It uses the connected account's current store owner and only loads retained
message bytes when a result is opened. Query edits and scope changes retire
previous results and reads. An index or membership change invalidates pending
pagination and the user can run the query again.

## Verification

A 601-message SQLite fixture finds a rare body term by reading one matching
header from the index. The first Boolean body-search page inspects 500
headers before reaching that message. Additional fixtures cover label
deduplication, exact folder scopes, index coverage and the connected Mail
reader with a saved body.

## Remaining work

- Add indexed attachment text, relevance ordering and index backfill controls.
- Extend indexed word searches across saved accounts.
- Build the unified inbox and conversation browsing on the local membership boundary.
