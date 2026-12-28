import 'dart:math' as math;
import 'dart:typed_data';

import '../../opc/zip/deflate_codec.dart';
import '../../visual/drawingml_visual_io.dart';
import '../../visual/office_emf_bitmap.dart';
import '../../visual/office_visual.dart';
import '../model/sml_workbook.dart';
import 'biff_formula.dart';

/// A part of an old Office drawing, which can have others within it.
typedef _Part = ({int id, int instance, Uint8List data});

/// Where a chart lies on its sheet, and which of the objects it is there.
typedef BiffChartPlace = ({
  int object,
  int at,
  int col,
  int row,
  double x,
  double y,
  double width,
  double height,
  SmlDrawingMarker? end,
  String? moves,
});

/// The pictures of a BIFF8 file. Drawings of other kinds are left out.
class BiffDrawings {
  /// [group] is the data of all MSODRAWINGGROUP records.
  BiffDrawings(Uint8List group) {
    for (final part in _parts(group)) {
      if (part.id != 0xF000) continue;
      for (final store in _parts(part.data).where((e) => e.id == 0xF001)) {
        for (final entry in _parts(store.data)) {
          _stored.add(_entry(entry));
        }
      }
    }
  }

  static const _maxPictures = 2000;
  static const _maxPictureBytes = 16 * 1024 * 1024;

  final List<_Part?> _stored = [];
  final Map<int, Uint8List?> _pictures = {};
  int _inflated = 0;

  /// Puts the pictures of [drawing], which is the data of all MSODRAWING
  /// records of [sheet], on the sheet, and tells where its [charts] are, which
  /// are the numbers of their objects.
  List<BiffChartPlace> read(
    Uint8List drawing,
    SmlWorksheet sheet, {
    Set<int> charts = const {},
  }) {
    _objects = 0;
    _charts = charts;
    final places = _places = [];
    for (final part in _parts(drawing)) {
      if (part.id != 0xF002) continue;
      for (final group in _parts(part.data)) {
        if (group.id == 0xF003) _group(group.data, sheet, null, 0);
      }
    }
    return places;
  }

  int _objects = 0;
  Set<int> _charts = const {};
  List<BiffChartPlace> _places = [];

  void _group(
    Uint8List data,
    SmlWorksheet sheet,
    ({math.Rectangle<double> space, math.Rectangle<double> place})? outer,
    int depth,
  ) {
    if (depth > 16) return;
    var inner = outer;
    for (final (index, part) in _parts(data).indexed) {
      if (sheet.drawings.length >= _maxPictures) return;
      if (part.id == 0xF003) {
        _group(part.data, sheet, inner, depth + 1);
      } else if (part.id == 0xF004) {
        final shape = _Shape(part.data);
        if (shape.hasObject) shape.object = _objects++;
        final place = switch (shape.child) {
          final child? when outer != null => _within(child, outer),
          _ => shape.placeOn(sheet),
        };
        if (index == 0) {
          // The first shape of a group is the group itself.
          final space = shape.space;
          if (space != null && place != null) {
            inner = (space: space, place: place);
          }
          continue;
        }
        if (inner != null && shape.child != null) {
          _add(shape, sheet, _within(shape.child!, inner));
        } else {
          _add(shape, sheet, place, markers: true);
        }
      }
    }
  }

  static math.Rectangle<double>? _within(
    math.Rectangle<double> child,
    ({math.Rectangle<double> space, math.Rectangle<double> place}) group,
  ) {
    final (:space, :place) = group;
    if (space.width <= 0 || space.height <= 0) return null;
    final (x, y) = (place.width / space.width, place.height / space.height);
    return math.Rectangle(
      place.left + (child.left - space.left) * x,
      place.top + (child.top - space.top) * y,
      child.width * x,
      child.height * y,
    );
  }

