part of 'cli.dart';

_Group _proofCommands(_Context context) =>
    _Group('proof', 'Check spelling and grammar or look up synonyms locally.', [
      _ProofCheck(context),
      _ProofThesaurus(context),
      _ProofDictionaries(
        context,
        'dictionaries',
        'List pinned Hunspell dictionaries and verify local installations.',
      ),
      _ProofDictionaries(
        context,
        'install',
        'Download one pinned dictionary and its notices.',
      ),
    ]);

abstract class _ProofCommand extends _Command {
  _ProofCommand(super.context);

  void addRoot() => argParser.addOption(
    'data-root',
    help: 'Studio data directory containing hunspell/.',
  );

  HunspellInstaller get installer {
    final path = option('data-root');
    return HunspellInstaller(
      path == null ? _studioRoot() : Directory(path).absolute,
    );
  }

  hunspell.HunspellBundleDownload get bundle {
    final id = required('id');
    return hunspell.hunspellCatalog.firstWhere(
      (b) => b.id == id,
      orElse: () =>
          usageException('Unknown dictionary. Run proof dictionaries.'),
    );
  }

  Future<void> execute();
  @override
  Future<void> run() async {
    try {
      await execute();
    } on DocException catch (error) {
      throw CliException(error.message);
    } on HunspellInstallException catch (error) {
      throw CliException(error.message);
    } on FormatException catch (error) {
      throw CliException(error.message);
    } on IOException {
      throw const CliException(
        'Could not access the file, dictionary or download.',
      );
    }
  }
}

final class _ProofDictionaries extends _ProofCommand {
  _ProofDictionaries(super.context, this.name, this.description) {
    addRoot();
    if (name == 'install') {
      argParser.addOption('id', help: 'Dictionary id from proof dictionaries.');
    }
  }
  @override
  final String name;
  @override
  final String description;

  @override
  Future<void> execute() async {
    if (argResults!.rest.isNotEmpty) {
      usageException('Unexpected positional argument.');
    }
    final store = installer;
    final installing = name == 'install';
    final rows = <Map<String, Object>>[];
    for (final item in installing ? [bundle] : hunspell.hunspellCatalog) {
      final files = installing
          ? await store.install(item)
          : await store.installed(item);
      rows.add({
        'id': item.id,
        'name': item.displayName,
        'languages': item.languages.toList(),
        'license': item.license,
        'repository': item.repository,
        'revision': item.revision,
        'bytes': item.totalBytes,
        'installed': files != null,
        if (files != null) 'directory': File(files.dicPath).parent.path,
      });
      if (!asJson) {
        context.out.writeln(
          '${item.id}\t${item.displayName}\t${files == null ? "missing" : "verified"}\t${item.license}',
        );
      }
    }
    if (asJson) {
      context.json({'dictionaries': rows});
    }
  }
}

final class _ProofCheck extends _ProofCommand {
  _ProofCheck(super.context) {
    addRoot();
    argParser
      ..addOption(
        'engine',
        allowed: ['harper', 'hunspell'],
        help: 'Select a local proofing provider.',
      )
      ..addOption(
        'language',
        abbr: 'l',
        help: 'Language tag, e.g. en-US or ar.',
      )
      ..addOption('library', help: 'Trusted native provider library path.')
      ..addOption('id', help: 'Required for Hunspell. See proof dictionaries.')
      ..addFlag(
        'document',
        negatable: false,
        help: 'Extract text from an Office document or PDF.',
      );
  }
  @override
  final name = 'check';
  @override
  final description =
      'Check a UTF-8 file or stdin (-). Maximum 64 KiB and 32,768 code points.';
  @override
  String get invocation =>
      'crispoffice proof check --engine ENGINE --language TAG [--document] FILE|-';

  Future<office.OfficeProofingProvider> _provider(String engine) async {
    final path =
        option('library') ??
        Platform.environment['QUDS_${engine.toUpperCase()}_LIBRARY'];
    final library = path == null ? null : File(path).absolute.path;
    if (engine == 'harper') {
      if (option('id') != null || option('data-root') != null) {
        usageException('--id and --data-root apply only to Hunspell.');
      }
      return HarperProofingProvider(nativeLibraryPath: library);
    }
    final item = bundle;
    final files = await installer.installed(item);
    if (files == null) {
      throw CliException(
        'Run proof install --id ${item.id} with the same data root.',
      );
    }
    return hunspell.HunspellProofingProvider(
      bundle: item,
      dictionary: files,
      nativeLibraryPath: library,
    );
  }

