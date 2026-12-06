import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_store/quds_mail_store.dart';
import 'package:quds_mail_ui/quds_mail_ui.dart';

import 'studio_mail_cached_search_strings.dart';
import 'studio_mail_mailbox_store.dart';
import 'studio_mail_message_view.dart';
import 'studio_mail_reader_labels.dart';
import 'studio_mail_search_folder_strings.dart';
import 'studio_strings.dart';

/// Uses the connected account's existing local store and never opens a
/// separate owner or sends a provider request.
class StudioMailIndexedSearchDialog extends StatefulWidget {
  const StudioMailIndexedSearchDialog({
    super.key,
    required this.strings,
    required this.store,
    required this.currentMailbox,
    required this.isCurrent,
    this.initialQuery = '',
  });

  final StudioStrings strings;
  final StudioMailIndexedSearchStore store;
  final MailMailboxId currentMailbox;
  final bool Function() isCurrent;
  final String initialQuery;

  @override
  State<StudioMailIndexedSearchDialog> createState() =>
      _StudioMailIndexedSearchDialogState();
}

class _StudioMailIndexedSearchDialogState
    extends State<StudioMailIndexedSearchDialog> {
  static const _pageSize = 50;
  static const _resultLimit = 1000;
  late final TextEditingController _query;
  List<MailCachedHeaderSearchHit> _hits = const [];
  MailCachedHeaderSearchPage? _page;
  MailCachedHeaderSearchHit? _selected;
  MailReaderController? _reader;
  String? _error;
  late bool _folderOnly;
  bool _searching = false;
  bool _reading = false;
  int _revision = 0;
  int _readRevision = 0;

  bool get _current => mounted && widget.isCurrent();

  @override
  void initState() {
    super.initState();
    final initialQuery = widget.initialQuery.trim();
    _query = TextEditingController(text: initialQuery);
    _folderOnly = initialQuery.isNotEmpty;
    if (_folderOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_current && _query.text == initialQuery) unawaited(_search());
      });
    }
  }

  void _retireReader() {
    final previous = _reader;
    _reader = null;
    if (previous != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
  }

  void _invalidate() {
    _revision++;
    _readRevision++;
    _page = null;
    _hits = const [];
    _selected = null;
    _retireReader();
    _error = null;
    _searching = false;
    _reading = false;
  }

  Future<void> _search({bool more = false}) async {
    if (!_current || _searching || _query.text.trim().isEmpty) return;
    if (!more) setState(_invalidate);
    final cursor = _page?.nextCursor;
    if (more && cursor == null) return;
    final revision = _revision;
    final query = _query.text;
    final mailbox = _folderOnly ? widget.currentMailbox : null;
    final limit = (_resultLimit - _hits.length).clamp(0, _pageSize);
    if (limit == 0) return;
    bool current() => _current && revision == _revision;
    setState(() {
      _error = null;
      _searching = true;
    });
    try {
      final page = await widget.store.searchIndexedMail(
        query,
        mailbox: mailbox,
        cursor: cursor,
        limit: limit,
      );
      if (!current()) return;
      final seen = {for (final hit in _hits) hit.header.id};
      if (page.indexedCoverage == null ||
          page.hits.length > limit ||
          page.hits.any(
            (hit) =>
                hit.header.remote.account != widget.store.account ||
                !seen.add(hit.header.id),
          )) {
        throw const StudioMailMailboxStoreException(MailProblemCode.conflict);
      }
      setState(() {
        _page = page;
        _hits = [..._hits, ...page.hits];
      });
    } on StudioMailMailboxStoreException catch (error) {
      if (!current()) return;
      setState(() {
        _invalidate();
        _error = switch (error.code) {
          MailProblemCode.invalidInput =>
            widget.strings.mailCachedSearchInvalid,
          MailProblemCode.conflict => widget.strings.mailIndexedSearchChanged,
          _ => widget.strings.mailCachedSearchFailed,
        };
      });
    } on Object {
      if (!current()) return;
      setState(() {
        _invalidate();
        _error = widget.strings.mailCachedSearchFailed;
      });
    } finally {
      if (current()) setState(() => _searching = false);
    }
  }

  Future<void> _open(MailCachedHeaderSearchHit hit) async {
    if (!_current) return;
    final revision = ++_readRevision;
    final header = hit.header;
    bool current() => _current && revision == _readRevision;
    setState(() {
      _retireReader();
      _selected = hit;
      _reading = hit.hasCachedBody;
      _error = null;
    });
    if (!hit.hasCachedBody) return;
    try {
      final message = await widget.store.loadMessage(header);
      if (!current() || message == null) return;
      if (message.localId != header.id ||
          message.remoteIdentity != header.remote) {
        throw const StudioMailMailboxStoreException(MailProblemCode.conflict);
      }
      setState(() {
        _reader = MailReaderController(
          result: MailParseResult(
            status: MailParseStatus.complete,
            message: message,
          ),
          labels: StudioMailReaderLabels(widget.strings.language),
        );
      });
    } on Object {
      if (current()) {
        setState(() => _error = widget.strings.mailCachedSearchFailed);
      }
    } finally {
      if (current()) setState(() => _reading = false);
    }
  }

  @override
  void dispose() {
    _query.dispose();
    _reader?.dispose();
    super.dispose();
  }

  Widget _results() {
    final strings = widget.strings;
    final page = _page;
    final coverage = page?.indexedCoverage;
    final limited = _hits.length >= _resultLimit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('studio-mail-indexed-query'),
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(_invalidate),
          onSubmitted: (_) => unawaited(_search()),
          decoration: InputDecoration(
            labelText: strings.mailCachedSearchQuery,
            suffixIcon: IconButton(
              key: const ValueKey('studio-mail-indexed-submit'),
              tooltip: strings.mailCachedSearchStart,
              onPressed: _searching || _query.text.trim().isEmpty
                  ? null
                  : _search,
              icon: const Icon(Icons.search),
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: DropdownButton<bool>(
                key: const ValueKey('studio-mail-indexed-scope'),
                value: _folderOnly,
                isExpanded: true,
                items: [
                  DropdownMenuItem(
                    value: false,
                    child: Text(strings.mailIndexedAllFolders),
                  ),
                  DropdownMenuItem(
                    value: true,
                    child: Text(strings.mailIndexedCurrentFolder),
                  ),
                ],
                onChanged: (value) {
                  if (value == null || value == _folderOnly) return;
                  setState(() {
                    _folderOnly = value;
                    _invalidate();
                  });
                  unawaited(_search());
                },
              ),
            ),
            Tooltip(
              message: strings.mailIndexedSearchHelp,
              child: const Icon(Icons.info_outline, size: 18),
            ),
          ],
        ),
        if (_searching) const LinearProgressIndicator(minHeight: 2),
        if (coverage != null)
          Text(
            strings.mailIndexedCoverage(
              page!.totalCount,
              coverage.indexedHeaders,
              coverage.savedHeaders,
              coverage.cachedBodies,
            ),
            style: Theme.of(context).textTheme.bodySmall,
            key: const ValueKey('studio-mail-indexed-coverage'),
          ),
        if (page?.missingMailboxIds.isNotEmpty ?? false)
          Text(strings.mailSearchFolderMissing),
        if (_error case final error?) Text(error),
        if (page != null && _hits.isEmpty && !_searching)
          Text(strings.mailCachedSearchEmpty),
        Expanded(
          child: ListView.builder(
            key: const ValueKey('studio-mail-indexed-results'),
            itemCount: _hits.length,
            itemBuilder: (_, index) {
              final hit = _hits[index];
              final sender = hit.header.envelope.from.firstOrNull?.address;
              final folders = hit.folders
                  .map((folder) => folder.displayName)
                  .join(', ');
              return ListTile(
                key: ValueKey(('studio-mail-indexed-hit', hit.header.id.value)),
                dense: true,
                selected: identical(hit, _selected),
                title: Text(
                  hit.header.envelope.subject,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [?sender, folders].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: hit.hasCachedBody
                    ? const Icon(Icons.offline_pin_outlined, size: 16)
                    : null,
                onTap: () => unawaited(_open(hit)),
              );
            },
          ),
        ),
        if (page?.nextCursor != null)
          if (limited)
            Text(strings.mailCachedSearchLimit)
          else
            TextButton(
              key: const ValueKey('studio-mail-indexed-more'),
              onPressed: _searching
                  ? null
                  : () => unawaited(_search(more: true)),
              child: Text(strings.mailCachedSearchMore),
            ),
      ],
    );
  }

  Widget _message() {
    if (_reader case final reader?) {
      return KeyedSubtree(
        key: ObjectKey(reader),
        child: StudioMailMessageView(controller: reader),
      );
    }
    final strings = widget.strings;
    return Center(
      child: _reading
          ? const CircularProgressIndicator()
          : Text(
              _selected == null
                  ? strings.mailIndexedChooseResult
                  : _error ?? strings.mailCachedSearchMissingBody,
            ),
    );
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.pop(context),
    },
    child: Dialog(
      child: SizedBox(
        width: 1000,
        height: 640,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 640;
              final showReader = narrow && _selected != null;
              return Column(
                children: [
                  Row(
                    children: [
                      if (showReader)
                        IconButton(
                          tooltip: widget.strings.mailCachedSearchBack,
                          onPressed: () => setState(() {
                            _readRevision++;
                            _retireReader();
                            _selected = null;
                          }),
                          icon: const Icon(Icons.arrow_back),
                        ),
                      Expanded(
                        child: Text(
                          widget.strings.mailIndexedSearch,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('studio-mail-indexed-close'),
                        tooltip: widget.strings.close,
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  Expanded(
                    child: narrow
                        ? showReader
                              ? _message()
                              : _results()
                        : Row(
                            children: [
                              Expanded(child: _results()),
                              const VerticalDivider(width: 20),
                              Expanded(flex: 2, child: _message()),
                            ],
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}
