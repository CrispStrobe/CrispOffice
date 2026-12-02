import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'studio_ocr_model.dart';

StudioOcrModel createStudioOcrModel() => NativeStudioOcrModel();

class NativeStudioOcrModel extends StudioOcrModel {
  NativeStudioOcrModel({
    this._directory = getApplicationSupportDirectory,
    http.Client Function() client = http.Client.new,
    this._channel = const MethodChannel('com.crispoffice/mail_ocr'),
    Uri? source,
    this._bytes = studioOcrModelBytes,
    this._digest = studioOcrModelSha256,
    this._supported = _mac,
  }) : _makeClient = client,
       _source = source ?? studioOcrModelSource;

  static bool _mac() => Platform.isMacOS;
  final Future<Directory> Function() _directory;
  final http.Client Function() _makeClient;
  final MethodChannel _channel;
  final Uri _source;
  final int _bytes;
  final String _digest;
  final bool Function() _supported;
  http.Client? _client;
  bool _cancelled = false;
  bool _working = false;
  int _revision = 0;
  Future<void>? _refreshing;
  Future<String?>? _recognition;
  Object? _owner;
  int _job = 0;
  Timer? _idle;
  File? _verified;
  @override
  bool available = false;
  @override
  bool get installed => _verified != null;
  @override
  bool get busy => _working;

  @override
  Future<void> waitForRecognition() async {
    try {
      await _recognition;
    } on PlatformException {
      // The preceding recognition failed or was interrupted.
    }
  }

  Future<File> _file() async => File(
    p.join((await _directory()).path, 'ocr-models', '$studioOcrModelId.gguf'),
  );

  Future<bool> _valid(File file) {
    final path = file.path;
    final bytes = _bytes;
    final digest = _digest;
    return Isolate.run(() async {
      final input = File(path);
      return await input.exists() &&
          await input.length() == bytes &&
          (await sha256.bind(input.openRead()).first).toString() == digest;
    });
  }

  @override
  Future<void> refresh() {
    if (_working) return Future<void>.value();
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  Future<void> _refresh() async {
    final revision = _revision;
    if (_supported()) {
      try {
        available = await _channel.invokeMethod<bool>('available') ?? false;
      } on MissingPluginException {
        available = false;
      }
    }
    final file = available ? await _file() : null;
    final verified = file != null && await _valid(file) ? file : null;
    if (revision == _revision) {
      _verified = verified;
      notifyListeners();
    }
  }

  @override
  Future<void> install(void Function(int, int) progress) async {
    if (!available || _working) throw StateError('OCR download unavailable');
    _working = true;
    _revision++;
    _cancelled = false;
    final client = _client = _makeClient();
    Directory? staging;
    notifyListeners();
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      staging = await file.parent.createTemp('download-');
      final partial = File(p.join(staging.path, 'model.gguf'));
      final response = await client
          .send(http.Request('GET', _source))
          .timeout(const Duration(seconds: 45));
      if (response.statusCode != 200 ||
          (response.contentLength != null &&
              response.contentLength != _bytes)) {
        throw StateError('Unexpected OCR model response');
      }
      var received = 0;
      final sink = await partial.open(mode: FileMode.writeOnly);
      try {
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 45),
        )) {
          if (_cancelled || chunk.length > _bytes - received) {
            throw StateError('OCR model download interrupted');
          }
          await sink.writeFrom(chunk);
          received += chunk.length;
          progress(received, _bytes);
        }
      } finally {
        await sink.close();
      }
      if (_cancelled ||
          received != _bytes ||
          !await _valid(partial) ||
          _cancelled) {
        throw StateError('OCR model verification failed');
      }
      await partial.rename(file.path);
      _verified = file;
    } catch (_) {
      if (!_cancelled) rethrow;
    } finally {
      client.close();
      _client = null;
      try {
        if (staging != null) await staging.delete(recursive: true);
      } finally {
        _working = false;
        notifyListeners();
      }
    }
  }

  @override
  void cancel() {
    _cancelled = true;
    _client?.close();
  }

  @override
  Future<void> remove() async {
    if (_working) return;
    _working = true;
    _revision++;
    _idle?.cancel();
    _verified = null;
    notifyListeners();
    try {
      try {
        if (_recognition != null) unawaited(_nativeControl('cancel', _job));
        await _recognition;
      } on PlatformException {
        // Release the native context even after a failed recognition.
      }
      await _channel.invokeMethod<void>('unload');
      final file = await _file();
      if (await file.exists()) await file.delete();
    } finally {
      _working = false;
      notifyListeners();
    }
  }

  @override
  Future<String?> recognize(
    Uint8List bytes, {
    required bool pdf,
    Object? owner,
  }) async {
    if (!available && !_working) await refresh();
    final file = _verified;
    if (_working || file == null || _recognition != null) return null;
    _idle?.cancel();
    _owner = owner;
    final recognition = _channel.invokeMethod<String>('recognize', {
      'job': ++_job,
      'model': file.path,
      'bytes': bytes,
      'pdf': pdf,
    });
    _recognition = recognition;
    try {
      return await recognition;
    } finally {
      _recognition = null;
      _owner = null;
      if (!_working) {
        _idle = Timer(const Duration(minutes: 2), () {
          unawaited(_nativeControl('unload'));
        });
      }
    }
  }

  Future<void> _nativeControl(String method, [int? job]) async {
    try {
      await _channel.invokeMethod<void>(method, job);
    } on PlatformException {
      // The worker may already have exited.
    } on MissingPluginException {
      // The engine may be closing.
    }
  }

  @override
  void cancelRecognition(Object owner) {
    if (identical(_owner, owner)) unawaited(_nativeControl('cancel', _job));
  }

  @override
  void dispose() {
    _idle?.cancel();
    cancel();
    super.dispose();
  }
}
