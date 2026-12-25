import 'package:crisp_diacritics/crisp_diacritics.dart';
import 'package:crisp_marker/crisp_marker.dart' show MarkerModel;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

/// A change of the marks or letters of a text.
sealed class StudioScriptChange {
  const StudioScriptChange();
}

/// Adds points, accents or vowel signs by rules.
final class StudioAddMarks extends StudioScriptChange {
  const StudioAddMarks(
    this.script, {
    this.amount = Amount.full,
    this.options = const {},
  });
  final MarkedScript script;
  final Amount amount;
  final Set<MarkOption> options;
}

/// Adds points or vowel signs with a language model, which the user may have
/// to download first.
final class StudioAddMarksByModel extends StudioScriptChange {
  const StudioAddMarksByModel(this.model);
  final MarkerModel model;
}

/// Takes marks away.
final class StudioRemoveMarks extends StudioScriptChange {
  const StudioRemoveMarks(this.kinds);
  final Set<MarkKind> kinds;
}

/// Reads Beta Code as Greek.
final class StudioBetaCodeToGreek extends StudioScriptChange {
  const StudioBetaCodeToGreek();
}

/// Reads Latin letters as Arabic.
final class StudioLatinToArabic extends StudioScriptChange {
  const StudioLatinToArabic();
}

typedef StudioScriptJob = ({
  StudioScriptChange change,
  Uint8List? rules,
  List<String> texts,
  List<({int start, int end})> ranges,
});

/// Works out what a [StudioScriptChange] does to texts, on this device.
final class StudioScriptMarks {
  const StudioScriptMarks._();

  static const _assets = 'packages/crisp_diacritics/assets';

  static Future<Uint8List> _load(String file) async {
    // Large and used once: not kept by the bundle.
    final data = await rootBundle.load('$_assets/$file');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  /// The words that Arabic in Latin letters is looked up in.
  static Future<LatinToArabic> loadArabic() async =>
      compute(LatinToArabic.read, await _load('arabic_words.xz'));

  /// The changes for each of [texts], within its range of [ranges]. The rest of
  /// a text tells how to read the part.
  static Future<List<List<OfficeTextChange>>> changes(
    StudioScriptChange change,
    List<String> texts,
    List<({int start, int end})> ranges,
  ) async {
    final file = switch (change) {
      StudioAddMarks(:final script) => '${script.name}.cdr',
      StudioLatinToArabic() => 'arabic_words.xz',
      _ => null,
    };
    return compute(work, (
      change: change,
      rules: file == null ? null : await _load(file),
      texts: texts,
      ranges: ranges,
    ));
  }

  @visibleForTesting
  static List<List<OfficeTextChange>> work(StudioScriptJob job) {
    final List<TextChange> Function(String text, int start, int end) read =
        switch (job.change) {
          StudioAddMarks(:final amount, :final options) => () {
            final rules = Diacritizer.read(job.rules!);
            return (String text, int start, int end) => rules.changes(
              text,
              start: start,
              end: end,
              amount: amount,
              options: options,
            );
          }(),
          StudioAddMarksByModel() => throw UnsupportedError(
            'The work of StudioMarkerModels',
          ),
          StudioRemoveMarks(:final kinds) => (text, start, end) => [
            for (final change in removalOf(text, kinds))
              if (change.start >= start && change.end <= end) change,
          ],
          StudioBetaCodeToGreek() => (text, start, end) => betaCodeChanges(
            text,
            start: start,
            end: end,
          ),
          StudioLatinToArabic() => () {
            final words = LatinToArabic.read(job.rules!);
            return (String text, int start, int end) =>
                words.changes(text, start: start, end: end);
          }(),
        };
    return [
      for (final (index, text) in job.texts.indexed)
        [
          for (final change in read(
            text,
            job.ranges[index].start,
            job.ranges[index].end,
          ))
            (start: change.start, end: change.end, text: change.text),
        ],
    ];
  }
}
