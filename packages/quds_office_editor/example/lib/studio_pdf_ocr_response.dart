import 'dart:convert';

import 'package:quds_office_editor/quds_office_editor.dart'
    show PdfOcrLine, PdfOcrWordRange;

import 'studio_ocr_model.dart';

/// Decodes native OCR output while keeping valid text, lines and tables
/// independently, even if an individual region has incomplete coordinates.
StudioPdfOcrPage decodeStudioPdfOcrPage(String response) {
  final decoded = jsonDecode(response);
  if (decoded is! Map<String, dynamic> || decoded['text'] is! String) {
    throw const FormatException('Invalid PDF OCR page');
  }
  final tables = <String>[];
  final layouts = <StudioPdfOcrTableLayout?>[];
  final rawLayouts = decoded['tableLayouts'];
  if (decoded['tables'] case final List<Object?> rawTables) {
    for (final (index, table) in rawTables.indexed) {
      if (table is! String || table.trim().isEmpty) continue;
      tables.add(table);
      layouts.add(
        rawLayouts is List && index < rawLayouts.length
            ? _decodeLayout(rawLayouts[index])
            : null,
      );
    }
  }
  return (
    text: decoded['text'] as String,
    lines: decodeStudioPdfOcrLines(decoded['lines']),
    tables: tables,
    tableLayouts: layouts,
  );
}

List<PdfOcrLine> decodeStudioPdfOcrLines(Object? payload) => [
  if (payload case final List<Object?> items)
    for (final raw in items) ?_decodeLine(raw),
];

PdfOcrLine? _decodeLine(Object? raw) {
  if (raw is! Map) return null;
  if (raw
      case {
        'text': final String text,
        'x': final num x,
        'y': final num y,
        'dx': final num dx,
        'dy': final num dy,
        'height': final num height,
      }
      when text.trim().isNotEmpty &&
          height > 0 &&
          (dx != 0 || dy != 0) &&
          [x, y, dx, dy, height].every((value) => value.isFinite)) {
    return (
      text: text,
      x: x.toDouble(),
      y: y.toDouble(),
      dx: dx.toDouble(),
      dy: dy.toDouble(),
      height: height.toDouble(),
      words: _decodeWords(raw['words']),
    );
  }
  return null;
}

List<PdfOcrWordRange>? _decodeWords(Object? raw) {
  if (raw is! List || raw.isEmpty) return null;
  final words = <PdfOcrWordRange>[];
  for (final item in raw) {
    if (item case {
      'start': final num start,
      'end': final num end,
    } when start >= 0 && end <= 1 && start < end) {
      words.add((start: start.toDouble(), end: end.toDouble()));
    } else {
      return null;
    }
  }
  return words;
}

StudioPdfOcrTableLayout? _decodeLayout(Object? raw) {
  if (raw case {
    'merges': final List<Object?> merges,
    'rightToLeft': final bool rtl,
  }) {
    return (
      rightToLeft: rtl,
      merges: [
        for (final merge in merges)
          if (merge case {
            'r1': final int r1,
            'c1': final int c1,
            'r2': final int r2,
            'c2': final int c2,
          })
            (r1: r1, c1: c1, r2: r2, c2: c2),
      ],
    );
  }
  return null;
}
