import 'dart:math';
import 'dart:typed_data';

import 'package:crisp_diacritics/crisp_diacritics.dart' show TextChange, compose;
// Not public there.
// ignore: implementation_imports
import 'package:crisp_diacritics/src/unicode.dart' show combiningClass;

import 'gguf.dart';
import 'kernel.dart';
import 'layers.dart';

/// Adds vowel points to Hebrew or vowel signs to Arabic with a model for
/// CrispEmbed. The letters stay as they are, and so do marks that are there. The format and the rules are those of `docs/diacritizer-format.md`
/// there, and the results are the same.
class Marker {
  Marker(GgufFile file) {
    Object value(String key) =>
        file.values['diacritizer.$key'] ?? (throw FormatException('The model lacks "$key"'));
    int number(String key) => file.values['diacritizer.$key'] as int? ?? 0;
    List<int> list(String key) => (file.values['diacritizer.$key'] as List? ?? const []).cast();
    if (file.values['general.architecture'] != 'diacritizer' || value('version') != 1) {
      throw const FormatException('This model is not of the kind "diacritizer"');
    }
    _window = number('window');
    _overlap = number('overlap');
    _unknown = number('unknown_id');
    _skip = list('char.skip').toSet();
    _spaces = list('char.spaces').toSet();
    _ids = Map.fromIterables(list('char.codepoints'), list('char.ids'));
    _net = _Net(file, lstm: value('rnn.kind') == 'lstm', sum: value('rnn.merge') == 'sum');
    var at = 0;
    for (final name in (value('heads') as List).cast<String>()) {
      final labels = [for (final l in value('head.$name.labels') as List) '$l'.runes.toList()];
      _heads.add(_Head(labels, list('head.$name.letters').toSet(), at));
      at += labels.length;
    }
    final all = [for (final h in _heads) ...h.ownMarks];
    _known = all.toSet();
    for (final h in _heads) {
      h.ownMarks.removeWhere((m) => all.where((a) => a == m).length > 1);
    }
  }

  factory Marker.read(Uint8List bytes) => Marker(GgufFile(bytes));

  late final int _window, _overlap, _unknown;
  late final Set<int> _skip, _spaces, _known;
  late final Map<int, int> _ids;
  late final _Net _net;
  final _heads = <_Head>[];

  /// How many letters are computed at once. More at a time is faster, up to a point.
  static const _batch = 2048;

  /// The changes that add marks to [text], from [start] to [end]. The rest of
  /// the text tells how to read the part.
  List<TextChange> changes(String text, {int start = 0, int? end}) =>
      steps([text], ranges: [(start: start, end: end ?? text.length)]).last!.single;

  /// For each of [texts] the changes that add marks within its range, with the
  /// last step. The others give null, so that a page can stay responsive.
  Iterable<List<List<TextChange>>?> steps(
    List<String> texts, {
    List<({int start, int end})>? ranges,
  }) sync* {
    final out = List.filled(texts.length, const <TextChange>[]);
    var work = <_Work>[], size = 0;
    Iterable<Null> run() sync* {
      final parts = [for (final w in work) ...w.parts]
        ..sort((a, b) => (b.end - b.start) - (a.end - a.start));
      for (var i = 0; i < parts.length;) {
        final some = <_Part>[];
        for (var n = 0; i < parts.length && (some.isEmpty || n < _batch); i++) {
          some.add(parts[i]);
          n += parts[i].end - parts[i].start;
        }
        final scores = _net([for (final p in some) p.ids]);
        var at = 0;
        for (final p in some) {
          p.scores = Float32List.sublistView(scores, at, at += p.ids.length * _net.labels);
        }
        yield null;
      }
      for (final w in work) {
        out[w.number] = _changes(w);
      }
      work = [];
      size = 0;
    }

    for (final (i, text) in texts.indexed) {
      final range = ranges?[i] ?? (start: 0, end: text.length);
      final w = _Work(i, text.runes.toList(), range.start, range.end);
      if (_hasLetters(text, range)) _tokenise(w);
      if (w.tokens.isNotEmpty) {
        _divide(w);
        work.add(w);
        size += w.tokens.length;
      }
      if (size >= _batch * 4 || i + 1 == texts.length) {
        yield* run();
      }
    }
    yield out;
  }

