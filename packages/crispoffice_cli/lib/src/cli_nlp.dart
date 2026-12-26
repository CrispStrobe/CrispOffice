part of 'cli.dart';

/// The desktop editor uses the same per-user data root. Sandboxed installations
/// can share a directory explicitly via CRISPOFFICE_CRISPNLP_MODELS.
Directory _nlpDirectory(String? override) {
  final env = Platform.environment;
  final configured = override ?? env['CRISPOFFICE_CRISPNLP_MODELS'];
  if (configured != null) {
    if (configured.trim().isEmpty) {
      throw const CliException('Specify a non-empty model directory.');
    }
    return Directory(configured).absolute;
  }
  final home = env['HOME'];
  final data = env['XDG_DATA_HOME'];
  final root = Platform.isWindows
      ? env['APPDATA'] ?? env['LOCALAPPDATA']
      : Platform.isMacOS
      ? home == null
            ? null
            : p.join(home, 'Library', 'Application Support')
      : data != null && data.isNotEmpty
      ? data
      : home == null
      ? null
      : p.join(home, '.local', 'share');
  if (root == null || !p.isAbsolute(root)) {
    throw const CliException('Specify --model-dir for the local models.');
  }
  return Directory(p.join(root, 'quds_office_studio', 'crispnlp'));
}

abstract class _NlpCommand extends _Command {
  _NlpCommand(super.context, {bool language = true}) {
    argParser.addOption(
      'model-dir',
      help: 'Directory containing compact GGUF files.',
    );
    if (language) {
      argParser.addOption(
        'language',
        abbr: 'l',
        allowed: [for (final model in CrispNlpModel.values) model.code],
        help: 'Language code (required).',
      );
    }
  }

  CrispNlpModel get model {
    final code = required('language');
    return CrispNlpModel.values.singleWhere((m) => m.code == code);
  }

  Future<void> execute(NativeCrispNlpHost host);

  @override
  Future<void> run() async {
    if (name != 'analyze' && argResults!.rest.isNotEmpty) {
      usageException('Unexpected positional argument.');
    }
    final binary = name == 'analyze' ? option('executable') : null;
    final host = NativeCrispNlpHost(
      executable: binary == null ? null : File(binary).absolute.path,
      directory: _nlpDirectory(option('model-dir')),
    );
    try {
      await execute(host);
    } on UsageException {
      rethrow;
    } on CliException {
      rethrow;
    } on DocException catch (error) {
      throw CliException(error.message);
    } on FormatException catch (error) {
      throw CliException(error.message);
    } on StateError catch (error) {
      throw CliException(error.message);
    } on IOException {
      throw const CliException(
        'CrispNLP could not access the model, executable or download.',
      );
    } on Exception {
      throw const CliException('CrispNLP could not complete the request.');
    } finally {
      host.close();
    }
  }
}

final class _NlpModels extends _NlpCommand {
  _NlpModels(_Context context) : super(context, language: false);
  @override
  final name = 'models';
  @override
  final description =
      'List the pinned models and local files without network access.';
  @override
  Future<void> execute(NativeCrispNlpHost host) async {
    final models = [
      for (final model in CrispNlpModel.values)
        <String, Object>{
          'language': model.code,
          'name': model.label,
          'filename': model.filename,
          'url': model.uri.toString(),
          'sha256': model.sha256,
          'bytes': model.bytes,
          'present': host.installed(model),
        },
    ];
    if (asJson) {
      context.json({'directory': host.directory.path, 'models': models});
    } else {
      context.out.writeln(host.directory.path);
      for (final model in models) {
        context.out.writeln(
          '${model['language']}\t${model['name']}\t${model['filename']}\t${model['present'] == true ? 'present' : 'missing'}',
        );
      }
    }
  }
}

final class _NlpInstall extends _NlpCommand {
  _NlpInstall(super.context);
  @override
  final name = 'install';
  @override
  final description =
      'Download or verify one pinned CrispNLP model from Hugging Face.';
  @override
  Future<void> execute(NativeCrispNlpHost host) async {
    final selected = model;
    await host.install(selected);
    final path = p.join(host.directory.path, selected.filename);
    if (asJson) {
      context.json({
        'path': path,
        'language': selected.code,
        'sha256': selected.sha256,
      });
    } else {
      context.out.writeln('Verified $path');
    }
  }
}

final class _NlpAnalyze extends _NlpCommand {
  _NlpAnalyze(super.context) {
    argParser
      ..addFlag(
        'document',
        negatable: false,
        help: 'Extract plain text from an Office document or PDF first.',
      )
      ..addOption('executable', help: 'Path to the trusted crisp-ar helper.');
  }
  @override
  final name = 'analyze';
  @override
  final description =
      'Analyze a UTF-8 file or stdin (-) locally. Maximum 64 KiB.';
  @override
  String get invocation =>
      'crispoffice nlp analyze --language CODE [--document] FILE|-';

  @override
  Future<void> execute(NativeCrispNlpHost host) async {
    final selected = model;
    final file = onlyArgument;
    final document = argResults!.flag('document');
    if (document && file == '-')
      usageException('--document requires a file path.');
    if (!host.installed(selected)) {
      throw CliException(
        'Missing ${selected.filename}. Run nlp install --language ${selected.code} with the same model directory.',
      );
    }
    if (!host.available)
      throw const CliException(
        'Set CRISPOFFICE_CRISP_AR or pass --executable with the path to crisp-ar.',
      );
    final String text;
    if (document) {
      final outcome = await docExtract(
        file,
        options: const ExtractOptions(format: 'text', maxChars: 65537),
      );
      if (outcome.result['truncated'] == true)
        throw const CliException('Extracted text exceeds the 64 KiB limit.');
      text = outcome.result['text'] as String;
    } else {
      text = file == '-'
          ? await context.readStdin()
          : readTextFile(file, maxBytes: 65536);
    }
    if (text.trim().isEmpty || utf8.encode(text).length > 65536)
      throw const CliException('Provide non-empty text of at most 64 KiB.');
    final result = await host.analyze(selected, text);
    if (asJson) {
      context.json({
        'language': selected.code,
        'model': selected.filename,
        'text': text,
        'offsetUnit': 'utf16',
        'tokens': [
          for (final (i, t) in result.tokens.indexed)
            {
              'index': i,
              'text': t.text,
              'start': t.start,
              'end': t.end,
              'pos': t.pos,
              'dep': t.dependency,
              'head': t.head,
              'segments': t.segments,
            },
        ],
        'entities': result.entities,
      });
    } else {
      context.out.writeln('index\ttext\tpos\tdep\thead\tsegments');
      for (final (i, t) in result.tokens.indexed) {
        context.out.writeln(
          '$i\t${t.text}\t${t.pos}\t${t.dependency}\t${t.head}\t${t.segments.join(" + ")}',
        );
      }
      for (final entity in result.entities) {
        context.out.writeln('Entity\t$entity');
      }
    }
  }
}
