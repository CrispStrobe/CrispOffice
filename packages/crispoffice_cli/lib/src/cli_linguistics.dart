part of 'cli.dart';

Directory _studioRoot() {
  final env = Platform.environment;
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
    throw const CliException('Specify the data directory explicitly.');
  }
  return Directory(p.join(root, 'quds_office_studio'));
}

Future<String> _readLinguisticInput(
  _Context context,
  String file,
  bool document,
) async {
  final String text;
  if (document) {
    final outcome = await docExtract(
      file,
      options: const ExtractOptions(
        format: 'text',
        maxChars: languageInputLimit + 1,
      ),
    );
    if (outcome.result['truncated'] == true) {
      throw const CliException('Extracted text exceeds the 64 KiB limit.');
    }
    text = outcome.result['text'] as String;
  } else {
    text = file == '-'
        ? await context.readStdin()
        : readTextFile(file, maxBytes: languageInputLimit);
  }
  if (text.trim().isEmpty || utf8.encode(text).length > languageInputLimit) {
    throw const CliException('Provide non-empty text of at most 64 KiB.');
  }
  return text;
}

_Group _linguisticCommands(_Context context) => _Group(
  'linguistics',
  'Run the editor’s local language tools on a file or stdin.',
  [
    _LinguisticCommand(
      context,
      'analyze',
      'Analyze German, English or French with local spaCy.',
    ),
    _LinguisticCommand(
      context,
      'morphology',
      'List Arabic readings with Camel Morph.',
    ),
    _LinguisticCommand(
      context,
      'arud',
      'Scan vowelled Arabic verse locally. Separate halves with # or three spaces.',
    ),
    _LinguisticCommand(
      context,
      'detect',
      'Detect proofing languages per script run with CLD3.',
    ),
    _LinguisticCommand(
      context,
      'mark',
      'Add vowel signs or accents using an installed local GGUF.',
    ),
    _LinguisticCommand(
      context,
      'convert',
      'Apply or remove marks, convert Greek Beta Code or Arabizi.',
    ),
  ],
);

final class _LinguisticCommand extends _Command {
  _LinguisticCommand(super.context, this.name, this.description) {
    argParser.addFlag(
      'document',
      negatable: false,
      help: 'Extract plain text from an Office document or PDF first.',
    );
    if (name == 'analyze' || name == 'morphology') {
      argParser.addOption(
        'root',
        help:
            'CrispOffice user data directory containing spacy/ or arabic_morph/.',
      );
    }
    switch (name) {
      case 'analyze':
        argParser
          ..addOption(
            'language',
            abbr: 'l',
            allowed: ['de', 'en', 'fr'],
            mandatory: true,
          )
          ..addFlag(
            'ner',
            negatable: false,
            help: 'Use the installed optional German NER model.',
          );
      case 'morphology':
        argParser.addFlag(
          'rank',
          negatable: false,
          help: 'Require the installed context model and rank readings.',
        );
      case 'arud':
        argParser.addOption(
          'executable',
          help:
              'Trusted crisp-arud path. Defaults to CRISP_ARUD_EXECUTABLE or crisp-arud on PATH.',
        );
      case 'detect':
        argParser.addOption(
          'model',
          help: 'Path to the pinned cld3-f16.gguf asset.',
        );
      case 'mark':
        argParser
          ..addOption(
            'marker',
            allowed: [for (final model in markers.markerModels) model.id],
            defaultsTo: markers.arabicMarkerModel.id,
            help:
                'Ichkil is preferred for Arabic. CrispTashkeel is experimental.',
            allowedHelp: {
              for (final model in markers.markerModels) model.id: model.title,
            },
          )
          ..addOption(
            'model',
            help:
                'Path to the selected pinned GGUF. Defaults to the installed Studio copy.',
          );
      case 'convert':
        argParser
          ..addOption(
            'mode',
            allowed: [
              'arabic',
              'hebrew',
              'greek',
              'beta',
              'to-beta',
              'arabizi',
            ],
            mandatory: true,
          )
          ..addOption(
            'assets',
            help: 'Path to crisp_diacritics/lib/assets for a compiled CLI.',
          );
        for (final flag in _flags) {
          argParser.addFlag(flag, negatable: false);
        }
    }
  }

  static final _flags = {'strip', 'reduced', ...linguistics.options.keys};
  @override
  final String name;
  @override
  final String description;
  @override
  String get invocation => 'crispoffice linguistics $name [options] FILE|-';

  Directory get root {
    final path = option('root');
    if (path == null) return _studioRoot();
    if (path.trim().isEmpty) usageException('Specify a non-empty --root.');
    return Directory(path).absolute;
  }