  void _add(
    _Shape shape,
    SmlWorksheet sheet,
    math.Rectangle<double>? place, {
    bool markers = false,
  }) {
    if (place == null || place.width <= 0 || place.height <= 0) return;
    final (left, top) = (math.max(0.0, place.left), math.max(0.0, place.top));
    final (col, row) = (sheet.columnAt(left), sheet.rowAt(top));
    if (_charts.contains(shape.object)) {
      _places.add((
        object: shape.object,
        at: sheet.drawings.length,
        col: col,
        row: row,
        x: left - sheet.columnLeft(col),
        y: top - sheet.rowTop(row),
        width: place.width * 0.75,
        height: place.height * 0.75,
        end: markers ? shape.endOn(sheet) : null,
        moves: markers ? shape.moves : null,
      ));
      return;
    }
    final bytes = _picture(shape.picture);
    if (bytes == null) return;
    double crop(int property) =>
        ((shape.numbers[property] ?? 0).toSigned(32) / 65536).clamp(0, 0.99);
    sheet.drawings.add(
      SmlDrawing(
        visual: OfficeVisual(
          kind: OfficeVisualKind.picture,
          title: shape.name.isEmpty ? 'Picture' : shape.name,
          imageBytes: bytes,
          width: place.width * 0.75,
          height: place.height * 0.75,
          picture: PictureAdjust(
            cropTop: crop(0x0100),
            cropBottom: crop(0x0101),
            cropLeft: crop(0x0102),
            cropRight: crop(0x0103),
            altDescription: shape.description,
          ),
        ),
        col: col,
        row: row,
        offsetX: left - sheet.columnLeft(col),
        offsetY: top - sheet.rowTop(row),
        importedEndMarker: markers ? shape.endOn(sheet) : null,
        twoCellEditAs: markers ? shape.moves : null,
      ),
    );
  }

  static _Part? _entry(_Part part) {
    if (part.id != 0xF007) return part;
    // The kinds for Windows and the Mac, a checksum, the size, how often it is
    // used, and the length of a name before the picture itself.
    if (part.data.length < 36) return null;
    final start = 36 + part.data[33];
    if (start > part.data.length) return null;
    return _parts(Uint8List.sublistView(part.data, start)).firstOrNull;
  }

  /// The picture with this number, which starts at one.
  Uint8List? _picture(int number) {
    if (number < 1 || number > _stored.length) return null;
    return _pictures.putIfAbsent(number, () {
      final part = _stored[number - 1];
      if (part == null) return null;
      // One checksum of 16 bytes or two, which the instance tells apart.
      final sums = switch (part.id) {
        0xF01D || 0xF02A => part.instance == 0x46B || part.instance == 0x6E3,
        0xF01E => part.instance == 0x6E1,
        0xF01A => part.instance == 0x3D5,
        _ => null,
      };
      if (sums == null) return null;
      var start = sums ? 32 : 16;
      final data = part.data;
      if (part.id != 0xF01A) {
        start++; // the tag
        if (data.length <= start) return null;
        final bytes = Uint8List.fromList(Uint8List.sublistView(data, start));
        final png = bytes.length > 8 && bytes[0] == 0x89 && bytes[1] == 0x50;
        final jpeg = bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8;
        return png || jpeg ? bytes : null;
      }
      if (data.length < start + 36) return null;
      final size = ByteData.sublistView(data).getUint32(start, Endian.little);
      final packed = data[start + 32] == 0;
      start += 34;
      if (size > _maxPictureBytes ||
          (_inflated += size) > 4 * _maxPictureBytes) {
        return null;
      }
      final bytes = packed
          ? RawDeflate.inflate(
              // After the two bytes that say how it is packed.
              Uint8List.sublistView(data, start + 2),
              maxOutputBytes: size,
            )
          : Uint8List.fromList(Uint8List.sublistView(data, start));
      return OfficeEmfBitmap.hasSignature(bytes) ? bytes : null;
    });
  }

  static Iterable<_Part> _parts(Uint8List data) sync* {
    final view = ByteData.sublistView(data);
    var pos = 0;
    while (pos + 8 <= data.length) {
      final head = view.getUint16(pos, Endian.little);
      final id = view.getUint16(pos + 2, Endian.little);
      final length = view.getUint32(pos + 4, Endian.little);
      pos += 8;
      final end = math.min(pos + length, data.length);
      yield (
        id: id,
        instance: head >> 4,
        data: Uint8List.sublistView(data, pos, end),
      );
      pos = end;
    }
  }
}

