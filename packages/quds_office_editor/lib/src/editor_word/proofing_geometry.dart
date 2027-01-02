import 'package:flutter/services.dart';
import 'package:quds_office_engine/quds_office_engine.dart';

/// Maps source findings to painted text while excluding generated note labels
/// and field values. Ordinary shaped lines use source coordinates directly.
abstract final class WordProofingGeometry {
  /// The place in the painted text that is nearest to [source].
  static int displayOffset(LaidOutLine line, int source) {
    final offsets = line.proofingOffsets;
    if (offsets == null) return source;
    var (best, distance) = (0, 1 << 30);
    for (final (index, offset) in offsets.indexed) {
      if (offset == null || (offset - source).abs() >= distance) continue;
      (best, distance) = (index, (offset - source).abs());
    }
    return best;
  }

  /// The place in the source that is nearest to [display].
  static int? sourceOffset(LaidOutLine line, int display) {
    final offsets = line.proofingOffsets;
    if (offsets == null) return display;
    for (var away = 0; away < offsets.length; away++) {
      for (final index in [display - away, display + away]) {
        if (index < 0 || index >= offsets.length) continue;
        if (offsets[index] case final source?) return source;
      }
    }
    return null;
  }

  static List<TextRange> displayRanges(LaidOutLine line, int start, int end) {
    final offsets = line.proofingOffsets;
    if (offsets == null) return [TextRange(start: start, end: end)];
    if (start == end) {
      final index = offsets.indexOf(start);
      return index < 0 ? [] : [TextRange(start: index, end: index)];
    }
    final result = <TextRange>[];
    int? from;
    final length = (line.overlayText?.length ?? offsets.length - 1).clamp(
      0,
      offsets.length - 1,
    );
    for (var i = 0; i < length; i++) {
      final source = offsets[i];
      if (source != null && source >= start && source < end) {
        from ??= i;
      } else if (from != null) {
        result.add(TextRange(start: from, end: i));
        from = null;
      }
    }
    if (from != null) result.add(TextRange(start: from, end: length));
    return result;
  }
}