  @override
  Future<void> run() async {
    final file = onlyArgument;
    final document = argResults!.flag('document');
    if (document && file == '-') {
      usageException('--document requires a file path.');
    }
    if (name == 'analyze' &&
        argResults!.flag('ner') &&
        option('language') != 'de') {
      usageException(
        '--ner applies only to German. English and French include NER.',
      );
    }
    final flags = <String>{};
    if (name == 'convert') {
      flags.addAll(_flags.where(argResults!.flag));
      final allowed = switch (option('mode')) {
        'hebrew' => const {
          'strip',
          'reduced',
          'known-only',
          'bare-name',
          'dots-only',
          'mishnah',
        },
        'greek' => const {'strip', 'reduced', 'bare-words', 'no-grave'},
        'arabic' => const {'strip', 'reduced'},
        _ => const <String>{},
      };
      if (!allowed.containsAll(flags) ||
          (flags.contains('strip') && flags.length != 1)) {
        usageException('Choose compatible mark options for the selected mode.');
      }
    }
    try {
      final text = await _readLinguisticInput(context, file, document);
      if (name == 'mark') {
        return await _mark(text);
      }
      if (name == 'arud') {
        return await _scanVerse(text);
      }
      if (name == 'convert') {
        final mode = required('mode');
        final value = await linguistics.convert(
          text,
          mode,
          option('assets'),
          flags,
        );
        if (asJson) return context.json({'mode': mode, 'text': value});
        context.out.write(value);
        return;
      }
      final result = switch (name) {
        'analyze' => await linguistics.analyze(
          text,
          required('language'),
          root,
          entities: argResults!.flag('ner'),
        ),
        'morphology' => await linguistics.morphology(
          text,
          root,
          rank: argResults!.flag('rank'),
        ),
        'detect' => await linguistics.detect(text, option('model')),
        _ => throw StateError('Unsupported linguistic analysis.'),
      };
      context.json(result);
    } on UsageException {
      rethrow;
    } on CliException {
      rethrow;
    } on DocException catch (error) {
      throw CliException(error.message);
    } on StateError catch (error) {
      throw CliException(error.message);
    } on ArgumentError {
      throw const CliException(
        'Invalid language tool configuration. Check the paths and trusted digest.',
      );
    } on FileSystemException {
      rethrow;
    } on Exception catch (error) {
      throw CliException('Linguistic analysis failed: $error');
    }
  }

  Future<void> _mark(String text) async {
    final id = required('marker');
    final model = markers.markerModels.singleWhere((m) => m.id == id);
    final file = File(
      option('model') ?? p.join(_studioRoot().path, 'marks', id),
    );
    if (!await file.exists()) {
      throw CliException(
        'Install $id in Studio or specify --model with the GGUF from ${model.source}.',
      );
    }
    if (await file.length() != model.bytes) {
      throw CliException('The file does not match the published $id model.');
    }
    final bytes = await file.readAsBytes();
    if (sha256.convert(bytes).toString() != model.sha256) {
      throw CliException('SHA-256 verification failed for $id.');
    }
    final engine = markers.Marker.read(bytes);
    final marked = markers.applyChanges(text, engine.changes(text));
    const warning =
        'Experimental model with uncalibrated scores. Review every word.';
    if (asJson) {
      context.json({
        'marker': id,
        'language': model.language,
        'experimental': model.experimental,
        if (model.experimental) 'warning': warning,
        'text': marked,
      });
    } else {
      if (model.experimental) {
        context.errors.writeln(warning);
      }
      context.out.write(marked);
    }
  }

  Future<void> _scanVerse(String text) async {
    final scanner = ArudScanner(executable: option('executable'));
    try {
      final verses = await scanner.scan(text);
      if (asJson) {
        context.json({
          'verses': [for (final verse in verses) verse.toJson()],
        });
        return;
      }
      for (final verse in verses) {
        context.out.writeln('${verse.line}. ${verse.text}');
        context.out.writeln(verse.description);
        final data = verse.report;
        if (data.containsKey('first')) {
          context.out.writeln(
            "${data['first']} / ${data['second']}   Ending ${data['ending']}",
          );
        }
        for (final m in verse.matches) {
          context.out.writeln(
            "${m['name']} (${m['form']})   ${m['first']} / ${m['second']}",
          );
        }
        for (final r in verse.review) {
          context.out.writeln(
            "Review ${r['name']} (${r['form']}), half ${r['half']}, position ${r['position']}   ${r['pattern']}",
          );
        }
      }
    } on ProcessException {
      throw const CliException(
        'Cannot start crisp-arud. Set CRISP_ARUD_EXECUTABLE or pass --executable.',
      );
    } finally {
      scanner.close();
    }
  }
}
