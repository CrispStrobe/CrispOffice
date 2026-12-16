part of 'cli.dart';

/// Ends a `doc` command with the exit code of its contract.
final class _DocExit implements Exception {
  const _DocExit(this.code);
  final int code;
}

/// A `doc` command: one call into the shared core, printed as one JSON
/// envelope with `--json`, or for people without it.
abstract class _DocCommand extends _Command {
  _DocCommand(super.context);

  /// The limits every reading command accepts.
  void addLimits() {
    argParser
      ..addOption('max-bytes', help: 'Lower the input size limit (bytes).')
      ..addOption('timeout-ms', help: 'Lower the time limit (milliseconds).');
  }

  Future<DocOutcome> execute();

  /// Prints [outcome] for people.
  void describe(DocOutcome outcome);

  DocLimits get limits => DocLimits.lowered(
    maxBytes: _integer('max-bytes'),
    timeoutMs: _integer('timeout-ms'),
    maxSteps: argParser.options.containsKey('max-steps')
        ? _integer('max-steps')
        : null,
  );

  int? _integer(String name) {
    if (!argParser.options.containsKey(name)) return null;
    final value = option(name);
    if (value == null) return null;
    final parsed = int.tryParse(value.trim());
    if (parsed == null) {
      throw DocException(DocErrorCode.usage, '--$name must be a number.');
    }
    return parsed;
  }

  /// The text of `--NAME FILE`, or stdin for `-`.
  Future<String> textOption(String name) async {
    final value = option(name);
    if (value == null || value.isEmpty) {
      throw DocException(DocErrorCode.usage, '--$name FILE or - is required.');
    }
    if (value == '-') return context.readStdin();
    return readTextFile(value);
  }

  /// The single positional input.
  String get input {
    final rest = argResults!.rest;
    if (rest.length != 1) {
      throw DocException(
        DocErrorCode.usage,
        'Expected exactly one input file, got ${rest.length}.',
      );
    }
    return rest.single;
  }

  @override
  Future<void> run() async {
    try {
      final outcome = await execute();
      if (asJson) {
        context.out.writeln(jsonEncode(outcome.envelope(name)));
      } else {
        describe(outcome);
        for (final warning in outcome.warnings) {
          context.errors.writeln('warning: ${warning.message}');
        }
      }
    } on DocException catch (error) {
      if (asJson) {
        context.out.writeln(jsonEncode(docFailure(name, error)));
      } else {
        context.errors.writeln('crispoffice doc $name: ${error.message}');
      }
      throw _DocExit(error.exitCode);
    }
  }
}

final class _DocVersion extends _DocCommand {
  _DocVersion(super.context);
  @override
  final name = 'version';
  @override
  final description = 'Show the document contract and engine version.';

  @override
  Future<DocOutcome> execute() async => docVersion();

  @override
  void describe(DocOutcome outcome) {
    final result = outcome.result;
    context.out
      ..writeln('Contract: ${result['contract']}')
      ..writeln('Version:  ${result['version']}')
      ..writeln('Engine:   ${result['engineVersion']}');
    if (result['gitHash'] case final String hash) {
      context.out.writeln('Commit:   $hash');
    }
  }
}

final class _DocInfo extends _DocCommand {
  _DocInfo(super.context) {
    addLimits();
  }
  @override
  final name = 'info';
  @override
  final description = 'Show what a document is and how much it holds.';
  @override
  String get invocation => 'crispoffice doc info IN';

  @override
  Future<DocOutcome> execute() => docInfo(input, limits: limits);

  @override
  void describe(DocOutcome outcome) {
    final result = outcome.result;
    final counts = result['counts']! as Map<String, Object?>;
    context.out
      ..writeln('Kind:       ${result['kind']} (by ${result['detectedBy']})')
      ..writeln('Size:       ${result['bytes']} bytes')
      ..writeln('Encrypted:  ${result['encrypted'] == true ? 'yes' : 'no'}')
      ..writeln(
        'Macros:     ${result['hasEmbeddedMacros'] == true ? 'stored (never run)' : 'none'}',
      );
    for (final entry in counts.entries) {
      if (entry.value != 0) {
        context.out.writeln(
          '${'${entry.key[0].toUpperCase()}${entry.key.substring(1)}:'.padRight(12)}${entry.value}',
        );
      }
    }
  }
}

