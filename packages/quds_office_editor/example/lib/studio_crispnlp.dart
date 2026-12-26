import 'dart:convert';

/// Only the five compact Q8 checkpoints in the published CrispEmbed scorecard.
enum CrispNlpModel {
  arabic(
    'ar',
    'Arabic',
    10084288,
    '6fcaee43103c73cae18729925a4cc54a1da41c30be8da830f411b4226d7fb737',
  ),
  greek(
    'grc',
    'Ancient Greek',
    5646752,
    'db4ed959f12ca22289a5bfe1a7404a2b47ddb38e39f76b8fbb33df490f07094f',
  ),
  hebrew(
    'he',
    'Hebrew',
    9336480,
    '2b4762f494addf495e0811684166f119d2d0f4504a9de3ea3be0af8d7637153d',
  ),
  persian(
    'fa',
    'Persian',
    9401376,
    'a5c14372cc9359b6b77c2ca6e39d14116e6142ce6084bdf81eccf024728fa16d',
  ),
  latin(
    'la',
    'Latin',
    6107584,
    '11e420f236ba67bc17ea78ade712dbe297ccd3e616f036293b76cbb592391e85',
  );

  const CrispNlpModel(this.code, this.label, this.bytes, this.sha256);
  final String code;
  final String label;
  final int bytes;
  final String sha256;

  String get filename => '${code}_v3_md-q8_0.gguf';
  static const revision = '87678f0c067aca28ae0e8730777e9a775290ea35';
  Uri get uri => Uri.https(
    'huggingface.co',
    '/cstr/CrispNLP-GGUF/resolve/$revision/$filename',
  );
}

typedef CrispNlpToken = ({
  String text,
  int start,
  int end,
  String pos,
  String dependency,
  int head,
  List<String> segments,
});

typedef CrispNlpResult = ({List<CrispNlpToken> tokens, List<String> entities});

/// Interpret half-open UTF-8 byte ranges exactly once. Never search the source
/// by token value, which is ambiguous for repeated words and combining marks.
CrispNlpResult decodeCrispNlp(String source, String json) {
  final Object? doc = jsonDecode(json);
  if (doc is! Map<String, Object?> || doc['text'] != source) {
    throw const FormatException('Analysis text mismatch');
  }
  final offsets = <int, int>{0: 0};
  var bytes = 0;
  var units = 0;
  for (final rune in source.runes) {
    bytes += rune < 0x80
        ? 1
        : rune < 0x800
        ? 2
        : rune < 0x10000
        ? 3
        : 4;
    units += rune < 0x10000 ? 1 : 2;
    offsets[bytes] = units;
  }
  (int, int) span(Map<String, Object?> item) {
    final a = item['start'];
    final b = item['end'];
    if (a is int &&
        b is int &&
        a < b &&
        offsets.containsKey(a) &&
        offsets.containsKey(b)) {
      return (offsets[a]!, offsets[b]!);
    }
    throw const FormatException('Invalid UTF-8 span');
  }

  final tokens = doc['tokens'];
  final entities = doc['entities'];
  if (tokens is! List<Object?> || entities is! List<Object?>) {
    throw const FormatException('Invalid analysis');
  }
  final result = <CrispNlpToken>[];
  var previous = 0;
  for (final raw in tokens) {
    if (raw is! Map<String, Object?>) {
      throw const FormatException('Invalid token');
    }
    final (start, end) = span(raw);
    final text = source.substring(start, end);
    final head = raw['head'];
    final pos = raw['pos'];
    final dep = raw['dep'];
    final parts = raw['segments'];
    if (start < previous ||
        text != raw['text'] ||
        head is! int ||
        head < 0 ||
        head >= tokens.length ||
        pos is! String ||
        pos.isEmpty ||
        dep is! String ||
        parts is! List<Object?> ||
        parts.any((p) => p is! String)) {
      throw const FormatException('Invalid token fields');
    }
    previous = end;
    result.add((
      text: text,
      start: start,
      end: end,
      pos: pos,
      dependency: dep,
      head: head,
      segments: parts.cast<String>(),
    ));
  }
  final names = <String>[];
  for (final raw in entities) {
    if (raw is! Map<String, Object?> || raw['label'] is! String) {
      throw const FormatException('Invalid entity');
    }
    final (start, end) = span(raw);
    names.add('${source.substring(start, end)} (${raw['label']})');
  }
  return (tokens: result, entities: names);
}

abstract interface class StudioCrispNlpHost {
  bool get available;
  bool installed(CrispNlpModel model);
  Future<void> install(CrispNlpModel model);
  Future<CrispNlpResult> analyze(CrispNlpModel model, String text);
  void close();
}