  @override
  Future<void> execute() async {
    final engine = required('engine');
    final language = required('language');
    final file = onlyArgument;
    final document = argResults!.flag('document');
    if (document && file == '-') {
      usageException('--document requires a file path.');
    }
    final provider = await _provider(engine);
    try {
      if (!provider.supportsLanguage(language)) {
        throw CliException('$engine does not support $language.');
      }
      final text = await _readLinguisticInput(context, file, document);
      final result = await provider.check(
        office.OfficeProofingRequest(
          documentId: 'cli',
          blockId: 'text',
          revision: 1,
          text: text,
          language: language,
        ),
      );
      if (result.status != office.OfficeProofingStatus.success) {
        throw CliException(result.message ?? '$engine: ${result.status.name}');
      }
      if (asJson) {
        context.json({
          'provider': result.providerId,
          'language': language,
          'offsetUnit': 'utf16',
          'findings': [
            for (final f in result.findings)
              {
                'start': f.start,
                'end': f.end,
                'text': f.originalText,
                'rule': f.ruleId,
                'message': f.message,
                'category': f.category.name,
                'replacements': f.replacements,
              },
          ],
        });
      } else {
        context.out.writeln('${result.findings.length} findings');
        for (final f in result.findings) {
          context.out.writeln(
            '${f.start}-${f.end}\t${f.ruleId}\t${f.message}\t${f.replacements.join(", ")}',
          );
        }
      }
    } finally {
      await provider.dispose();
    }
  }
}

final class _ProofThesaurus extends _ProofCommand {
  _ProofThesaurus(super.context) {
    argParser
      ..addOption(
        'assets',
        help: 'Path to quds_office_editor/assets/thesaurus.',
      )
      ..addOption(
        'language',
        abbr: 'l',
        help: 'English or German language tag.',
      );
  }
  @override
  final name = 'thesaurus';
  @override
  final description =
      'Look up a word or phrase in the editor’s English or German packs.';
  @override
  String get invocation =>
      'crispoffice proof thesaurus --assets PATH --language TAG TERM';

  @override
  Future<void> execute() async {
    final root = Directory(required('assets')).absolute.path;
    final language = required('language');
    final text = onlyArgument.trim();
    if (text.isEmpty) {
      usageException('Supply a word or phrase.');
    }
    Future<Uint8List?> read(String path) async {
      final file = File(p.join(root, path));
      if (!p.isWithin(root, file.path) || !await file.exists()) {
        return null;
      }
      return file.readAsBytes();
    }

    final service = office.OfficeThesaurusService(
      manifestSha256: bundledThesaurusManifestSha256,
      loadAsset: (path) async {
        final bytes = await read(path);
        return bytes == null ? null : utf8.decode(bytes);
      },
      loadCompressedAsset: read,
    );
    final result = await service.lookup(
      office.OfficeThesaurusQuery(text: text, language: language),
    );
    if (result.status != office.OfficeThesaurusStatus.ready &&
        result.status != office.OfficeThesaurusStatus.noEntry) {
      throw CliException(result.message ?? 'Thesaurus: ${result.status.name}');
    }
    if (asJson) {
      context.json({
        'term': text,
        'language': language,
        'status': result.status.name,
        'pack': result.packIdentity,
        'attribution': result.pack?.attribution,
        'license': result.pack?.license,
        'senses': [
          for (final sense in result.senses)
            {
              'id': sense.id,
              'pos': sense.pos,
              'gloss': sense.gloss,
              'source': sense.source,
              'terms': [
                for (final term in sense.terms)
                  {'text': term.text, 'labels': term.labels, 'note': term.note},
              ],
            },
        ],
      });
    } else {
      if (result.senses.isEmpty) {
        context.out.writeln('No entry for $text.');
      }
      for (final sense in result.senses) {
        context.out.writeln(
          '${sense.pos ?? ""}\t${sense.gloss ?? ""}\t${sense.terms.map((t) => t.text).join(", ")}',
        );
      }
      if (result.pack != null) {
        context.out.writeln(result.pack!.attribution);
      }
    }
  }
}
