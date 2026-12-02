import 'dart:math' as math;
import 'dart:typed_data';

import 'pdf_canvas.dart';
import 'pdf_document.dart';
import 'pdf_image.dart';
import 'pdf_save_options.dart';

/// Writes an image-only PDF/A-2b page from decoded sRGB pixels.
abstract final class PdfImageArchive {
  /// [rgba] contains straight (unpremultiplied) 8-bit RGBA samples in row order.
  /// Transparency is composited on white. The page uses 150 dpi when its
  /// aspect ratio and the PDF/A page-boundary limits allow it.
  static Uint8List write({
    required int width,
    required int height,
    required Uint8List rgba,
    String title = 'Scan',
  }) {
    final pixels = width * height;
    if (width <= 0 ||
        height <= 0 ||
        pixels > PdfImageCodec.maxPixels ||
        rgba.length != pixels * 4) {
      throw const FormatException('Invalid archival image dimensions or data');
    }
    final minimumScale = 3 / math.min(width, height);
    final maximumScale = 14400 / math.max(width, height);
    if (minimumScale > maximumScale) {
      throw const FormatException(
        'Image aspect ratio exceeds PDF/A page limits',
      );
    }
    final scale = (72 / 150).clamp(minimumScale, maximumScale);
    final pageWidth = width * scale;
    final pageHeight = height * scale;

    final rgb = Uint8List(pixels * 3);
    for (var source = 0, target = 0; source < rgba.length; source += 4) {
      final alpha = rgba[source + 3];
      for (var channel = 0; channel < 3; channel++) {
        final value = rgba[source + channel];
        rgb[target++] = alpha == 255
            ? value
            : 255 - ((255 - value) * alpha + 127) ~/ 255;
      }
    }

    final canvas = PdfCanvas(pageWidth, pageHeight)
      ..drawImage('Im0', 0, 0, pageWidth, pageHeight);
    final safeTitle = title.replaceAll(
      RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]'),
      '',
    );
    final document = PdfDocument(title: safeTitle)
      ..addPage(
        PdfPage(
          width: pageWidth,
          height: pageHeight,
          content: canvas.toStream(),
          images: [
            PdfEmbeddedImage(
              name: 'Im0',
              width: width,
              height: height,
              bytes: rgb,
            ),
          ],
        ),
      );
    return document.save(options: const PdfSaveOptions(pdfA: true));
  }
}
