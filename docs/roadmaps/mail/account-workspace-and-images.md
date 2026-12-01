# Mail workspace, remembered sign-in and image rendering

This is the delivery order for the next Mail workspace increments. The
[desktop parity roadmap](desktop-parity.md) tracks wider desktop Mail work.
The [connected account flow](connected-account-navigation.md),
[IMAP credential catalog](remembered-accounts.md), [EWS](exchange-ews.md)
and [HTML reader](html-rendering.md) describe their current implementations.

## Current behavior

- Connected navigation retires the previous foreground account. It preserves
  its draft, drains repository observers and waits for account-owned writes
  before admitting the next account.
- IMAP/SMTP has a remembered credential catalog. A manually entered EWS
  password lives only in the current connection. EWS can explicitly reuse
  an exact saved Exchange configuration from the shared Calendar/Tasks store
  when one already exists. The local Mail account directory stores routes and
  identities separately from credentials.
- The rich reader admits CID images from supported message attachments.
  Remote images require an explicit load action. The host owns the bounded
  request and cancels it when its reader is retired.
- The current reader increment fixes Shift-click and drag-to-scroll at both
  vertical edges in plain-text and formatted messages. Regression tests
  drive mouse and keyboard events and verify that the copied selection
  includes newly revealed text. Formatted messages use their visible
  selection for Command-C and Command-A.

## 1. Image placement and explicit loading

- Render supported CID and admitted external raster images at the HTML image
  position, including within a sentence, a link, a block and a table cell.
  Honor bounded authored width, height, max-width and centering. Preserve
  aspect ratio and fit the reader as it narrows. Inline placement, centering,
  pixel dimensions and percentage width limits are implemented. Keep
  descriptive alternative text when an image is unavailable. Qualify linked
  images and more layout combinations with representative mail.
- Implemented separate commands to load one image or all outstanding images
  in the open message. The reader shows a placeholder while blocked or
  loading, and the host reports failures. Add per-image failure details and
  direct retry for the affected image. Keep authorization scoped to the open
  message. A future sender override needs an explicit, reversible setting
  and a separate privacy decision.
- Continue to pass only inert HTML and validated bytes to the renderer.
  Keep bounded downloads, deadlines, redirect and destination checks,
  media-type and pixel validation, and navigation cancellation in the host.
  Add safe MIME coverage for linked CID and Content-Location where validated.
  Treat more formats, srcset, backgrounds and complex CSS as separate work.
- Exercise narrow/wide and scaled layouts, transactional tables, broken CID,
  repeated URLs, partial loads, cancellation and parser budgets with offline
  fixtures. Check a representative real mailbox.org receipt/newsletter in
  the installed app when a test account is available.

## 2. Remembered sign-in and account settings

- Extend the existing selectable secure-store boundary to manually configured
  EWS Mail accounts. Offer per-account Remember and Forget actions and a
  session-only choice. Save only after successful sign-in with explicit
  consent. Store only opaque references in the Mail directory.
- Key a saved EWS credential to the verified account, exact HTTPS endpoint,
  username, domain and authentication method. Preserve NTLM and Basic
  independently and reuse shared Calendar/Tasks records through their
  existing explicit route. Validate again after vault unlock and after the
  provider verifies the account. Never silently substitute credentials for
  a changed route.
- Reconnect using the selected secure backend. Support locked and missing
  credentials, password rotation and a manually entered replacement without
  overwriting the saved record unless requested. Distinguish disconnect,
  removing a shortcut, forgetting a credential and removing local data.
  Confirm the results of writes and fence save, change and Forget races.
- Keep provider-specific OAuth handling separate. Persist only permitted
  credential material through the secure store and recover with browser
  authorization on expiration or revocation. Scoped refresh and logout
  affect only the owning account.
- Cover session and restart behavior, keychain/vault lock, backend switches,
  rejected credentials, rotation and cross-account isolation with fake
  credential backends. Qualify against the installed macOS storage backends
  and a real EWS test route separately.

## 3. Simultaneous account sessions and inboxes

- Extract account-owned connection, repository subscription, draft and
  Outbox lifecycle from the native and provider panes. Use one shared
  workspace with stable account and mailbox IDs. Keep adapters for existing
  hosts and a single session per connected account shared by its views.
- Show a persistent account/folder tree and allow multiple Inbox tabs to
  coexist. Tab selection restores each view's message, scroll, sorting and
  search. Switching tabs neither disconnects nor requests credentials for
  an existing session. Closing a tab preserves the account and its drafts.
  Disconnecting or switching credentials drains only that account.
- Bound work across accounts. Prioritize visible folders, pause idle work,
  apply per-provider rate limits and retry/backoff, and cancel retired
  requests. Keep one bounded synchronization schedule per account and
  refresh shared views from repository events. Resume visible sessions
  after offline periods or sleep with independent status per account.
- Preserve exact account attribution for sending, reply, move, drafts and
  Outbox, even if a different tab becomes active mid-operation. Restore
  tab layout after restart using non-secret IDs. Reconnection follows the
  saved choice and provider authorization. Protect uncertain sends and
  pending journal entries through logout, account removal and shutdown.
- Test race cases with concurrent fake IMAP and EWS sessions and native
  UI tests. Installed acceptance opens mailbox.org (IMAP for the Inbox,
  SMTP for sending) and Exchange EWS, switches repeatedly without
  reauthentication, verifies isolated selections and drafts, and confirms
  that an offline or disconnected account leaves the other Inbox usable.

## 4. Unified Inbox and everyday parity

- Add an optional live aggregate Inbox, with account labels and exact
  originating identities for each result. Keep per-account inboxes available.
  Show partial coverage, account refresh failures, offline dates and paging.
  Cross-account search and saved views share this account attribution.
- Follow with provider Drafts/Sent reconciliation, provider tags and rules,
  shared and delegated mailboxes, aliases, and scalable offline retention.
  Preserve local conflict and uncertain-send recovery and qualify capabilities
  separately per provider. The wider desktop roadmap tracks calendar,
  signatures, security and distribution work.
