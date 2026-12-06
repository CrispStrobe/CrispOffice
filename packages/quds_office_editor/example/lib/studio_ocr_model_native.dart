import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:quds_office_editor/quds_office_editor.dart'
    show PdfOcrLine, PdfOcrWordRange;

import 'studio_ocr_model.dart';

StudioOcrModel createStudioOcrModel() => NativeStudioOcrModel();

class NativeStudioOcrModel extends StudioOcrModel {
  NativeStudioOcrModel({
    this._directory = getApplicationSupportDirectory,
    this._temporaryDirectory = getTemporaryDirectory,
    http.Client Function() client = http.Client.new,
    this._channel = const MethodChannel('com.crispoffice/mail_ocr'),
    Uri? source,
    this._bytes = studioOcrModelBytes,
    this._digest = studioOcrModelSha256,
    this._supported = _mac,
    this._additionalPackages,
  }) : _makeClient = client,
       _source = source ?? studioOcrModelSource;

  static bool _mac() => Platform.isMacOS;
  final Future<Directory> Function() _directory;
  final Future<Directory> Function() _temporaryDirectory;
  final http.Client Function() _makeClient;
  final MethodChannel _channel;
  final Uri _source;
  final int _bytes;
  final String _digest;
  final bool Function() _supported;
  final List<StudioOcrPackage>? _additionalPackages;
  http.Client? _client;
  bool _cancelled = false;
  bool _working = false;
  int _revision = 0;
  Future<void>? _refreshing;
  Future<String?>? _recognition;
  Object? _owner;
  int _job = 0;
  Timer? _idle;
  final _verified = <String, List<File>>{};
  String? _selected;
  String? _runningPackage;
  Object? _pdfOwner;
  Completer<void>? _pdfStop;

  @override
  List<StudioOcrPackage> get packages => [
    StudioOcrPackage(studioOcrModelId, studioOcrModelTitle, [
      (
        name: 'model.gguf',
        source: _source,
        bytes: _bytes,
        digest: _digest,
        asset: null,
      ),
    ]),
    ...(_additionalPackages ?? studioOcrPackages.skip(1)),
  ];

  StudioOcrPackage _package(String id) =>
      packages.firstWhere((package) => package.id == id);

  @override
  String? get activePackageId => _verified.containsKey(_selected)
      ? _selected
      : packages
            .where(
              (package) => package.mail && _verified.containsKey(package.id),
            )
            .firstOrNull
            ?.id;

  @override
  bool packageInstalled(String id) => _verified.containsKey(id);
  @override
  bool available = false;
  @override
  bool get installed => _verified.isNotEmpty;
  @override
  bool get busy => _working || _pdfOwner != null;

  @override
  Future<void> waitForRecognition() async {
    try {
      await _recognition;
    } on PlatformException {
      // The preceding recognition failed or was interrupted.
    }
  }

  Future<Directory> _root() async =>
      Directory(p.join((await _directory()).path, 'ocr-models'));

  List<File> _files(Directory root, StudioOcrPackage package) =>
      package.id == studioOcrModelId
      ? [File(p.join(root.path, '$studioOcrModelId.gguf'))]
      : [
          for (final weight in package.weights)
            File(p.join(root.path, package.id, weight.name)),
        ];

  Future<bool> _valid(File file, StudioOcrWeight weight) {
    final path = file.path;
    final bytes = weight.bytes;
    final digest = weight.digest;
    return Isolate.run(() async {
      final input = File(path);
      return await input.exists() &&
          await input.length() == bytes &&
          (await sha256.bind(input.openRead()).first).toString() == digest;
    });
  }

  Future<bool> _validPackage(List<File> files, StudioOcrPackage package) async {
    for (final (index, file) in files.indexed) {
      if (!await _valid(file, package.weights[index])) return false;
    }
    return true;
  }

  @override
  Future<void> usePackage(String id) async {
    if (busy || !packageInstalled(id) || !_package(id).mail) return;
    _working = true;
    _revision++;
    Directory? stage;
    try {
      final root = await _root();
      final selected = File(p.join(root.path, 'selected'));
      stage = await root.createTemp('selection-');
      final pending = await File(
        p.join(stage.path, 'id'),
      ).writeAsString(id, flush: true);
      await pending.rename(selected.path);
      _selected = id;
    } finally {
      try {
        await stage?.delete(recursive: true);
      } finally {
        _working = false;
        notifyListeners();
      }
    }
  }