final class _DocOrigin extends _DocCommand {
  _DocOrigin(super.context) {
    argParser.addFlag(
      'records',
      negatable: false,
      help: 'Include parsed AI-origin declarations without document text.',
    );
    addLimits();
  }
  @override
  final name = 'origin';
  @override
  final description =
      'Verify self-declared AI-origin records in DOCX, ODT or JSON bundles.';
  @override
  String get invocation => 'crispoffice doc origin IN [--records]';

  @override
  Future<DocOutcome> execute() => docAiOrigin(
    input,
    limits: limits,
    includeRecords: argResults!.flag('records'),
  );

  @override
  void describe(DocOutcome outcome) {
    final result = outcome.result;
    context.out
      ..writeln('AI-origin status: ${result['status']}')
      ..writeln(result['text']);
    if (result['records'] case final Map<String, Object?> records) {
      context.out.writeln(const JsonEncoder.withIndent('  ').convert(records));
    }
  }
}

final class _DocExtract extends _DocCommand {
  _DocExtract(super.context) {
    argParser
      ..addOption(
        'as',
        allowed: ['text', 'markdown', 'json'],
        defaultsTo: 'markdown',
        help: 'Output form.',
      )
      ..addOption('max-chars', help: 'Cut the text after this many characters.')
      ..addOption('sheets', help: 'Only these sheets, comma-separated.')
      ..addOption('range', help: 'Only this A1 range of each sheet.')
      ..addOption('slides', help: 'Only these slides, such as 1-5 or 2,4.')
      ..addOption(
        'include',
        help:
            'Extra content: notes,comments,headers,footnotes. '
            'Default: notes,footnotes.',
      );
    addLimits();
  }
  @override
  final name = 'extract';
  @override
  final description = 'Print the text of a document as markdown, text or JSON.';
  @override
  String get invocation => 'crispoffice doc extract IN [options]';

  @override
  Future<DocOutcome> execute() {
    final include = option('include');
    final slides = option('slides');
    final sheets = option('sheets');
    return docExtract(
      input,
      limits: limits,
      options: ExtractOptions(
        format: option('as') ?? 'markdown',
        maxChars: _integer('max-chars'),
        sheets: sheets?.split(',').where((s) => s.trim().isNotEmpty).toList(),
        range: option('range'),
        slides: slides == null ? null : _slideNumbers(slides),
        includes: include == null
            ? DocIncludes.standard
            : DocIncludes.parse(
                include.split(','),
                (bad) => throw DocException(
                  DocErrorCode.usage,
                  'Unknown --include value "$bad". '
                  'Use notes, comments, headers or footnotes.',
                ),
              ),
      ),
    );
  }

  @override
  void describe(DocOutcome outcome) {
    context.out.writeln(outcome.result['text']);
    if (outcome.result['truncated'] == true) {
      context.errors.writeln('(cut at --max-chars)');
    }
  }
}

/// `1-5`, `2,4` or `1-3,7`.
Set<int> _slideNumbers(String value) {
  final numbers = <int>{};
  for (final part in value.split(',')) {
    final clean = part.trim();
    if (clean.isEmpty) continue;
    final range = RegExp(r'^(\d+)\s*-\s*(\d+)$').firstMatch(clean);
    final single = int.tryParse(clean);
    if (range != null) {
      final from = int.parse(range[1]!);
      final to = int.parse(range[2]!);
      if (from < 1 || to < from || to - from > 10000) {
        throw DocException(DocErrorCode.usage, 'Invalid slide range "$clean".');
      }
      for (var n = from; n <= to; n++) {
        numbers.add(n);
      }
    } else if (single != null && single >= 1) {
      numbers.add(single);
    } else {
      throw DocException(DocErrorCode.usage, 'Invalid slide number "$clean".');
    }
  }
  if (numbers.isEmpty) {
    throw const DocException(DocErrorCode.usage, '--slides is empty.');
  }
  return numbers;
}

/// A command that writes `-o OUT`.
abstract class _DocWriteCommand extends _DocCommand {
  _DocWriteCommand(super.context) {
    argParser
      ..addOption('output', abbr: 'o', help: 'The new file to write.')
      ..addFlag('force', negatable: false, help: 'Replace OUT if it exists.');
  }

