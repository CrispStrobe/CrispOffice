import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'crispnlp.dart';

/// The executable is supplied by the administrator. Downloads only install data.
final class NativeCrispNlpHost implements CrispNlpHost {
  NativeCrispNlpHost({String? executable, required this.directory})
    : executable =
          executable ??
          Platform.environment['CRISPOFFICE_CRISP_AR'] ??
          p.join(
            File(Platform.resolvedExecutable).parent.path,
            Platform.isWindows ? 'crisp-ar.exe' : 'crisp-ar',
          );

  final String executable;
  final Directory directory;
  Process? _process;
  HttpClient? _client;
  bool _closed = false;

  @override
  bool get available =>
      p.isAbsolute(executable) && File(executable).existsSync();

  File _file(CrispNlpModel model) =>
      File(p.join(directory.path, model.filename));

  @override
  bool installed(CrispNlpModel model) => _file(model).existsSync();

  static Future<void> _verify(File file, CrispNlpModel model) async {
    await Isolate.run(() {
      if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
              FileSystemEntityType.file ||
          file.lengthSync() != model.bytes ||
          sha256.convert(file.readAsBytesSync()).toString() != model.sha256) {
        throw const FormatException('Model verification failed');
      }
    });
  }

  @override
  Future<void> install(CrispNlpModel model) async {
    if (_closed || !p.isAbsolute(directory.path)) {
      throw StateError('Invalid model directory');
    }
    final file = _file(model);
    if (installed(model)) return _verify(file, model);
    await directory.create(recursive: true);
    final temp = await directory.createTemp('download-');
    final partial = File(p.join(temp.path, model.filename));
    final client = _client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(model.uri);
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      if (response.statusCode != 200 || response.contentLength > model.bytes) {
        throw const HttpException('Invalid model response');
      }
      var received = 0;
      final sink = partial.openWrite();
      try {
        await for (final bytes in response.timeout(
          const Duration(seconds: 30),
        )) {
          received += bytes.length;
          if (received > model.bytes) {
            throw const FormatException('Model too large');
          }
          sink.add(bytes);
        }
      } finally {
        await sink.close();
      }
      await _verify(partial, model);
      if (_closed) return;
      if (installed(model)) {
        await _verify(file, model);
      } else {
        await partial.rename(file.path);
      }
    } finally {
      client.close(force: true);
      _client = null;
      await temp.delete(recursive: true);
    }
  }

  @override
  Future<CrispNlpResult> analyze(CrispNlpModel model, String text) async {
    if (!available || _closed || _process != null) {
      throw StateError('CrispNLP unavailable');
    }
    final input = utf8.encode(text);
    if (input.length > 65536 || text.contains('\u0000')) {
      throw const FormatException('Invalid input');
    }
    final file = _file(model);
    await _verify(file, model);
    if (_closed) throw StateError('Closed');
    final process = await Process.start(
      executable,
      ['--language', model.language, '--model', file.absolute.path],
      // Older helpers require a positive flag. Preserve the operator's opt-out.
      environment: {
        'CRISPEMBED_ARABIC_NLP':
            Platform.environment['CRISPEMBED_ARABIC_NLP'] ?? '1',
      },
    );
    _process = process;
    if (_closed) process.kill(ProcessSignal.sigkill);
    try {
      Future<void> write() async {
        process.stdin.add(input);
        await process.stdin.close();
      }

      final values = await (
        process.exitCode,
        process.stdout.transform(utf8.decoder).join(),
        process.stderr.drain<void>(),
        write(),
      ).wait.timeout(const Duration(seconds: 45));
      if (values.$1 != 0 || _closed) throw StateError('Analysis failed');
      return decodeCrispNlp(text, values.$2);
    } catch (_) {
      process.kill(ProcessSignal.sigkill);
      rethrow;
    } finally {
      _process = null;
    }
  }

  @override
  void close() {
    _closed = true;
    _process?.kill(ProcessSignal.sigkill);
    _client?.close(force: true);
  }
}
