import 'dart:typed_data';

import '../io/byte_source.dart';
import 'sfnt_parser.dart';

/// One PNG glyph and its lower-left bearing, in strike pixels.
typedef SbixGlyph = ({
  Uint8List png,
  int pixelsPerEm,
  int offsetX,
  int offsetY,
});

/// Reads raster glyphs on demand without loading an entire font collection.
class SbixBitmapFont {
  SbixBitmapFont._(
    this._source,
    this._cmap,
    this._glyphCount,
    this._strike,
    this._strikeEnd,
    this._pixelsPerEm,
  );

  final ByteSource _source;
  final CmapTable _cmap;
  final int _glyphCount;
  final int _strike;
  final int _strikeEnd;
  final int _pixelsPerEm;

  static const _ttc = 0x74746366;
  static const _maxBitmapDimension = 256;
  static const _maxBitmapBytes = 512 * 1024;

  static SbixBitmapFont? open(ByteSource source) {
    try {
      final header = _read(source, 0, 12);
      final isCollection = header.getUint32(0) == _ttc;
      if (isCollection && header.getUint32(8) == 0) return null;
      final face = isCollection ? _read(source, 12, 4).getUint32(0) : 0;
      final tables = _read(source, face, 12).getUint16(4);
      if (tables > 128) return null;
      final index = _read(source, face + 12, tables * 16);
      final ranges = <int, ({int offset, int size})>{};
      for (var entry = 0; entry < index.lengthInBytes; entry += 16) {
        final tag = index.getUint32(entry);
        final offset = index.getUint32(entry + 8);
        final size = index.getUint32(entry + 12);
        if (offset > source.length || size > source.length - offset) {
          return null;
        }
        ranges[tag] = (offset: offset, size: size);
      }
      final maxp = ranges[0x6d617870];
      final cmap = ranges[0x636d6170];
      final sbix = ranges[0x73626978];
      if (maxp == null ||
          maxp.size < 6 ||
          cmap == null ||
          cmap.size > 1024 * 1024 ||
          sbix == null ||
          sbix.size < 12) {
        return null;
      }
      final glyphCount = _read(source, maxp.offset + 4, 2).getUint16(0);
      final bitmapHeader = _read(source, sbix.offset, 8);
      final strikeCount = bitmapHeader.getUint32(4);
      final directorySize = 8 + strikeCount * 4;
      if (bitmapHeader.getUint16(0) != 1 ||
          strikeCount > 64 ||
          directorySize > sbix.size) {
        return null;
      }
      final directory = _read(source, sbix.offset + 8, strikeCount * 4);
      final minimumStrikeSize = 4 + (glyphCount + 1) * 4;
      var bestPpem = 0;
      var bestStart = 0;
      var bestEnd = 0;
      for (var i = 0; i < strikeCount; i++) {
        final start = directory.getUint32(i * 4);
        final end = i + 1 == strikeCount
            ? sbix.size
            : directory.getUint32((i + 1) * 4);
        if (start < directorySize ||
            end > sbix.size ||
            end - start < minimumStrikeSize) {
          return null;
        }
        final ppem = _read(source, sbix.offset + start, 2).getUint16(0);
        if (ppem <= _maxBitmapDimension && ppem > bestPpem) {
          bestPpem = ppem;
          bestStart = sbix.offset + start;
          bestEnd = sbix.offset + end;
        }
      }
      if (bestPpem == 0) return null;
      final map = CmapTable.parse(
        ByteCursor.view(source, cmap.offset, cmap.size),
        numGlyphs: glyphCount,
      );
      return SbixBitmapFont._(
        source,
        map,
        glyphCount,
        bestStart,
        bestEnd,
        bestPpem,
      );
    } on RangeError {
      return null;
    } on SfntException {
      return null;
    }
  }

  /// Returns an exact scalar glyph. Ligatures and variation sequences use
  /// shaping outside this reader.
  SbixGlyph? glyph(int codePoint) {
    var id = _cmap.glyphId(codePoint);
    int? offsetX;
    int? offsetY;
    try {
      for (var depth = 0; depth < 8 && id > 0 && id < _glyphCount; depth++) {
        final offsets = _read(_source, _strike + 4 + id * 4, 8);
        final start = offsets.getUint32(0);
        final end = offsets.getUint32(4);
        final size = end - start;
        if (start < 4 + (_glyphCount + 1) * 4 ||
            end > _strikeEnd - _strike ||
            size < 8 ||
            size > _maxBitmapBytes) {
          return null;
        }
        final data = _source.view(_strike + start, size);
        final record = ByteData.sublistView(data);
        offsetX ??= record.getInt16(0);
        offsetY ??= record.getInt16(2);
        final tag = record.getUint32(4);
        if (tag == 0x64757065 && size == 10) {
          id = record.getUint16(8);
          continue;
        }
        if (tag != 0x706e6720 || size < 32) return null;
        final width = record.getUint32(24);
        final height = record.getUint32(28);
        if (width < 1 ||
            width > _maxBitmapDimension ||
            height < 1 ||
            height > _maxBitmapDimension) {
          return null;
        }
        return (
          png: Uint8List.sublistView(data, 8),
          pixelsPerEm: _pixelsPerEm,
          offsetX: offsetX,
          offsetY: offsetY,
        );
      }
    } on RangeError {
      return null;
    }
    return null;
  }

  static ByteData _read(ByteSource source, int offset, int size) =>
      ByteData.sublistView(source.view(offset, size));
}