  String get output {
    final value = option('output');
    if (value == null || value.trim().isEmpty) {
      throw const DocException(DocErrorCode.usage, '-o OUT is required.');
    }
    return value;
  }

  bool get force => argResults!.flag('force');

  @override
  void describe(DocOutcome outcome) {
    final result = outcome.result;
    context.out.writeln('Wrote ${result['output']}');
    final limitations = result['limitations'];
    if (limitations is List && limitations.isNotEmpty) {
      context.out.writeln('Not kept: ${limitations.join(', ')}');
    }
  }
}

final class _DocInspect extends _DocCommand {
  _DocInspect(super.context) {
    argParser.addOption(
      'max-items',
      help: 'Keep at most this many items per list (default $docInspectItems).',
    );
    addLimits();
  }
  @override
  final name = 'inspect';
  @override
  final description =
      'Show the paragraphs, tables, sheets or shapes that operations address.';
  @override
  String get invocation => 'crispoffice doc inspect IN';

  @override
  Future<DocOutcome> execute() => docInspect(
    input,
    maxItems: _integer('max-items') ?? docInspectItems,
    limits: limits,
  );

  @override
  void describe(DocOutcome outcome) => context.out.writeln(
    const JsonEncoder.withIndent('  ').convert(outcome.result),
  );
}

final class _DocValidate extends _DocCommand {
  _DocValidate(super.context) {
    argParser
      ..addOption('plan', help: 'The plan as a JSON file, or - for stdin.')
      ..addOption('max-steps', help: 'Lower the step limit.');
    addLimits();
  }
  @override
  final name = 'validate';
  @override
  final description = 'Check a plan against a document without writing.';
  @override
  String get invocation => 'crispoffice doc validate IN --plan FILE|-';

  @override
  Future<DocOutcome> execute() async =>
      docValidate(input, plan: await textOption('plan'), limits: limits);

  @override
  void describe(DocOutcome outcome) => context.out.writeln(
    'The plan is valid: ${outcome.result['steps']} steps.',
  );
}

final class _DocApply extends _DocWriteCommand {
  _DocApply(super.context) {
    argParser
      ..addOption('plan', help: 'The plan as a JSON file, or - for stdin.')
      ..addOption(
        'expect-revision',
        help: 'Fail if the input no longer has this revision from inspect.',
      )
      ..addOption('max-steps', help: 'Lower the step limit.');
    addLimits();
  }
  @override
  final name = 'apply';
  @override
  final description = 'Run a plan and write the result to a new file.';
  @override
  String get invocation => 'crispoffice doc apply IN -o OUT --plan FILE|-';

  @override
  Future<DocOutcome> execute() async => docApply(
    input,
    output: output,
    plan: await textOption('plan'),
    expectRevision: option('expect-revision'),
    force: force,
    limits: limits,
  );
}

final class _DocConvert extends _DocWriteCommand {
  _DocConvert(super.context) {
    argParser.addMultiOption(
      'font',
      help: 'TrueType font for PDF output (default: system fonts).',
    );
    addLimits();
  }
  @override
  final name = 'convert';
  @override
  final description = 'Write a document in another format, named by OUT.';
  @override
  String get invocation => 'crispoffice doc convert IN -o OUT';

  @override
  Future<DocOutcome> execute() => docConvert(
    input,
    output: output,
    force: force,
    fontFiles: argResults!.multiOption('font'),
    limits: limits,
  );
}

final class _DocOperations extends _DocCommand {
  _DocOperations(super.context) {
    argParser
      ..addOption('format', allowed: ['docx', 'xlsx', 'pptx'])
      ..addFlag('names-only', negatable: false, help: 'Only the names.');
  }
  @override
  final name = 'operations';
  @override
  final description = 'List edit operations with a JSON Schema for each.';

  @override
  Future<DocOutcome> execute() async => docOperations(
    format: option('format'),
    namesOnly: argResults!.flag('names-only'),
  );

  @override
  void describe(DocOutcome outcome) {
    for (final MapEntry(key: format, value: operations)
        in outcome.result.entries) {
      context.out.writeln('$format:');
      if (operations is List) {
        for (final name in operations) {
          context.out.writeln('  $name');
        }
      } else if (operations is Map) {
        for (final MapEntry(key: name, value: entry) in operations.entries) {
          context.out.writeln(
            '  ${'$name'.padRight(28)}${(entry as Map)['description']}',
          );
        }
      }
    }
  }
}

