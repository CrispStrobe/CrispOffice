import 'package:flutter/foundation.dart';
import 'package:quds_mail_ui/quds_mail_ui.dart';

/// Tracks actual header requests. A foreground fetch takes precedence over an
/// overlapping interval check, and stale completions cannot clear new work.
final class StudioMailFetchActivity
    extends ValueNotifier<MailMessageFetchStatus?> {
  StudioMailFetchActivity() : super(null);

  final _pending = <Object, MailMessageFetchStatus>{};

  Future<T> run<T>(
    MailMessageFetchStage stage,
    Future<T> Function() task, {
    int? loaded,
    int? total,
  }) async {
    final token = Object();
    _pending[token] = (
      stage: stage,
      loaded: loaded,
      total: total != null && loaded != null && total > loaded ? total : null,
    );
    _publish();
    try {
      return await task();
    } finally {
      if (_pending.remove(token) != null) _publish();
    }
  }

  void _publish() {
    value =
        _pending.values
            .where(
              (entry) => entry.stage != MailMessageFetchStage.checkingInbox,
            )
            .lastOrNull ??
        _pending.values.lastOrNull;
  }

  void clear() {
    _pending.clear();
    value = null;
  }

  @override
  void dispose() {
    _pending.clear();
    super.dispose();
  }
}
