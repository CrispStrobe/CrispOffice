import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_engine.dart';

/// Normalizes OCR table line endings and removes one terminal record marker.
String normalizeOcrTableTsv(String tsv) {
  final clean = tsv
      .replaceFirst(RegExp(r'^\uFEFF'), '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  return clean.endsWith('\n') ? clean.substring(0, clean.length - 1) : clean;
}

final _invalidXmlCharacters = RegExp(
  r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]',
);

/// Exports one OCR table. Merge coordinates are inclusive, zero-based TSV
/// positions. The first reading-order column becomes column A in either
/// sheet direction.
Uint8List buildOcrTableXlsx(
  String tsv, {
  Iterable<({int r1, int c1, int r2, int c2})> merges = const [],
  bool rightToLeft = false,
}) {
  final rows = normalizeOcrTableTsv(tsv)
      .replaceAll(_invalidXmlCharacters, '\uFFFD')
      .split('\n')
      .map((line) => line.split('\t'))
      .toList();
  final workbook = XlsxWorkbookBuilder();
  final sheet = workbook.addSheet('OCR Table')..rightToLeft = rightToLeft;
  final occupied = <(int, int)>{};
  final covered = <(int, int)>{};

  for (final merge in merges) {
    final (:r1, :c1, :r2, :c2) = merge;
    if (r1 < 0 ||
        c1 < 0 ||
        r2 < r1 ||
        c2 < c1 ||
        r2 >= rows.length ||
        (r1 == r2 && c1 == c2) ||
        rows.getRange(r1, r2 + 1).any((row) => c2 >= row.length)) {
      continue;
    }

    final slots = [
      for (var row = r1; row <= r2; row++)
        for (var column = c1; column <= c2; column++) (row, column),
    ];
    // Applying a malformed range could hide recognized text in Excel.
    if (slots.any(occupied.contains) ||
        slots.skip(1).any((slot) => rows[slot.$1][slot.$2].isNotEmpty)) {
      continue;
    }
    sheet.merge(r1, c1, r2, c2);
    occupied.addAll(slots);
    covered.addAll(slots.skip(1));
  }

  var columns = 0;
  for (final (row, values) in rows.indexed) {
    // Shared strings preserve formula-looking text and leading zeros.
    sheet.addRow([
      for (final (column, value) in values.indexed)
        covered.contains((row, column)) ? null : value,
    ]);
    if (values.length > columns) columns = values.length;
  }
  sheet.fitColumnWidths(fromRow: 0, toRow: rows.length - 1, colCount: columns);
  return workbook.build();
}