  /// Other texts need no work.
  bool _hasLetters(String text, ({int start, int end}) range) => text
      .substring(range.start, range.end)
      .codeUnits
      .any((c) => _heads.any((h) => h.letters.contains(c)));

  /// The characters that the model sees.
  void _tokenise(_Work w) {
    final text = w.text, out = w.tokens;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (_skip.contains(c)) {
        if (out.isEmpty) continue;
        final last = out.last;
        // A letter whose hamza or madda is a mark of its own. In canonical order,
        // vowels stand between the two.
        var joins = last.last == i;
        for (var k = last.first + 1; joins && k < i; k++) {
          final order = combiningClass(text[k]);
          joins = order != 0 && order < combiningClass(c);
        }
        if (joins) {
          final joined = compose(String.fromCharCodes([last.letter, c])).runes;
          if (joined.length == 1 && _ids.containsKey(joined.single)) {
            last.letter = joined.single;
            last.id = _ids[joined.single]!;
          }
        }
        last.last = i + 1;
        continue;
      }
      // A run of spaces is one space, and none stands at the ends.
      if (_spaces.contains(c)) {
        if (out.isEmpty) continue;
        if (_spaces.contains(out.last.letter)) {
          out.last
            ..last = i + 1
            ..closes |= _closing.contains(c);
          continue;
        }
      }
      out.add(_Token(_ids[c] ?? _unknown, c, i, closes: _closing.contains(c)));
    }
    while (out.isNotEmpty && _spaces.contains(out.last.letter)) {
      out.removeLast();
    }
  }

  /// Full stop, exclamation and question mark, end of the line, and the Arabic
  /// question mark, semicolon and full stop.
  static const _closing = {0x2E, 0x21, 0x3F, 0x0A, 0x61F, 0x61B, 0x6D4};

  /// Divides a text that is longer than the model can read at once.
  void _divide(_Work w) {
    final tokens = w.tokens, n = tokens.length;
    void part(int start, int end, int from, int to) =>
        w.parts.add(_Part(start, end, from, to, [for (var i = start; i < end; i++) tokens[i].id]));
    if (n <= _window) return part(0, n, 0, n);
    if (_overlap == 0) {
      // Cut after a sentence, else after a word.
      for (var begin = 0; begin < n;) {
        var end = min(n, begin + _window);
        if (end < n) {
          var sentence = 0, word = 0;
          for (var i = begin; i < end; i++) {
            if (tokens[i].closes) sentence = i + 1;
            if (_spaces.contains(tokens[i].letter)) word = i + 1;
          }
          if (sentence + word > 0) end = sentence > 0 ? sentence : word;
        }
        part(begin, end, begin, end);
        begin = end;
      }
      return;
    }
    // Overlapping windows, the last one flush with the end. Each character is
    // taken from the window where it is nearest to the middle.
    final starts = [for (var s = 0; s + _window < n; s += _window - _overlap) s, n - _window];
    var done = 0;
    for (final (i, start) in starts.indexed) {
      final end = i + 1 < starts.length ? (starts[i + 1] + start + _window) ~/ 2 : n;
      part(start, start + _window, done, end);
      done = end;
    }
  }

  /// Two Hebrew points have a second form for some words: holam haser for vav and
  /// qamats qatan. For a model that has only the common form they are the same.
  int _readAs(int mark) => _known.contains(mark)
      ? mark
      : switch (mark) {
          0x5BA => 0x5B9,
          0x5C7 => 0x5B8,
          _ => mark,
        };

  List<TextChange> _changes(_Work w) {
    final text = w.text, out = <TextChange>[];
    // Documents count in UTF-16.
    var rune = 0, unit = 0;
    int place(int to) {
      for (; rune < to; rune++) {
        unit += text[rune] > 0xFFFF ? 2 : 1;
      }
      return unit;
    }

    for (final part in w.parts) {
      for (var t = part.from; t < part.to; t++) {
        final token = w.tokens[t], added = _added(w, part, t);
        if (added.isEmpty) continue;
        // Canonical order, without moving the marks that are there.
        final sorted = [for (final (i, m) in added.indexed) (combiningClass(m), i, m)]
          ..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
        final cluster = [text[token.first]];
        var next = 0, last = token.first + 1;
        for (; last < token.last && next < sorted.length; last++) {
          final order = combiningClass(text[last]);
          if (order == 0) break;
          while (next < sorted.length && sorted[next].$1 < order) {
            cluster.add(sorted[next++].$3);
          }
          cluster.add(text[last]);
        }
        for (; next < sorted.length; next++) {
          cluster.add(sorted[next].$3);
        }
        final from = place(token.first), to = place(last);
        if (from >= w.start && to <= w.end) {
          out.add(TextChange(from, to, String.fromCharCodes(cluster)));
        }
      }
    }
    return out;
  }

  /// The marks that the letter of token [t] lacks.
  List<int> _added(_Work w, _Part part, int t) {
    final token = w.tokens[t], added = <int>[];
    final heads = [
      for (final h in _heads)
        if (h.letters.contains(token.letter)) h,
    ];
    if (heads.isEmpty) return added;
    final present = [for (var i = token.first + 1; i < token.last; i++) _readAs(w.text[i])];
    // Rafe says that a letter has no dagesh.
    final noDagesh = present.contains(0x5BF) && !present.contains(0x5BC);
    for (final h in heads) {
      final at = (t - part.start) * _net.labels + h.offset, scores = part.scores;
      var best = -1;
      for (final (l, marks) in h.labels.indexed) {
        final fits =
            !(noDagesh && marks.contains(0x5BC)) &&
            present.every((m) => !h.ownMarks.contains(m) || marks.contains(m));
        if (fits && (best < 0 || scores[at + l] > scores[at + best])) best = l;
      }
      // Marks that no label has together stay as they are.
      if (best < 0) continue;
      for (final m in h.labels[best]) {
        if (!present.contains(m) && !added.contains(m)) added.add(m);
      }
    }
    return added;
  }
}

