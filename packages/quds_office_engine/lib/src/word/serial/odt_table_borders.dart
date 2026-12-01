import '../model/wml_document.dart';
import '../model/word_table_double_border.dart';

/// One stroke shared by ODF and native Word cells.
///
/// Widths use Word's eighth-point precision. Restricting the range to the
/// ordinary line-border envelope avoids accepting a value that changes on a
/// subsequent DOCX save. ODF colors are explicit opaque RGB values.
final class OdtTableBorder {
  OdtTableBorder(
    double width,
    String color, {
    this.pattern = 'solid',
    this.doubleLine = WordTableDoubleBorder.equal,
  }) : width = _width(width),
       color = _color(color);

  final double width;
  final String color;
  final String pattern;
  final WordTableDoubleBorder doubleLine;

  static const _nativePatterns = {
    'solid': 'single',
    'double': 'double',
    'dotted': 'dotted',
    'dashed': 'dashed',
    'dash-dot': 'dotDash',
    'dash-dot-dot': 'dotDotDash',
  };
  static final _odfPatterns = {
    for (final entry in _nativePatterns.entries) entry.value: entry.key,
  };

  static bool supportsPattern(String name) => _nativePatterns.containsKey(name);
  static String fromNativePattern(String name) => _odfPatterns[name] ?? 'solid';

  String get nativePattern =>
      pattern == 'double' ? doubleLine.nativeStyle : _nativePatterns[pattern]!;

  static const edges = [
    WmlCellEdge.top,
    WmlCellEdge.right,
    WmlCellEdge.bottom,
    WmlCellEdge.left,
  ];

  /// A native continuation has exterior sides. Only the last continuation
  /// contributes to the visible bottom edge of the merge.
  static bool canOverrideCoveredEdge(
    WmlCellEdge edge, {
    required bool terminal,
  }) =>
      edge == WmlCellEdge.left ||
      edge == WmlCellEdge.right ||
      (edge == WmlCellEdge.bottom && terminal);

  WmlCellBorder get native =>
      WmlCellBorder(style: nativePattern, color: color, width: width);

  static double _width(double value) {
    if (!value.isFinite ||
        value < 0.25 ||
        value > 12 ||
        (value * 8 - (value * 8).round()).abs() > 0.000001) {
      throw UnsupportedError(
        'Editable ODT table borders need widths from 0.25 to 12 points in '
        'exact eighth-point steps.',
      );
    }
    return (value * 8).round() / 8;
  }

  static String _color(String value) {
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(value)) {
      throw UnsupportedError('Editable ODT table borders need opaque RGB.');
    }
    return value.toUpperCase();
  }

  String get odf {
    var total = width;
    if (pattern == 'double') {
      final ink = doubleLine.components(width);
      total = ink.inner + ink.gap + ink.outer;
    }
    return '${total.toStringAsFixed(3)}pt $pattern #$color';
  }

  String? get odfLineWidths {
    if (pattern != 'double') return null;
    final ink = doubleLine.components(width);
    return [
      ink.inner,
      ink.gap,
      ink.outer,
    ].map((part) => '${part.toStringAsFixed(6)}pt').join(' ');
  }

  @override
  bool operator ==(Object other) =>
      other is OdtTableBorder &&
      width == other.width &&
      color == other.color &&
      pattern == other.pattern &&
      doubleLine == other.doubleLine;

  @override
  int get hashCode => Object.hash(width, color, pattern, doubleLine);
}