/// `crispoffice mcp`: the document commands as an MCP stdio server.
final class _Mcp extends _Command {
  _Mcp(super.context) {
    argParser
      ..addOption('root', help: 'The workspace folder. Paths stay inside it.')
      ..addFlag(
        'write',
        negatable: false,
        help: 'Offer the tools that write new files.',
      )
      ..addOption('max-bytes', help: 'Lower the input size limit (bytes).')
      ..addOption('timeout-ms', help: 'Lower the time limit (milliseconds).')
      ..addMultiOption('font', help: 'TrueType font for PDF output.');
  }
  @override
  final name = 'mcp';
  @override
  final description =
      'Serve the document commands over MCP (stdio), below --root.';

  @override
  Future<void> run() async {
    final root = option('root');
    if (root == null || root.trim().isEmpty) {
      usageException('--root is required.');
    }
    int? number(String name) {
      final value = option(name);
      if (value == null) return null;
      return int.tryParse(value) ?? usageException('--$name must be a number.');
    }

    final DocMcpServer server;
    try {
      server = DocMcpServer(
        root: root,
        write: argResults!.flag('write'),
        limits: DocLimits.lowered(
          maxBytes: number('max-bytes'),
          timeoutMs: number('timeout-ms'),
        ),
        fontFiles: argResults!.multiOption('font'),
      );
    } on DocException catch (error) {
      usageException(error.message);
    }
    context.errors.writeln(
      'crispoffice mcp: serving ${server.root}'
      '${server.write ? ' (write)' : ' (read-only)'}',
    );
    await serveDocMcp(server);
  }
}

final class _DocCreate extends _DocWriteCommand {
  _DocCreate(super.context) {
    argParser
      ..addOption('from-markdown', help: 'Markdown file, or - (DOCX).')
      ..addOption(
        'from-rows',
        help: 'CSV or JSON [{sheet, rows}], or - (XLSX).',
      )
      ..addOption(
        'from-outline',
        help: 'JSON [{title, bullets, notes}], or - (PPTX).',
      )
      ..addOption('template', help: 'DOCX or DOTX whose styles to use.');
    addLimits();
  }
  @override
  final name = 'create';
  @override
  final description =
      'Create a DOCX, XLSX or PPTX from markdown, rows or an outline.';
  @override
  String get invocation =>
      'crispoffice doc create -o OUT --from-markdown|--from-rows|--from-outline FILE|-';

  @override
  Future<DocOutcome> execute() async {
    if (argResults!.rest.isNotEmpty) {
      throw const DocException(
        DocErrorCode.usage,
        'create takes no input file; use --from-markdown, --from-rows or '
        '--from-outline.',
      );
    }
    final given = [
      for (final source in DocCreateSource.values)
        if (option('from-${source.name}') != null) source,
    ];
    if (given.length != 1) {
      throw const DocException(
        DocErrorCode.usage,
        'Give exactly one of --from-markdown, --from-rows or --from-outline.',
      );
    }
    final kind = given.single;
    final value = option('from-${kind.name}')!;
    return docCreate(
      output: output,
      kind: kind,
      source: value == '-'
          ? await context.readStdin()
          : readTextFile(value, maxBytes: docCreateSourceLimit),
      template: option('template'),
      force: force,
      limits: limits,
    );
  }
}

final class _DocVba extends _DocWriteCommand {
  _DocVba(super.context) {
    argParser
      ..addOption('source', help: 'The VBA module (.bas), or - for stdin.')
      ..addOption('dialect', allowed: ['excel', 'word', 'powerpoint'])
      ..addOption('entry', defaultsTo: 'Main', help: 'The Sub to run.')
      ..addOption('max-steps', help: 'Lower the step limit.');
    addLimits();
  }
  @override
  final name = 'vba';
  @override
  final description =
      'Run VBA source on a copy of a document. Stored macros never run.';
  @override
  String get invocation => 'crispoffice doc vba IN -o OUT --source FILE|-';