  @override
  Future<void> refresh() {
    if (busy) return Future<void>.value();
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
    final verified = <String, List<File>>{};
    String? selected;
    if (available) {
      final root = await _root();
      for (final package in packages) {
        final files = _files(root, package);
        if (await _validPackage(files, package)) verified[package.id] = files;
      }
      final preference = File(p.join(root.path, 'selected'));
      if (await preference.exists() && await preference.length() <= 64) {
        selected = String.fromCharCodes(await preference.readAsBytes());
      }
    }
    if (revision == _revision) {
      _verified
        ..clear()
        ..addAll(verified);
      _selected = selected;
      notifyListeners();
    }
  }

  @override
  Future<void> install(void Function(int, int) progress) =>
      installPackage(studioOcrModelId, progress);

  @override
  Future<void> installPackage(
    String id,
    void Function(int, int) progress,
  ) async {
    if (!available || busy) throw StateError('OCR download unavailable');
    if (packageInstalled(id)) return;
    final package = _package(id);
    _working = true;
    _revision++;
    _cancelled = false;
    final client = _client = _makeClient();
    Directory? staging;
    notifyListeners();
    try {
      final root = await _root();
      await root.create(recursive: true);
      staging = await root.createTemp('download-');
      var received = 0;
      for (final weight in package.weights) {
        if (_cancelled) return;
        final partial = File(p.join(staging.path, weight.name));
        final matching = [
          for (final candidate in packages)
            if (_verified[candidate.id] case final files?)
              for (final (index, candidateWeight) in candidate.weights.indexed)
                if (candidateWeight == weight) files[index],
        ].firstOrNull;
        if (weight.asset case final asset?) {
          final bundled = await rootBundle.load(asset);
          if (bundled.lengthInBytes != weight.bytes) {
            throw StateError('OCR model verification failed');
          }
          await partial.writeAsBytes(
            bundled.buffer.asUint8List(
              bundled.offsetInBytes,
              bundled.lengthInBytes,
            ),
            flush: true,
          );
        } else if (matching != null && await _valid(matching, weight)) {
          await matching.copy(partial.path);
        } else {
          await _downloadWeight(client, weight, partial, (count) {
            progress(received + count, package.bytes);
          });
        }
        if (_cancelled || !await _valid(partial, weight) || _cancelled) {
          throw StateError('OCR model verification failed');
        }
        received += weight.bytes;
        progress(received, package.bytes);
      }
      if (_cancelled) return;
      final files = _files(root, package);
      if (id == studioOcrModelId) {
        await File(
          p.join(staging.path, 'model.gguf'),
        ).rename(files.single.path);
      } else {
        final destination = files.first.parent;
        if (await destination.exists()) {
          if (await _validPackage(files, package)) {
            _verified[id] = files;
            return;
          }
          await destination.delete(recursive: true);
        }
        if (_cancelled) return;
        await staging.rename(destination.path);
        staging = null;
      }
      _verified[id] = files;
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

  Future<void> _downloadWeight(
    http.Client client,
    StudioOcrWeight weight,
    File partial,
    void Function(int) progress,
  ) async {
    final response = await client
        .send(http.Request('GET', weight.source))
        .timeout(const Duration(seconds: 45));
    if (response.statusCode != 200 ||
        (response.contentLength != null &&
            response.contentLength != weight.bytes)) {
      throw StateError('Unexpected OCR model response');
    }
    var received = 0;
    final sink = await partial.open(mode: FileMode.writeOnly);
    try {
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 45),
      )) {
        if (_cancelled || chunk.length > weight.bytes - received) {
          throw StateError('OCR model download interrupted');
        }
        await sink.writeFrom(chunk);
        received += chunk.length;
        progress(received);
      }
    } finally {
      await sink.close();
    }
  }

  @override
  void cancel() {
    _cancelled = true;
    _client?.close();
  }

  @override
  Future<void> remove() => removePackage(studioOcrModelId);

  @override
  Future<void> removePackage(String id) async {
    if (busy || !packageInstalled(id)) return;
    _working = true;
    _revision++;
    final removingCurrent = id == activePackageId || id == _runningPackage;
    final files = _verified.remove(id)!;
    notifyListeners();
    try {
      if (removingCurrent) {
        _idle?.cancel();
        if (_recognition != null) unawaited(_nativeControl('cancel', _job));
        await waitForRecognition();
        await _channel.invokeMethod<void>('unload');
      }
      if (id == studioOcrModelId) {
        await files.single.delete();
      } else {
        await files.first.parent.delete(recursive: true);
      }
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
    if (!available && !busy) await refresh();
    final id = activePackageId;
    if (busy || id == null) return null;
    return _recognize(id, bytes, pdf: pdf, owner: owner);
  }

  @override
  Future<void> recognizePdf({
    required Future<Uint8List> Function() readBytes,
    required String packageId,
    required Iterable<int> pages,
    required Object owner,
    required void Function(int page, StudioPdfOcrPage? result) onPage,
    bool forceRaster = false,
    bool includeTextTables = false,
  }) async {
    if (!available ||
        busy ||
        !packageInstalled(packageId) ||
        !_package(packageId).availableForPdf ||
        !reserveScan(owner)) {
      throw StateError('OCR is unavailable or in use');
    }
    _pdfOwner = owner;
    final stop = _pdfStop = Completer<void>();
    notifyListeners();
    Directory? stage;
    try {
      await Future.any([waitForRecognition(), stop.future]);
      if (stop.isCompleted) return;
      final bytes = await readBytes();
      if (stop.isCompleted) return;
      if (bytes.isEmpty) throw StateError('PDF is empty');
      final temporary = await _temporaryDirectory();
      stage = await temporary.createTemp('crispoffice-ocr-');
      final source = await File(
        p.join(stage.path, 'source.pdf'),
      ).writeAsBytes(bytes);
      final empty = Uint8List(0);
      for (final page in pages) {
        if (stop.isCompleted) break;
        final text = await _recognize(
          packageId,
          empty,
          pdf: true,
          owner: owner,
          pdfPath: source.path,
          pdfPage: page,
          forceRaster: forceRaster,
          includeTextTables: includeTextTables,
        );
        if (!stop.isCompleted) {
          onPage(page, text == null ? null : _decodePdfPage(text));
        }
      }
    } finally {
      try {
        await stage?.delete(recursive: true);
      } finally {
        _pdfOwner = null;
        _pdfStop = null;
        releaseScan(owner);
      }
    }
  }

  StudioPdfOcrPage _decodePdfPage(String response) {
    final page = jsonDecode(response) as Map<String, dynamic>;
    final lines = <PdfOcrLine>[];
    for (final line in page['lines'] as List<dynamic>) {
      lines.add((
        text: line['text'] as String,
        x: (line['x'] as num).toDouble(),
        y: (line['y'] as num).toDouble(),
        dx: (line['dx'] as num).toDouble(),
        dy: (line['dy'] as num).toDouble(),
        height: (line['height'] as num).toDouble(),
        words: switch (line['words']) {
          final List<dynamic> words => <PdfOcrWordRange>[
            for (final word in words)
              (
                start: (word['start'] as num).toDouble(),
                end: (word['end'] as num).toDouble(),
              ),
          ],
          _ => null,
        },
      ));
    }
    final tables =
        (page['tables'] as List<dynamic>?)?.cast<String>() ?? const [];
    final layouts = page['tableLayouts'];
    return (
      text: page['text'] as String,
      lines: lines,
      tables: tables,
      tableLayouts: layouts is List && layouts.length == tables.length
          ? layouts.map(_decodeTableLayout).toList()
          : const [],
    );
  }

  StudioPdfOcrTableLayout? _decodeTableLayout(Object? json) {
    if (json case {
      'merges': final List<dynamic> merges,
      'rightToLeft': final bool rightToLeft,
    }) {
      return (
        rightToLeft: rightToLeft,
        merges: [
          for (final merge in merges)
            if (merge case {
              'r1': final int r1,
              'c1': final int c1,
              'r2': final int r2,
              'c2': final int c2,
            })
              (r1: r1, c1: c1, r2: r2, c2: c2),
        ],
      );
    }
    return null;
  }

  Future<String?> _recognize(
    String id,
    Uint8List bytes, {
    required bool pdf,
    Object? owner,
    String? pdfPath,
    int? pdfPage,
    bool forceRaster = false,
    bool includeTextTables = false,
  }) async {
    final files = _verified[id];
    if (_working || files == null || _recognition != null) {
      return null;
    }
    final package = _package(id);
    _idle?.cancel();
    _owner = owner;
    _runningPackage = id;
    final recognition = _channel.invokeMethod<String>('recognize', {
      'job': ++_job,
      'model': files.last.path,
      if (files.length > 1) 'detector': files.first.path,
      if (package.tesseract) 'tesseract': true,
      if (package.visualRtl) 'visualRtl': true,
      'pdfPath': ?pdfPath,
      'pdfPage': ?pdfPage,
      if (forceRaster) 'forceRaster': true,
      if (includeTextTables) 'includeTextTables': true,
      'bytes': bytes,
      'pdf': pdf,
    });
    _recognition = recognition;
    try {
      return await recognition;
    } finally {
      _recognition = null;
      _owner = null;
      _runningPackage = null;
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
    if (_pdfStop case final stop?
        when identical(_pdfOwner, owner) && !stop.isCompleted) {
      stop.complete();
    }
    if (identical(_owner, owner)) unawaited(_nativeControl('cancel', _job));
  }

  @override
  void dispose() {
    _idle?.cancel();
    cancel();
    super.dispose();
  }
}