/// A text to mark.
class _Work {
  _Work(this.number, this.text, this.start, this.end);

  final int number;

  /// What may change, in UTF-16.
  final int start, end;
  final List<int> text;
  final tokens = <_Token>[];
  final parts = <_Part>[];
}

/// A letter with what belongs to it, from [first] to [last] in the text.
class _Token {
  _Token(this.id, this.letter, this.first, {required this.closes}) : last = first + 1;

  int id;

  /// Composed, if it is not so in the text.
  int letter;
  final int first;
  int last;

  /// Whether a sentence ends here.
  bool closes;
}

/// What the model reads at once: the characters from [start] to [end]. Those
/// from [from] to [to] are taken from here.
class _Part {
  _Part(this.start, this.end, this.from, this.to, this.ids);

  final int start, end, from, to;
  final List<int> ids;
  late Float32List scores;
}

class _Head {
  _Head(this.labels, this.letters, this.offset)
    : ownMarks = {for (final marks in labels) ...marks} {
    if (labels.isEmpty || letters.isEmpty) {
      throw const FormatException('The model has no labels or letters');
    }
  }

  /// The marks of each label.
  final List<List<int>> labels;
  final Set<int> letters;

  /// Marks that no other head can give.
  final Set<int> ownMarks;

  /// Of its first score among those for a letter.
  final int offset;
}

/// Recurrent layers in both directions, perhaps attention, and the heads.
class _Net {
  _Net(this._file, {required this.lstm, required this.sum}) {
    final values = _file.values;
    _embed = _matrix('embed.weight');
    for (var i = 0; i < (values['diacritizer.rnn.layers'] as int); i++) {
      _layers.add([
        for (final d in ['fwd', 'bwd']) _direction('rnn.$i.$d'),
      ]);
    }
    residual = values['diacritizer.residual'] as bool? ?? false;
    _heads = values['diacritizer.attention_heads'] as int? ?? 0;
    for (var i = 0; i < (values['diacritizer.attention_layers'] as int? ?? 0); i++) {
      _attention.add((
        norm1: _norm('attn.$i.norm1')!,
        norm2: _norm('attn.$i.norm2')!,
        qkv: _linear('attn.$i.qkv')!,
        out: _linear('attn.$i.out')!,
        up: _linear('attn.$i.up')!,
        down: _linear('attn.$i.down')!,
        scale1: _matrix('attn.$i.scale1').toList(),
        scale2: _matrix('attn.$i.scale2').toList(),
      ));
    }
    _after = _norm('norm');
    _dense = _linear('dense');
    _up = _linear('ff.up');
    _down = _linear('ff.down');
    _last = _norm('head_norm');
    _out = [for (final name in values['diacritizer.heads'] as List) _linear('head.$name')!];
    labels = _out.fold(0, (n, h) => n + h.weight.rows);
  }

