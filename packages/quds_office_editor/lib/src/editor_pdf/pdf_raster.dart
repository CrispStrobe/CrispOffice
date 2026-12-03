import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:quds_office_engine/pdf_file.dart';

/// Decodes PDF image XObjects for [ui.Canvas] (JPEG, PNG, or raw RGB).
abstract final class PdfRaster {
  static const _maxImagePixels = 32 * 1024 * 1024;

  /// Invokes [onReady] when a viewer image decodes successfully.
  static void decode(PdfDrawImage op, void Function(ui.Image image) onReady) {
    unawaited(decodeAsync(op).then(onReady, onError: (Object _) {}));
  }

  /// Resolves an entire image before a print or other single-pass paint.
  static Future<ui.Image> decodeAsync(
    PdfDrawImage op, {
    int maxPixels = _maxImagePixels,
  }) async {
    if (op.placeholder || op.bytes.isEmpty) {
      throw const FormatException('PDF image is unavailable');
    }
    if (op.jpeg || _isPng(op.bytes)) {
      final image = await _decodeEncoded(op.bytes, maxPixels);
      final maskBytes = op.softMaskJpeg;
      if (!op.jpeg || maskBytes == null || maskBytes.isEmpty) return image;
      try {
        final mask = await _decodeEncoded(maskBytes, _maxImagePixels);
        try {
          return await _composeJpegSoftMask(image, mask);
        } finally {
          mask.dispose();
        }
      } finally {
        image.dispose();
      }
    }

    final width = op.pixelWidth;
    final height = op.pixelHeight;
    _checkDimensions(width, height, maxPixels);
    final count = width * height;
    if (op.bytes.length < count * (op.hasAlpha ? 4 : 3)) {
      throw const FormatException('Incomplete PDF image pixels');
    }
    if (op.hasAlpha) {
      final rgba = Uint8List.fromList(
        Uint8List.sublistView(op.bytes, 0, count * 4),
      );
      for (var i = 0; i < rgba.length; i += 4) {
        _premultiply(rgba, i, rgba[i + 3]);
      }
      return _decodeRaw(rgba, width, height);
    }
    final rgba = Uint8List(count * 4);
    for (var i = 0, source = 0; i < rgba.length; i += 4, source += 3) {
      rgba[i] = op.bytes[source];
      rgba[i + 1] = op.bytes[source + 1];
      rgba[i + 2] = op.bytes[source + 2];
      rgba[i + 3] = 255;
    }
    return _decodeRaw(rgba, width, height);
  }

  static void _checkDimensions(int width, int height, int maxPixels) {
    if (width <= 0 || height <= 0 || width > maxPixels ~/ height) {
      throw const FormatException('PDF image dimensions are out of range');
    }
  }

  static Future<ui.Image> _decodeEncoded(Uint8List bytes, int maxPixels) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        _checkDimensions(descriptor.width, descriptor.height, maxPixels);
        return await _decodeFrame(descriptor);
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  static Future<ui.Image> _decodeRaw(
    Uint8List rgba,
    int width,
    int height,
  ) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
    try {
      final descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: width,
        height: height,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      try {
        return await _decodeFrame(descriptor);
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  static Future<ui.Image> _decodeFrame(ui.ImageDescriptor descriptor) async {
    final codec = await descriptor.instantiateCodec();
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static Future<ui.Image> _composeJpegSoftMask(
    ui.Image color,
    ui.Image mask,
  ) async {
    final colorData = await color.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
    final maskData = await mask.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (colorData == null || maskData == null) {
      throw const FormatException('PDF image mask is unavailable');
    }
    final width = color.width;
    final height = color.height;
    final maskWidth = mask.width;
    final maskHeight = mask.height;
    final rgb = Uint8List.sublistView(colorData);
    final gray = Uint8List.sublistView(maskData);
    for (var y = 0; y < height; y++) {
      final maskY = y * maskHeight ~/ height;
      for (var x = 0; x < width; x++) {
        final maskX = x * maskWidth ~/ width;
        final offset = (y * width + x) * 4;
        final alpha = gray[(maskY * maskWidth + maskX) * 4];
        _premultiply(rgb, offset, alpha);
        rgb[offset + 3] = alpha;
      }
    }
    return _decodeRaw(rgb, width, height);
  }

  // PDF raster bytes use straight alpha. Flutter's raw codec expects
  // premultiplied samples, including the colors in fully transparent pixels.
  static void _premultiply(Uint8List rgba, int offset, int alpha) {
    if (alpha == 255) return;
    for (var c = offset; c < offset + 3; c++) {
      rgba[c] = (rgba[c] * alpha + 127) ~/ 255;
    }
  }

  static bool _isPng(Uint8List bytes) =>
      bytes.length >= 8 &&
      bytes[0] == 137 &&
      bytes[1] == 80 &&
      bytes[2] == 78 &&
      bytes[3] == 71;
}