  @override
  Future<DocOutcome> execute() async => docVba(
    input,
    output: output,
    source: await textOption('source'),
    dialect: option('dialect'),
    entry: option('entry') ?? 'Main',
    force: force,
    limits: limits,
  );
}

final class _DocFind extends _DocCommand {
  _DocFind(super.context) {
    argParser
      ..addOption(
        'find',
        abbr: 'f',
        help: 'The text, or a pattern with --regex.',
      )
      ..addFlag('regex', negatable: false)
      ..addFlag('match-case', negatable: false)
      ..addFlag('whole-word', negatable: false)
      ..addOption(
        'scope',
        allowed: ['body', 'notes', 'headers', 'comments', 'all'],
        defaultsTo: 'body',
      )
      ..addOption(
        'match',
        help: 'Formatting filter as JSON, e.g. \'{"bold": true}\'.',
      )
      ..addOption('limit', help: 'At most this many matches (default 200).');
    addLimits();
  }
  @override
  final name = 'find';
  @override
  final description =
      'Find text, optionally by formatting; without --find, list the formats in use.';
  @override
  String get invocation => 'crispoffice doc find IN [--find TEXT]';

  @override
  Future<DocOutcome> execute() {
    final raw = option('match');
    Map<String, Object?> match = const {};
    if (raw != null) {
      final Object? decoded;
      try {
        decoded = jsonDecode(raw);
      } on FormatException {
        throw const DocException(DocErrorCode.usage, '--match is not JSON.');
      }
      if (decoded is! Map) {
        throw const DocException(
          DocErrorCode.usage,
          '--match must be an object.',
        );
      }
      match = Map<String, Object?>.from(decoded);
    }
    return docFind(
      input,
      find: option('find'),
      regex: argResults!.flag('regex'),
      matchCase: argResults!.flag('match-case'),
      wholeWord: argResults!.flag('whole-word'),
      scope: option('scope') ?? 'body',
      match: match,
      limit: _integer('limit') ?? 200,
      limits: limits,
    );
  }

  @override
  void describe(DocOutcome outcome) {
    final result = outcome.result;
    final formats = result['formats'];
    if (formats is List) {
      for (final format in formats) {
        context.out.writeln(jsonEncode(format));
      }
      return;
    }
    for (final match in result['matches']! as List) {
      final m = match! as Map;
      final where = m.containsKey('cell')
          ? '${m['sheet']}!${m['cell']}'
          : [
              if (m['story'] != null) '${m['story']}',
              if (m['note'] != null) 'note ${m['note']}',
              if (m['section'] != null) 'section ${m['section']}',
              if (m['comment'] != null) 'comment ${m['comment']}',
              '¶${m['paragraph']}:${m['start']}-${m['end']}',
            ].join(' ');
      context.out.writeln('$where\t${m['context'] ?? m['value']}');
    }
    if (result['truncated'] == true) {
      context.errors.writeln('More matches were found; raise --limit.');
    }
  }
}

final class _DocDiff extends _DocCommand {
  _DocDiff(super.context) {
    addLimits();
  }
  @override
  final name = 'diff';
  @override
  final description = 'Compare the text of two documents.';
  @override
  String get invocation => 'crispoffice doc diff BEFORE AFTER';

  @override
  Future<DocOutcome> execute() {
    final rest = argResults!.rest;
    if (rest.length != 2) {
      throw const DocException(
        DocErrorCode.usage,
        'diff takes two files: BEFORE AFTER.',
      );
    }
    return docDiff(rest[0], rest[1], limits: limits);
  }

  @override
  void describe(DocOutcome outcome) =>
      context.out.write(outcome.result['diff']! as String);
}

final class _DocCheck extends _DocCommand {
  _DocCheck(super.context) {
    addLimits();
  }
  @override
  final name = 'check';
  @override
  final description =
      'Report problems to fix (placeholders, broken references, formula errors).';
  @override
  String get invocation => 'crispoffice doc check IN';

  @override
  Future<DocOutcome> execute() => docCheck(input, limits: limits);

  @override
  void describe(DocOutcome outcome) {
    final issues = outcome.result['issues']! as List;
    if (issues.isEmpty) context.out.writeln('No problems found.');
    for (final issue in issues) {
      final i = issue! as Map;
      context.out.writeln('${i['severity']}\t${i['code']}\t${i['message']}');
    }
  }
}