  final GgufFile _file;
  final bool lstm, sum;
  late final bool residual;
  late final int labels;
  final _kernel = Kernel();
  late final Matrix _embed;
  final _layers = <List<_Direction>>[];
  late final int _heads;
  final _attention =
      <
        ({
          LayerNorm norm1,
          LayerNorm norm2,
          Linear qkv,
          Linear out,
          Linear up,
          Linear down,
          Float32List scale1,
          Float32List scale2,
        })
      >[];
  late final LayerNorm? _after, _last;
  late final Linear? _dense, _up, _down;
  late final List<Linear> _out;

  Matrix _matrix(String name) =>
      _file.matrices[name] ?? (throw FormatException('The model lacks "$name"'));

  Linear? _linear(String name) {
    if (!_file.matrices.containsKey('$name.weight')) return null;
    final weight = _matrix('$name.weight');
    if (weight.columns % 4 != 0) throw const FormatException('Layers need a multiple of 4 numbers');
    return Linear(weight, _matrix('$name.bias').toList(), kernel: _kernel);
  }

  LayerNorm? _norm(String name) => _file.matrices.containsKey('$name.weight')
      ? LayerNorm(_matrix('$name.weight').toList(), _matrix('$name.bias').toList())
      : null;

  _Direction _direction(String name) {
    // A row for each hidden unit, with what it gives to all the gates.
    final back = _matrix('$name.wh'), hidden = back.rows, gates = back.columns;
    if (hidden % 4 != 0 || gates != (lstm ? 4 : 3) * hidden) {
      throw const FormatException('The recurrent layers have an unknown form');
    }
    final rows = (gates + 7) & ~7, tiles = Float32List(rows * hidden), row = Float32List(gates);
    for (var c = 0; c < hidden; c++) {
      back.read(c, row);
      for (var g = 0; g < gates; g++) {
        tiles[(g ~/ 8) * 8 * hidden + c * 8 + g % 8] = row[g];
      }
    }
    return _Direction(
      Linear(_matrix('$name.wx'), _matrix('$name.bx').toList(), kernel: _kernel),
      _kernel.tiles(tiles, rows, hidden),
      lstm ? null : _matrix('$name.bh').toList(),
      hidden,
      rows,
    );
  }

  /// The scores of all labels for each number of [texts], one text after the
  /// other. The longest come first.
  Float32List call(List<List<int>> texts) {
    final lengths = [for (final t in texts) t.length], width = _embed.columns;
    final n = lengths.fold(0, (a, b) => a + b);
    var x = Float32List(n * width), at = 0;
    for (final text in texts) {
      for (final id in text) {
        _embed.read(id, Float32List.sublistView(x, at, at += width));
      }
    }
    final embedded = x;
    for (final [forward, backward] in _layers) {
      final a = forward.scan(x, lengths, backwards: false);
      final b = backward.scan(x, lengths, backwards: true);
      if (sum) {
        for (var i = 0; i < a.length; i++) {
          a[i] += b[i];
        }
        x = a;
      } else {
        final h = forward.hidden;
        x = Float32List(2 * a.length);
        for (var t = 0; t < n; t++) {
          x
            ..setRange(2 * t * h, (2 * t + 1) * h, a, t * h)
            ..setRange((2 * t + 1) * h, (2 * t + 2) * h, b, t * h);
        }
      }
    }
    if (residual) _add(x, embedded, null);
    x = _after?.call(x, n) ?? x;
    if (_attention.isNotEmpty) x = _attend(x, lengths);
    x = _dense?.call(x, n) ?? x;
    if (_up case final up?) x = feed(_kernel, up, _down!, Activation.gelu, x, n);
    x = _last?.call(x, n) ?? x;
    final out = Float32List(n * labels);
    var column = 0;
    for (final head in _out) {
      final scores = head(x, n), wide = head.weight.rows;
      for (var t = 0; t < n; t++) {
        out.setRange(t * labels + column, t * labels + column + wide, scores, t * wide);
      }
      column += wide;
    }
    return out;
  }

