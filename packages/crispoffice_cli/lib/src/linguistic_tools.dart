import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:isolate';

import 'package:crisp_diacritics/crisp_diacritics.dart';
import 'package:path/path.dart' as p;
import 'package:quds_arabic_morph/installer_io.dart';
import 'package:quds_arabic_morph/quds_arabic_morph.dart';
import 'package:quds_language_id/quds_language_id.dart';
import 'package:quds_office_engine/quds_office_engine.dart'
    show ParagraphLanguageDetector, arabicContextSentences;
import 'package:quds_proofing_spacy/quds_proofing_spacy_install.dart';

/// Open only a previously installed package, or the user's explicit pinned
/// development setup. The installer verifies the complete package tree.
Future<Map<String, Object?>> analyze(
  String text,
  String code,
  Directory root, {
  required bool entities,
}) async {
  final language = SpacyLanguage.values.firstWhere((l) => l.code == code);
  final env = Platform.environment;
  final installer = SpacyPackageInstaller(
    root: Directory(p.join(root.path, 'spacy')),
  );
  String? library = env['QUDS_SPACY_LIBRARY'];
  String? digest = env['QUDS_SPACY_LIBRARY_SHA256'];
  String? bundle = env['QUDS_SPACY_BUNDLE'];
  if (library == null && digest == null && bundle == null) {
    final platform = switch (Abi.current()) {
      Abi.linuxX64 => SpacyPlatform.linuxX64,
      Abi.linuxArm64 => SpacyPlatform.linuxArm64,
      Abi.macosArm64 => SpacyPlatform.macosArm64,
      Abi.macosX64 => SpacyPlatform.macosX64,
      Abi.windowsX64 => SpacyPlatform.windowsX64,
      Abi.windowsArm64 => SpacyPlatform.windowsArm64,
      _ => null,
    };
    final german = language == SpacyLanguage.german;
    final runtime = platform == null
        ? null
        : german
        ? spacyPlatformStatus(platform).package
        : spacyRuntimePackage(platform);
    if (runtime == null) {
      throw StateError(
        'No downloadable spaCy runtime for this platform. Configure a verified developer bundle.',
      );
    }
    final installed = german
        ? await installer.installed(runtime)
        : await installer.installedLanguage(
            spacyLanguageDownload(language)!,
            runtime,
          );
    library = installed?.libraryPath;
    digest = installed?.librarySha256;
    bundle = installed?.bundleDirectory;
  }
  if (library == null || digest == null || bundle == null) {
    throw StateError(
      'Missing verified spaCy package. Install it in Analysis setup or configure all three QUDS_SPACY values.',
    );
  }
  final ner = entities ? spacyNerDownload : null;
  final nerPath = ner == null ? null : await installer.installedNer(ner);
  if (entities && nerPath == null) {
    throw StateError('Install German named entities in Analysis setup first.');
  }
  final worker = await startSpacyWorker(
    bundle: language.bundle,
    backendFactory: SpacyNativeBackendFactory(
      bundleDirectory: bundle,
      libraryPath: library,
      librarySha256: digest,
      nerPath: nerPath,
      nerSha256: ner?.sha256,
    ),
  );
  try {
    final result = await worker.analyze(
      LinguisticAnalysisRequest(
        text: text,
        locale: language.defaultLocale,
        documentId: 'cli',
        blockId: 'input',
        revision: 0,
      ),
    );
    if (result.status != LinguisticAnalysisStatus.success) {
      throw StateError(result.message ?? result.status.name);
    }
    return {'language': code, ...result.toJson()};
  } finally {
    await worker.dispose();
  }
}

