import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'studio_document_recovery.dart';

StudioRecoveryStore browserRecovery() => _BrowserRecovery();

/// A document and its name are one Cache Storage entry. Keep them out of
/// versioned app caches so upgrades and offline navigation never touch them.
final class _BrowserRecovery implements StudioRecoveryStore {
  static final _base = Uri.parse(web.document.baseURI).resolve('__recovery__/');
  static final _valid = RegExp(r'^[a-f0-9]{32}$');

  Future<web.Cache> get _cache =>
      web.window.caches.open('office-recovery-v1-${_base.path}').toDart;

  JSString _key(String id) {
    if (!_valid.hasMatch(id)) throw const FormatException('Invalid copy ID');
    return _base.resolve(id).toString().toJS;
  }

  @override
  Future<String> write(String name, Uint8List bytes, {String? id}) async {
    final encoded = utf8.encode(name);
    if (encoded.isEmpty || encoded.length > 16384 || bytes.isEmpty) {
      throw const FormatException('Invalid recovery copy');
    }
    final key = id ?? studioRecoveryId();
    final headers = web.Headers()
      ..set('content-type', 'application/octet-stream')
      ..set('x-recovery-name', base64Encode(encoded))
      ..set('x-recovery-date', DateTime.now().toUtc().toIso8601String());
    await (await _cache)
        .put(
          _key(key),
          web.Response(bytes.toJS, web.ResponseInit(headers: headers)),
        )
        .toDart;
    return key;
  }

  @override
  Future<List<StudioRecoveryCopy>> list() async {
    final cache = await _cache;
    final copies = <StudioRecoveryCopy>[];
    for (final request in (await cache.keys().toDart).toDart) {
      if (!request.url.startsWith(_base.toString())) continue;
      final id = request.url.substring(_base.toString().length);
      if (!_valid.hasMatch(id)) continue;
      final response = await cache.match(_key(id)).toDart;
      if (response == null) continue;
      try {
        final name = utf8.decode(
          base64Decode(response.headers.get('x-recovery-name') ?? ''),
        );
        final date = DateTime.parse(
          response.headers.get('x-recovery-date') ?? '',
        );
        if (name.isNotEmpty) {
          copies.add(StudioRecoveryCopy(id: id, name: name, modified: date));
        }
      } on FormatException {
        continue;
      }
    }
    return copies..sort((a, b) => b.modified.compareTo(a.modified));
  }

  @override
  Future<Uint8List> read(StudioRecoveryCopy copy) async {
    final response = await (await _cache).match(_key(copy.id)).toDart;
    if (response == null) throw const FormatException('Missing recovery copy');
    return (await response.arrayBuffer().toDart).toDart.asUint8List();
  }

  @override
  Future<void> delete(StudioRecoveryCopy copy) => deleteById(copy.id);

  @override
  Future<void> deleteById(String id) async {
    await (await _cache).delete(_key(id)).toDart;
  }
}