/// A shape with where it is and which picture it shows.
class _Shape {
  _Shape(Uint8List data) {
    for (final part in BiffDrawings._parts(data)) {
      final bytes = BiffBytes(part.data);
      math.Rectangle<double> rectangle() {
        final [left, top, right, bottom] = [
          for (var i = 0; i < 4; i++) bytes.u32().toSigned(32).toDouble(),
        ];
        return math.Rectangle(left, top, right - left, bottom - top);
      }

      switch (part.id) {
        case 0xF009 when bytes.remaining >= 16:
          space = rectangle();
        case 0xF00F when bytes.remaining >= 16:
          child = rectangle();
        case 0xF010 when bytes.remaining >= 18:
          _anchor = [for (var i = 0; i < 9; i++) bytes.u16()];
        case 0xF011:
          hasObject = true;
        case 0xF00B when bytes.remaining >= part.instance * 6:
          _properties(bytes, part.instance);
      }
    }
  }

  /// The numbers that the shapes of a group count in.
  math.Rectangle<double>? space;

  /// The place within a group.
  math.Rectangle<double>? child;

  /// Whether an OBJ record belongs to this shape, and which one.
  bool hasObject = false;
  int object = -1;

  List<int>? _anchor;
  final Map<int, int> numbers = {};
  String name = '';
  String description = '';

  int get picture => numbers[0x0104] ?? 0;

  /// What happens to the picture when its cells change.
  String? get moves => switch (_anchor?.first) {
    0 => 'twoCell',
    2 => 'oneCell',
    3 => 'absolute',
    _ => null,
  };

  void _properties(BiffBytes bytes, int count) {
    // Those with a text have only its length here, and the text after all.
    final long = <(int, int)>[];
    for (var i = 0; i < count; i++) {
      final id = bytes.u16();
      final value = bytes.u32();
      if (id & 0x8000 != 0) {
        long.add((id & 0x3FFF, value));
      } else {
        numbers[id & 0x3FFF] = value;
      }
    }
    for (final (id, length) in long) {
      if (length > bytes.remaining) return;
      final data = BiffBytes(bytes.take(length));
      if (id != 0x0380 && id != 0x0381) continue;
      final text = String.fromCharCodes([
        for (var i = 0; i < length ~/ 2; i++) data.u16(),
      ]).replaceAll('\u0000', '');
      if (id == 0x0380) name = text;
      if (id == 0x0381) description = text;
    }
  }

  static double _x(SmlWorksheet sheet, int col, int part) =>
      sheet.columnLeft(col) +
      (sheet.columnLeft(col + 1) - sheet.columnLeft(col)) *
          math.min(part, 1024) /
          1024;

  static double _y(SmlWorksheet sheet, int row, int part) {
    final offsets = sheet.rowOffsets();
    final top = offsets.offset(row);
    return top + (offsets.offset(row + 1) - top) * math.min(part, 256) / 256;
  }

  math.Rectangle<double>? placeOn(SmlWorksheet sheet) {
    final anchor = _anchor;
    if (anchor == null) return null;
    final [_, left, dx, top, dy, right, dx2, bottom, dy2] = anchor;
    final (x, y) = (_x(sheet, left, dx), _y(sheet, top, dy));
    return math.Rectangle(
      x,
      y,
      _x(sheet, right, dx2) - x,
      _y(sheet, bottom, dy2) - y,
    );
  }

  SmlDrawingMarker? endOn(SmlWorksheet sheet) {
    final anchor = _anchor;
    if (anchor == null) return null;
    final [_, _, _, _, _, col, dx, row, dy] = anchor;
    return (
      col: col,
      row: row,
      colEmu: DrawingmlVisualIo.pixelsToEmu(
        _x(sheet, col, dx) - sheet.columnLeft(col),
      ),
      rowEmu: DrawingmlVisualIo.pixelsToEmu(
        _y(sheet, row, dy) - sheet.rowTop(row),
      ),
    );
  }
}
