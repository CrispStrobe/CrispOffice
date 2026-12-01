import 'dart:async';

import 'package:flutter/material.dart';
import 'package:quds_mail_ui/quds_mail_ui.dart';

enum StudioMailFolderActivityKind { outbox, sent }

final class StudioMailFolderActivity {
  final _counts = <StudioMailFolderActivityKind, ValueNotifier<int>>{
    for (final kind in StudioMailFolderActivityKind.values)
      kind: ValueNotifier<int>(0),
  };
  final _timers = <StudioMailFolderActivityKind, Timer>{};

  void add(StudioMailFolderActivityKind kind) {
    final count = _counts[kind]!;
    if (count.value == 0) {
      _timers[kind] = Timer(const Duration(seconds: 6), () {
        _timers.remove(kind);
        count.value = 0;
      });
    }
    count.value++;
  }

  void clear() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    for (final count in _counts.values) {
      count.value = 0;
    }
  }

  void dispose() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    for (final count in _counts.values) {
      count.dispose();
    }
  }

  Widget indicator(
    StudioMailFolderActivityKind kind,
    String label, {
    bool showLabel = false,
  }) => ValueListenableBuilder<int>(
    valueListenable: _counts[kind]!,
    builder: (context, count, _) => count == 0
        ? const SizedBox.shrink()
        : Tooltip(
            message: '$label +$count',
            child: Semantics(
              liveRegion: true,
              label: label,
              child: Text(
                '${showLabel ? '$label ' : ''}+${compactMailCount(count)}',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
  );
}

Widget studioMailFolderCount(int count, String label) => Builder(
  builder: (context) => Tooltip(
    message:
        '$label · ${MaterialLocalizations.of(context).formatDecimal(count)}',
    child: Text(
      compactMailCount(count),
      style: Theme.of(context).textTheme.labelSmall,
    ),
  ),
);