  /// Each text only looks at itself.
  Float32List _attend(Float32List all, List<int> lengths) {
    final width = all.length ~/ lengths.fold(0, (a, b) => a + b), out = Float32List(all.length);
    var at = 0;
    for (final n in lengths) {
      final size = n * width;
      final x = Float32List(size)..setRange(0, size, all, at);
      for (final a in _attention) {
        final qkv = a.qkv(a.norm1(x, n), n);
        final [q, k, v] = [for (var i = 0; i < 3; i++) Float32List(size)];
        for (var t = 0; t < n; t++) {
          for (final (i, part) in [q, k, v].indexed) {
            part.setRange(t * width, (t + 1) * width, qkv, (3 * t + i) * width);
          }
        }
        _add(x, a.out(attend(_kernel, q, k, v, n, _heads), n), a.scale1);
        _add(x, feed(_kernel, a.up, a.down, Activation.gelu, a.norm2(x, n), n), a.scale2);
      }
      out.setRange(at, at += size, x);
    }
    return out;
  }

  /// Adds [y] to [x], each column times its [scale].
  static void _add(Float32List x, Float32List y, Float32List? scale) {
    if (scale != null) {
      for (var i = 0; i < x.length; i += scale.length) {
        for (var j = 0; j < scale.length; j++) {
          x[i + j] += y[i + j] * scale[j];
        }
      }
      return;
    }
    for (var i = 0; i < x.length; i++) {
      x[i] += y[i];
    }
  }
}

/// One direction of a recurrent layer.
class _Direction {
  _Direction(this._input, this._back, this._bias, this.hidden, this._gates);

  final Linear _input;

  /// From the last state to the gates.
  final Tiles _back;

  /// Only a GRU has one here, where the reset gate comes after it.
  final Float32List? _bias;
  final int hidden, _gates;

  /// Reads all texts at the same time. Those that are at their end drop out, so
  /// the longest come first.
  Float32List scan(Float32List x, List<int> lengths, {required bool backwards}) {
    final n = lengths.fold(0, (a, b) => a + b), h = hidden, wide = _input.weight.rows;
    final input = _input(x, n), out = Float32List(n * h), bias = _bias;
    final starts = <int>[];
    var sum = 0;
    for (final length in lengths) {
      starts.add(sum);
      sum += length;
    }
    final last = Float32List(lengths.length * h), cell = Float32List(last.length);
    final gates = Float32List(lengths.length * _gates);
    var active = lengths.length;
    for (var step = 0; step < lengths.first; step++) {
      while (lengths[active - 1] <= step) {
        active--;
      }
      final all = active == lengths.length;
      _back.multiply(
        all ? last : Float32List.sublistView(last, 0, active * h),
        active,
        all ? gates : Float32List.sublistView(gates, 0, active * _gates),
      );
      for (var k = 0; k < active; k++) {
        final t = starts[k] + (backwards ? lengths[k] - 1 - step : step);
        final from = t * wide, g = k * _gates, state = k * h, to = t * h;
        if (bias == null) {
          for (var i = 0; i < h; i++) {
            final j = g + i, l = from + i;
            final c = cell[state + i] =
                _sigmoid(gates[j + h] + input[l + h]) * cell[state + i] +
                _sigmoid(gates[j] + input[l]) * _tanh(gates[j + 2 * h] + input[l + 2 * h]);
            out[to + i] = last[state + i] =
                _sigmoid(gates[j + 3 * h] + input[l + 3 * h]) * _tanh(c);
          }
        } else {
          for (var i = 0; i < h; i++) {
            final j = g + i, l = from + i;
            final reset = _sigmoid(input[l] + gates[j] + bias[i]);
            final keep = _sigmoid(input[l + h] + gates[j + h] + bias[h + i]);
            final fresh = _tanh(input[l + 2 * h] + reset * (gates[j + 2 * h] + bias[2 * h + i]));
            out[to + i] = last[state + i] = (1 - keep) * fresh + keep * last[state + i];
          }
        }
      }
    }
    return out;
  }
}

@pragma('vm:prefer-inline')
double _sigmoid(double x) => 1 / (1 + exp(-x));

@pragma('vm:prefer-inline')
double _tanh(double x) => 2 / (1 + exp(-2 * x)) - 1;