Future<Map<String, Object?>> morphology(
  String text,
  Directory root, {
  required bool rank,
}) async {
  final installer = MorphInstaller(root);
  final database = await installer.installed(camelMorphMsaProofingBin);
  if (database == null) {
    throw StateError(
      'Install the Camel Morph MSA database in CrispOffice first.',
    );
  }
  final model = rank ? await installer.installed(camelMorphMsaDisambig) : null;
  if (rank && model == null) {
    throw StateError('Install the Arabic context model before using --rank.');
  }
  final analyzer = CamelArabicMorphology(
    database: database,
    disambiguator: model,
    nativeLibraryPath: Platform.environment['QUDS_ARABIC_MORPH_LIBRARY'],
  );
  try {
    await analyzer.load();
    if (!analyzer.isAvailable || (rank && !analyzer.canDisambiguate)) {
      throw StateError(
        'Cannot load Arabic morphology. Check the installed bundles and QUDS_ARABIC_MORPH_LIBRARY.',
      );
    }
    final sentences = arabicContextSentences(text);
    final words = [
      for (final sentence in sentences)
        [for (final token in sentence) token.text],
    ];
    final readings = rank ? await analyzer.disambiguate(words) : null;
    if (readings != null && readings.length != sentences.length) {
      throw StateError('Arabic context analysis failed.');
    }
    final all = rank
        ? null
        : await analyzer.analyzeWords(words.expand((s) => s));
    return {
      'language': 'ar',
      'offsetUnit': 'utf16',
      'ranked': rank,
      'tokens': [
        for (final (s, sentence) in sentences.indexed)
          for (final (i, token) in sentence.indexed)
            {
              'sentence': s,
              'text': token.text,
              'start': token.start,
              'end': token.end,
              if (readings == null)
                'analyses': all![token.text]
              else ...{
                'analyses': readings[s][i].analyses,
                'scores': readings[s][i].scores,
                'ranks': readings[s][i].ranks,
              },
            },
      ],
    };
  } finally {
    await analyzer.dispose();
  }
}

Future<Map<String, Object?>> detect(String text, String? modelPath) async {
  final resolved = modelPath != null
      ? null
      : await Isolate.resolvePackageUri(
          Uri.parse('package:quds_language_id/quds_language_id.dart'),
        );
  final file = modelPath != null
      ? File(modelPath)
      : resolved == null
      ? null
      : File.fromUri(resolved.resolve('../assets/${Cld3Model.file}'));
  if (file == null ||
      !file.existsSync() ||
      file.lengthSync() != Cld3Model.bytes) {
    throw StateError('Supply the bundled cld3-f16.gguf with --model.');
  }
  final model = await file.readAsBytes();
  if (!Cld3Model.verify(model)) throw StateError('CLD3 model digest mismatch.');
  final id = Cld3LanguageIdentifier(
    model: model,
    nativeLibraryPath: Platform.environment['QUDS_LANGUAGE_ID_LIBRARY'],
  );
  try {
    await id.load();
    if (!id.isAvailable) {
      throw StateError('Cannot load CLD3. Check QUDS_LANGUAGE_ID_LIBRARY.');
    }
    final result = await ParagraphLanguageDetector(id).detect(text);
    if (!id.isAvailable) throw StateError('CLD3 detection failed.');
    return {
      'offsetUnit': 'utf16',
      'segments': [
        for (final s in result.segments)
          {
            'start': s.start,
            'end': s.end,
            'script': s.script.name,
            'language': s.language,
          },
      ],
    };
  } finally {
    await id.dispose();
  }
}

const options = {
  'known-only': MarkOption.knownWordsOnly,
  'bare-name': MarkOption.divineNameBare,
  'dots-only': MarkOption.dageshAndShinOnly,
  'mishnah': MarkOption.mishnah,
  'bare-words': MarkOption.bareWordsOnly,
  'no-grave': MarkOption.acuteForGrave,
};

Future<String> convert(
  String text,
  String action,
  String? assets,
  Set<String> flags,
) async {
  if (action == 'beta') return betaCodeToGreek(text);
  if (action == 'to-beta') return greekToBetaCode(text);
  if (flags.contains('strip')) {
    return withoutMarks(text, switch (action) {
      'hebrew' => {MarkKind.hebrewPoints, MarkKind.hebrewAccents},
      'greek' => {
        MarkKind.greekAccents,
        MarkKind.greekBreathings,
        MarkKind.greekOther,
      },
      'arabic' => {MarkKind.arabicVowels, MarkKind.arabicRecitation},
      _ => throw StateError('Unsupported mark removal.'),
    });
  }
  final name = action == 'arabizi' ? 'arabic_words.xz' : '$action.cdr';
  final uri = assets == null
      ? await Isolate.resolvePackageUri(
          Uri.parse('package:crisp_diacritics/assets/$name'),
        )
      : File(p.join(assets, name)).uri;
  if (uri == null) {
    throw StateError(
      'Specify the crisp_diacritics assets directory with --assets.',
    );
  }
  final bytes = await File.fromUri(uri).readAsBytes();
  if (action == 'arabizi') return LatinToArabic.read(bytes).convert(text);
  return Diacritizer.read(bytes).convert(
    text,
    amount: flags.contains('reduced') ? Amount.reduced : Amount.full,
    options: {
      for (final flag in flags)
        if (options.containsKey(flag)) options[flag]!,
    },
  );
}
