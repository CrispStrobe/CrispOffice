part of 'studio_pdf_organizer.dart';

const _organizerPreviewLimit = 36;

typedef _PagePreview = ({PdfDisplayList list, List<PdfAnnot> annots});
typedef _ImportSource = ({int source, Uint8List bytes, int maxPages});
typedef _PreviewKey = (int source, int page);

/// Parse each imported document once. The dialog owns the original bytes for
/// export and only receives labels and requested display lists from the worker.
class _PreviewSources {
  final _files = <int, PdfFile>{};

  Object request(Object request) {
    if (request is _ImportSource) {
      final PdfFile file;
      try {
        file = PdfFile.open(request.bytes);
        if (file.pageCount > request.maxPages) {
          throw const _ImportError(_ImportIssue.pageLimit);
        }
        PdfToolbox.checkOrganizable(file);
      } on PdfOpenException catch (error) {
        throw _ImportError(switch (error.error) {
          PdfOpenError.encrypted ||
          PdfOpenError.unsupportedHandler => _ImportIssue.unsupported,
          PdfOpenError.limit => _ImportIssue.pageLimit,
          _ => _ImportIssue.unreadable,
        });
      } on UnsupportedError {
        throw const _ImportError(_ImportIssue.unsupported);
      }
      _files[request.source] = file;
      return [
        for (int index = 0; index < file.pageCount; index++)
          file.pageAt(index).label,
      ];
    }
    final (source, page) = request as _PreviewKey;
    final file = _files[source]!;
    return (list: file.displayList(page), annots: file.annotsOn(page));
  }
}

void _runOrganizerPreviews(SendPort parent) {
  final documents = _PreviewSources();
  final commands = ReceivePort();
  parent.send(commands.sendPort);
  commands.listen((Object? message) {
    if (message case (final Object request, final SendPort reply)) {
      try {
        reply.send((documents.request(request), null));
      } on _ImportError catch (error) {
        reply.send((null, error.issue));
      } on Object {
        reply.send((null, _ImportIssue.unreadable));
      }
    }
  });
}

/// Cache recent thumbnails and keep one active render request, favoring the
/// latest viewport when scrolling faster than pages can be interpreted.
class _OrganizerPreviews {
  final _cache = <_PreviewKey, Future<_PagePreview?>>{};
  final _queue = <_PreviewKey, Completer<_PagePreview?>>{};
  final _replies = <ReceivePort>{};
  final _local = kIsWeb ? _PreviewSources() : null;
  Isolate? _isolate;
  ReceivePort? _events;
  Completer<SendPort>? _ready;
  bool _closed = false;
  bool _rendering = false;

  Future<List<String>> add(
    int source,
    Uint8List bytes, {
    required int maxPages,
  }) => _send<List<String>>((source: source, bytes: bytes, maxPages: maxPages));

  Future<_PagePreview?> preview(int source, int page) {
    if (_closed) return Future.value();
    final key = (source, page);
    final existing = _cache.remove(key);
    if (existing != null) {
      _cache[key] = existing;
      if (_queue.remove(key) case final pending?) _queue[key] = pending;
      return existing;
    }
    final result = Completer<_PagePreview?>();
    _cache[key] = result.future;
    _queue[key] = result;
    if (_cache.length > _organizerPreviewLimit) {
      final evicted = _cache.keys.first;
      _cache.remove(evicted);
      _queue.remove(evicted)?.complete();
    }
    if (!_rendering) unawaited(_render());
    return result.future;
  }

  Future<void> _render() async {
    _rendering = true;
    try {
      while (!_closed && _queue.isNotEmpty) {
        final key = _queue.keys.last;
        final result = _queue.remove(key)!;
        try {
          result.complete(await _send<_PagePreview>(key));
        } on Object {
          if (identical(_cache[key], result.future)) _cache.remove(key);
          result.complete();
        }
      }
    } finally {
      _rendering = false;
    }
  }

  Future<T> _send<T>(Object input) async {
    if (_closed) throw StateError('The PDF preview worker has closed');
    final local = _local;
    if (local != null) return Future(() => local.request(input) as T);

    final ready = _ready ??= Completer<SendPort>();
    if (_events == null) unawaited(_start(ready));
    final worker = await ready.future;
    if (_closed) throw StateError('The PDF preview worker has closed');
    final reply = ReceivePort();
    _replies.add(reply);
    try {
      worker.send((input, reply.sendPort));
      final (result, error) = await reply.first as (Object?, _ImportIssue?);
      if (error != null) throw _ImportError(error);
      return result as T;
    } finally {
      _replies.remove(reply);
      reply.close();
    }
  }

  Future<void> _start(Completer<SendPort> ready) async {
    final events = _events = ReceivePort();
    events.listen((Object? message) {
      if (message is SendPort) {
        if (!ready.isCompleted) ready.complete(message);
      } else {
        close();
      }
    });
    try {
      final worker = await Isolate.spawn(
        _runOrganizerPreviews,
        events.sendPort,
        onExit: events.sendPort,
        onError: events.sendPort,
        debugName: 'PDF organizer previews',
      );
      if (_closed) {
        worker.kill(priority: Isolate.immediate);
      } else {
        _isolate = worker;
      }
    } on Object {
      close();
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    final ready = _ready;
    if (ready != null && !ready.isCompleted) {
      ready.completeError(StateError('The PDF preview worker has closed'));
    }
    for (final preview in _queue.values) {
      preview.complete();
    }
    _queue.clear();
    _cache.clear();
    for (final reply in _replies.toList(growable: false)) {
      reply.close();
    }
    _replies.clear();
    _events?.close();
    _isolate?.kill(priority: Isolate.immediate);
  }
}
