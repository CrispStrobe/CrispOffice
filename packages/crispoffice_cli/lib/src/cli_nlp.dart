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
  return Directory(p.join(_studioRoot().path, 'crispnlp'));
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
        help: 'Language or optional model code (required).',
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
  _NlpModels(super.context) : super(language: false);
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
  _NlpInstall(super.context) {
    argParser.addFlag(
      'repair',
      negatable: false,
      help: 'Replace a corrupt model only after verifying its replacement.',
    );
  }
  @override
  final name = 'install';
  @override
  final description =
      'Download or verify one pinned CrispNLP model from Hugging Face.';
  @override
  Future<void> execute(NativeCrispNlpHost host) async {
    final selected = model;
    if (argResults!.flag('repair')) {
      await host.repair(selected);
    } else {
      await host.install(selected);
    }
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
    if (document && file == '-') {
      usageException('--document requires a file path.');
    }
    if (!host.installed(selected)) {
      throw CliException(
        'Missing ${selected.filename}. Run nlp install --language ${selected.code} with the same model directory.',
      );
    }
    if (!host.available) {
      throw const CliException(
        'Set CRISPOFFICE_CRISP_AR or pass --executable with the path to crisp-ar.',
      );
    }
    final text = await _readLinguisticInput(context, file, document);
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
              'stem_pos': ?crispNlpStemPos(t),
              'dep': t.dependency,
              'head': t.head,
              'segments': t.segments,
              if (t.classical case final reading?)
                'classical': {
                  'diac': reading.diac,
                  'lemma': reading.lemma,
                  'root': reading.root,
                  'pos': reading.pos,
                  'rule': reading.rule,
                },
              if (t.segmentPos.isNotEmpty) 'segment_pos': t.segmentPos,
            },
        ],
        'entities': result.entities,
        if (selected == CrispNlpModel.latin)
          'analysis': analyzeLatinResult(
            text,
            result,
            model: selected.filename,
          ).toJson(),
      });
    } else {
      context.out.writeln('index\ttext\tpos\tdep\thead\tsegments');
      for (final (i, t) in result.tokens.indexed) {
        context.out.writeln(
          '$i\t${t.text}\t${t.pos}\t${t.dependency}\t${t.head}\t${formatCrispNlpSegments(t)}',
        );
      }
      for (final entity in result.entities) {
        context.out.writeln('Entity\t$entity');
      }
    }
  }
}

final class _NlpLatin extends _Command {
  _NlpLatin(super.context) {
    argParser
      ..addFlag(
        'syntax',
        negatable: false,
        help:
            'Show tentative Latin dependencies with zero-based heads and evidence.',
      )
      ..addFlag(
        'document',
        negatable: false,
        help: 'Extract plain text from an Office document or PDF first.',
      )
      ..addFlag(
        'georges',
        negatable: false,
        help:
            'Send the input text to local Georges at 127.0.0.1:8766 for German suggestions.',
      )
      ..addFlag(
        'predict',
        negatable: false,
        help: 'Include tentative macrons on ambiguous forms.',
      )
      ..addFlag(
        'apply',
        negatable: false,
        help: 'Write marked text to stdout. The input file stays unchanged.',
      );
  }

  @override
  final name = 'latin';
  @override
  final description = 'Inspect Latin readings and preview macrons offline.';
  @override
  String get invocation => 'crispoffice nlp latin [options] FILE|-';

