import 'dart:math' as math;
import 'dart:typed_data';

import 'pdf_canvas.dart';
import 'pdf_document.dart';
import 'pdf_image.dart';
import 'pdf_save_options.dart';

/// One losslessly compressed page prepared for [PdfImageArchive].
final class PdfImageArchivePage {
  const PdfImageArchivePage._(this._page);

  final PdfPage _page;
}

/// Writes an image-only PDF/A-2b document from decoded sRGB pixels.
abstract final class PdfImageArchive {
  /// Writes a single scan as a PDF/A-2b document.
  static Uint8List write({
    required int width,
    required int height,
    required Uint8List rgba,
    String title = 'Scan',
  }) => writePages([
    encodePage(width: width, height: height, rgba: rgba),
  ], title: title);

  /// [rgba] contains straight (unpremultiplied) 8-bit RGBA samples in row order.
  /// Transparency is composited on white. The page uses 150 dpi when its
  /// aspect ratio and the PDF/A page-boundary limits allow it.
  static PdfImageArchivePage encodePage({
    required int width,
    required int height,
    required Uint8List rgba,
    ({double width, double height})? pageSize,
  }) {
    if (width <= 0 ||
        height <= 0 ||
        width > 65535 ||
        height > 65535 ||
        width > PdfImageCodec.maxPixels ~/ height ||
        rgba.length != width * height * 4) {
      throw const FormatException('Invalid archival image dimensions or data');
    }
    final pixels = width * height;
    final minimumScale = 3 / math.min(width, height);
    final maximumScale = 14400 / math.max(width, height);
    if (minimumScale > maximumScale) {
      throw const FormatException(
        'Image aspect ratio exceeds PDF/A page limits',
      );
    }
    final scale = (72 / 150).clamp(minimumScale, maximumScale);
    final pageWidth = pageSize?.width ?? width * scale;
    final pageHeight = pageSize?.height ?? height * scale;
    if (!pageWidth.isFinite ||
        !pageHeight.isFinite ||
        pageWidth < 3 ||
        pageHeight < 3 ||
        pageWidth > 14400 ||
        pageHeight > 14400) {
      throw const FormatException(
        'Archive page dimensions are outside PDF/A limits',
      );
    }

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
    return PdfImageArchivePage._(
      PdfPage(
        width: pageWidth,
        height: pageHeight,
        content: canvas.toStream(),
        images: [
          PdfEmbeddedImage.flateRgb(
            name: 'Im0',
            width: width,
            height: height,
            rgb: rgb,
          ),
        ],
      ),
    );
  }

  /// Assembles encoded pages in the supplied order.
  static Uint8List writePages(
    Iterable<PdfImageArchivePage> pages, {
    String title = 'Scan',
  }) {
    final safeTitle = title.replaceAll(
      RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]'),
      '',
    );
    final document = PdfDocument(title: safeTitle);
    for (final page in pages) {
      document.addPage(page._page);
    }
    if (document.pages.isEmpty) {
      throw const FormatException('Archive requires at least one image');
    }
    return document.save(options: const PdfSaveOptions(pdfA: true));
  }
}
