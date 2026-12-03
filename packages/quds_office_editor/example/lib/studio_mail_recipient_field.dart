import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_store/quds_mail_store.dart';

import 'studio_mail_recipients.dart';

/// Builds a bounded, stable list for all recipient fields in the current draft.
List<MailAddress> studioComposeRecentAddresses(
  List<MailRecentCorrespondent> observations,
  String sender,
) {
  final own = sender.toLowerCase();
  final recent = <String, MailAddress>{};
  for (final entry in observations) {
    final address = entry.mailbox.address;
    if (!StudioMailRecipients.isSupportedAddress(address) ||
        address.toLowerCase() == own) {
      continue;
    }
    final key = StudioMailRecipients.identityKey(address);
    final rawName = entry.mailbox.displayName;
    final name = rawName != null && rawName.length <= 160
        ? rawName
              .replaceAll(
                RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'),
                '',
              )
              .trim()
        : '';
    if (recent.containsKey(key)) {
      if (recent[key]!.displayName == null && name.isNotEmpty) {
        recent[key] = MailAddress(address, displayName: name);
      }
    } else if (recent.length < 384) {
      recent[key] = MailAddress(
        address,
        displayName: name.isEmpty ? null : name,
      );
    }
  }
  return List.unmodifiable(recent.values);
}

/// The editable recipient token under the caret. Commas and semicolons are
/// the same separators used by the submission parser.
final class StudioMailRecipientToken {
  const StudioMailRecipientToken._(this.start, this.end, this.query, this.used);
  final int start;
  final int end;
  final String query;
  final Set<String> used;

  static final _separator = RegExp('[,;]');

  static StudioMailRecipientToken? fromValue(TextEditingValue value) {
    final text = value.text;
    final offset = value.selection.extentOffset;
    if (!value.selection.isCollapsed ||
        offset < 0 ||
        offset > text.length ||
        text.length > StudioMailRecipients.maxInputLength ||
        (value.composing.isValid && !value.composing.isCollapsed)) {
      return null;
    }
    var start = 0;
    var end = text.length;
    final tokens = <String>[];
    for (final separator in _separator.allMatches(text)) {
      if (separator.start >= offset) {
        end = separator.start;
        break;
      }
      tokens.add(text.substring(start, separator.start));
      start = separator.end;
    }
    if (end < text.length) {
      tokens.addAll(text.substring(end + 1).split(_separator));
    }
    var first = start;
    var last = end;
    while (first < last && text[first] == ' ') {
      first++;
    }
    while (last > first && text[last - 1] == ' ') {
      last--;
    }
    final query = offset < first
        ? ''
        : text.substring(first, offset).trim().toLowerCase();
    if (query.isEmpty || query.length > 254) return null;
    if (offset >= last && StudioMailRecipients.isSupportedAddress(query)) {
      return null;
    }
    return StudioMailRecipientToken._(first, last, query, {
      for (final token in tokens.map((token) => token.trim()))
        if (StudioMailRecipients.isSupportedAddress(token))
          StudioMailRecipients.identityKey(token),
    });
  }

  bool matches(MailAddress mailbox) =>
      !used.contains(StudioMailRecipients.identityKey(mailbox.address)) &&
      (mailbox.address.toLowerCase().contains(query) ||
          (mailbox.displayName?.toLowerCase().contains(query) ?? false));

  TextEditingValue replace(TextEditingValue value, String mailbox) =>
      TextEditingValue(
        text: value.text.replaceRange(start, end, mailbox),
        selection: TextSelection.collapsed(offset: start + mailbox.length),
      );
}

/// Focus-local popup for one To, Cc, or Bcc field. The compose host shares a
/// single account lookup so moving between fields does no additional I/O.
class StudioMailRecipientField extends StatefulWidget {
  const StudioMailRecipientField({
    super.key,
    required this.controller,
    required this.decoration,
    required this.loadRecent,
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final Future<List<MailAddress>> Function() loadRecent;

  @override
  State<StudioMailRecipientField> createState() =>
      _StudioMailRecipientFieldState();
}

class _StudioMailRecipientFieldState extends State<StudioMailRecipientField> {
  final _anchor = LayerLink();
  final _overlay = OverlayPortalController();
  late final _focus = FocusNode(onKeyEvent: _key);
  List<MailAddress>? _recent;
  List<MailAddress> _options = const [];
  var _highlight = 0;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_refresh);
    widget.controller.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    _focus.dispose();
    super.dispose();
  }

  void _refresh() {
    final token = _focus.hasFocus
        ? StudioMailRecipientToken.fromValue(widget.controller.value)
        : null;
    if (_focus.hasFocus && _recent == null && !_loading) {
      unawaited(_load());
    }
    final matches = token == null
        ? const <MailAddress>[]
        : (_recent ?? const <MailAddress>[])
              .where(token.matches)
              .take(5)
              .toList();
    _options = matches;
    _highlight = 0;
    if (matches.isEmpty) {
      if (_overlay.isShowing) _overlay.hide();
    } else if (!_overlay.isShowing) {
      _overlay.show();
    }
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    _loading = true;
    try {
      final rows = await widget.loadRecent();
      if (!mounted) return;
      _recent = rows;
    } on Object {
      if (!mounted) return;
      _recent = const [];
    } finally {
      _loading = false;
    }
    _refresh();
  }

  void _choose(MailAddress option) {
    final value = widget.controller.value;
    final token = StudioMailRecipientToken.fromValue(value);
    if (token == null || !token.matches(option)) return;
    widget.controller.value = token.replace(value, option.address);
    _overlay.hide();
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (!_overlay.isShowing ||
        (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _overlay.hide();
    } else if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      setState(
        () => _highlight =
            (_highlight + (key == LogicalKeyboardKey.arrowDown ? 1 : -1)).clamp(
              0,
              _options.length - 1,
            ),
      );
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _choose(_options[_highlight]);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => OverlayPortal(
      controller: _overlay,
      overlayChildBuilder: (context) => Positioned(
        width: constraints.maxWidth,
        child: CompositedTransformFollower(
          link: _anchor,
          showWhenUnlinked: false,
          targetAnchor: Alignment.bottomLeft,
          child: TextFieldTapRegion(
            child: Material(
              elevation: 5,
              borderRadius: BorderRadius.circular(4),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, option) in _options.indexed)
                    Semantics(
                      selected: index == _highlight,
                      child: InkWell(
                        canRequestFocus: false,
                        onTap: () => _choose(option),
                        child: ColoredBox(
                          color: index == _highlight
                              ? Theme.of(context).colorScheme.secondaryContainer
                              : Colors.transparent,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: Text(
                              option.displayName == null
                                  ? option.address
                                  : '${option.displayName} · ${option.address}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      child: CompositedTransformTarget(
        link: _anchor,
        child: TextField(
          controller: widget.controller,
          focusNode: _focus,
          keyboardType: TextInputType.emailAddress,
          decoration: widget.decoration,
        ),
      ),
    ),
  );
}