  @override
  Future<void> run() async {
    final file = onlyArgument;
    final document = argResults!.flag('document');
    if (document && file == '-') {
      usageException('--document requires a file path.');
    }
    final String text;
    try {
      text = await _readLinguisticInput(context, file, document);
    } on DocException catch (error) {
      throw CliException(error.message);
    }
    final analysis = analyzeLatin(text);
    final syntax = argResults!.flag('syntax')
        ? analysis.syntaxHints
        : const <LatinLink?>[];
    final predict = argResults!.flag('predict');
    final apply = argResults!.flag('apply');
    final georges = argResults!.flag('georges');
    if (georges && apply && !asJson) {
      usageException('Use --json to combine --georges with --apply.');
    }
    final Map<int, GeorgesHint> hints;
    try {
      hints = georges ? await GeorgesQuery(analysis).send() : {};
    } on FormatException catch (error) {
      throw CliException(error.message);
    }
    final preview = analysis.preview(predict: predict);
    if (asJson) {
      context.json({
        if (argResults!.flag('syntax'))
          'syntaxHints': [
            for (final (token, link) in syntax.indexed)
              if (link != null)
                {
                  'token': token,
                  'head': link.head,
                  'relation': link.relation,
                  'evidence': link.evidence,
                },
          ],
        ...analysis.toJson(),
        if (georges)
          'georges': {
            'source': georgesSource,
            'model': georgesModel,
            'results': [
              for (final entry in hints.entries)
                {'token': entry.key, ...entry.value.toJson()},
            ],
          },
        'preview': preview,
        'predict': predict,
        'changes': [
          for (final edit in analysis.changes(predict: predict))
            {
              'start': edit.start,
              'end': edit.end,
              'replacement': edit.replacement,
            },
        ],
        if (apply) 'output': preview,
      });
    } else if (apply) {
      context.out.write(preview);
    } else {
      context.out.writeln('Macron preview\t$preview');
      if (georges && hints.isEmpty) {
        context.out.writeln('No contextual Georges suggestions.');
      }
      for (final (i, token) in analysis.tokens.indexed) {
        final suggestions = token.suggestions;
        context.out.writeln(
          [
            i,
            token.text,
            token.syllables.join('·'),
            if (token.stress case final stress?) 'stress=${stress + 1}',
            if (token.agreesWith case final head?) 'related=$head',
            if (i < syntax.length && syntax[i] != null)
              '~${syntax[i]!.relation}(${syntax[i]!.head ?? "-"}, ${syntax[i]!.evidence})',
            ?token.agreement,
            if (token.issue case final issue?) 'check=$issue',
            if (suggestions.isNotEmpty) 'suggest=${suggestions.join(", ")}',
          ].join('\t'),
        );
        if (hints[i] case final hint?) {
          context.out.writeln(
            'Georges 1843\t${hint.sense.id}\t${hint.sense.definition}\t'
            'gap=${hint.gap}\treviewed=${hint.reviewed}\t${hint.url}',
          );
          for (final alt in hint.alternatives) {
            context.out.writeln(
              'Alternative\t${alt.id}\t${alt.definition}\treviewed=${alt.reviewed}',
            );
          }
        }
        for (final r in token.readings) {
          context.out.writeln(
            '${r.id == token.preferred?.id ? "*" : " "}\t${_readingRow(r)}',
          );
        }
      }
    }
  }
}

String _readingRow(Reading reading) => [
  reading.form,
  reading.lemma,
  reading.pos,
  reading.features,
  reading.citation,
  reading.source,
].join('\t');

final class _NlpInflect extends _Command {
  _NlpInflect(super.context);
  @override
  final name = 'inflect';
  @override
  final description = 'List known Latin inflections for one lemma.';
  @override
  String get invocation => 'crispoffice nlp inflect LEMMA';
  @override
  Future<void> run() async {
    final lemma = onlyArgument.trim();
    if (lemma.isEmpty || RegExp(r'\s').hasMatch(lemma)) {
      usageException('Specify one Latin lemma.');
    }
    final forms = inflectLatin(lemma);
    if (asJson) {
      context.json({
        'language': 'la',
        'lemma': lemma,
        'forms': [for (final form in forms) form.toJson()],
      });
    } else {
      context.out.writeln('form\tlemma\tpos\tfeatures\tcitation\tsource');
      for (final form in forms) {
        context.out.writeln(_readingRow(form));
      }
    }
  }
}
