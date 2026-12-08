import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

import 'studio_files.dart';
import 'studio_pdf_ocr_response.dart';

const _pdfArchiveChannel = MethodChannel('com.crispoffice/pdf_archive');

/// Renders a fixed snapshot and holds only the compressed pages between calls.
Future<Uint8List?> studioBuildPdfArchive({
  required Future<Uint8List> Function() readBytes,
  required int pageCount,
  required String title,
  required bool Function() shouldContinue,
  required void Function(int completed) onPage,
  List<int>? pageIndices,
  bool keepText = true,
  bool keepLinks = true,
  PdfDocInfo? properties,
}) async {
  if (pageCount <= 0 || pageCount > PdfFile.maxPageCount) {
    throw const FormatException('Archive page count is outside PDF limits');
  }
  if (pageIndices != null &&
      (pageIndices.isEmpty || pageIndices.length > pageCount)) {
    throw const FormatException('Archive page selection is invalid');
  }
  final selection = pageIndices == null
      ? List<int>.generate(pageCount, (index) => index)
      : List<int>.of(pageIndices);
  final outputPages = <int, int>{
    for (final (output, source) in selection.indexed) source: output,
  };
  if (outputPages.length != selection.length ||
      outputPages.keys.any((page) => page < 0 || page >= pageCount)) {
    throw const FormatException('Archive page selection is invalid');
  }
  if (!shouldContinue()) return null;
  final snapshot = await readBytes();
  if (!shouldContinue()) return null;
  _checkInputSize(snapshot.length);
  final staging = await Directory.systemTemp.createTemp('office-pdf-archive-');
  try {
    if (!Platform.isWindows && (await staging.stat()).mode & 0x3f != 0) {
      throw const FileSystemException('Archive staging is not private');
    }
    final source = File.fromUri(staging.uri.resolve('source.pdf'));
    if (!shouldContinue()) return null;
    await source.writeAsBytes(snapshot);
    final pages = _ArchivePages();
    final text = <int, List<PdfOcrLine>>{};
    for (final (outputIndex, sourceIndex) in selection.indexed) {
      if (!shouldContinue()) return null;
      final page = await _pdfArchiveChannel
          .invokeMapMethod<String, Object?>('renderPage', {
            'path': source.path,
            'pageIndex': sourceIndex,
            'dpi': 150.0,
            'includeText': keepText,
            'includeLinks': keepLinks,
          });
      if (!shouldContinue()) return null;
      if (page case {
        'png': final Uint8List png,
        'width': final num width,
        'height': final num height,
        'pageCount': final int count,
      } when count == pageCount) {
        if (!PdfImageArchive.supportsPageSize(width, height)) {
          throw const FormatException(
            'Archive page dimensions are outside PDF/A limits',
          );
        }
        final encoded = await _encodePage(
          png,
          pageSize: (width: width.toDouble(), height: height.toDouble()),
          label: switch (page['label']) {
            final String label => label,
            _ => null,
          },
          links: keepLinks
              ? _decodeArchiveLinks(page['links'], outputPages)
              : const [],
        );
        if (!shouldContinue()) return null;
        pages.add(encoded);
        if (keepText) {
          final lines = decodeStudioPdfOcrLines(page['textLines']);
          if (lines.isNotEmpty) text[outputIndex] = lines;
        }
      } else {
        throw const FormatException('Unexpected archive page result');
      }
      if (!shouldContinue()) return null;
      onPage(outputIndex + 1);
    }
    if (!shouldContinue()) return null;
    final outlines = keepLinks
        ? _decodeArchiveOutline(
            await _pdfArchiveChannel.invokeMethod<Object?>('readOutline', {
              'path': source.path,
            }),
            outputPages,
          )
        : const <PdfOutlineItem>[];
    if (!shouldContinue()) return null;
    final input = (
      pages: pages.items,
      title: title,
      outlines: outlines,
      properties: properties,
    );
    final Uint8List archive;
    if (text.isEmpty) {
      archive = await compute(_writeArchive, input);
    } else {
      await StudioFiles.installBundledAssets();
      if (!shouldContinue()) return null;
      final font = StudioFiles.bundledFont('LiberationSans-Regular.ttf');
      if (font == null) {
        throw StateError('The archive text font is unavailable');
      }
      archive = await compute(_writeSearchableArchive, (
        input: input,
        text: text,
        font: font,
      ));
    }
    if (!shouldContinue()) return null;
    if (archive.length > PdfFile.maxSourceBytes) {
      throw const FormatException('Archive exceeds PDF size limits');
    }
    return archive;
  } finally {
    await staging.delete(recursive: true);
  }
}

double? _finiteCoordinate(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;

List<PdfLinkAnnot> _decodeArchiveLinks(
  Object? payload,
  Map<int, int> outputPages,
) {
  if (payload is! List) return const [];
  final links = <PdfLinkAnnot>[];
  for (final item in payload) {
    if (item is! Map) continue;
    final x = _finiteCoordinate(item['x']);
    final y = _finiteCoordinate(item['y']);
    final width = _finiteCoordinate(item['width']);
    final height = _finiteCoordinate(item['height']);
    final uri = item['uri'];
    final sourcePage = item['pageIndex'];
    final destination = sourcePage is int ? outputPages[sourcePage] : null;
    if (x == null ||
        y == null ||
        width == null ||
        height == null ||
        width <= 0 ||
        height <= 0 ||
        (uri is! String && destination == null) ||
        (uri is String && sourcePage != null)) {
      continue;
    }
    links.add(
      PdfLinkAnnot(
        x: x,
        y: y,
        width: width,
        height: height,
        uri: uri is String ? uri : null,
        destPage: destination,
        destX: _finiteCoordinate(item['targetX']),
        destY: _finiteCoordinate(item['targetY']),
      ),
    );
  }
  return links;
}

List<PdfOutlineItem> _decodeArchiveOutline(
  Object? payload,
  Map<int, int> outputPages,
) {
  var remaining = 4096;
  List<PdfOutlineItem> collect(Object? items, int depth) {
    if (items is! List || depth >= 64) return const [];
    final outlines = <PdfOutlineItem>[];
    for (final item in items) {
      if (remaining == 0) break;
      remaining--;
      if (item is! Map) continue;
      final children = collect(item['children'], depth + 1);
      final title = item['title'];
      if (title is! String || title.trim().isEmpty) {
        outlines.addAll(children);
        continue;
      }
      final isOpen = item['isOpen'] != false;
      final page = item['pageIndex'];
      final destination = page is int ? outputPages[page] : null;
      if (destination == null && children.isEmpty) continue;
      outlines.add(switch (destination) {
        final int index => PdfOutlineItem(
          title: title,
          pageIndex: index,
          destX: _finiteCoordinate(item['targetX']) ?? 0,
          destY: _finiteCoordinate(item['targetY']) ?? 0,
          children: children,
          isOpen: isOpen,
        ),
        _ => PdfOutlineItem.group(
          title: title,
          children: children,
          isOpen: isOpen,
        ),
      });
    }
    return outlines;
  }

  return collect(payload, 0);
}

class _ArchivePages {
  final items = <PdfImageArchivePage>[];
  var _encodedBytes = 0;

  void add(PdfImageArchivePage page) {
    _encodedBytes += page.encodedImageBytes;
    if (_encodedBytes > PdfFile.maxSourceBytes) {
      throw const FormatException('Archive exceeds PDF size limits');
    }
    items.add(page);
  }
}

Future<bool> studioExportImageArchive({
  required bool Function() isActive,
  required VoidCallback onConvert,
  required void Function(StudioSaveStage) onSaveStage,
  Future<List<PlatformFile>?> Function(List<PlatformFile>)? confirmOrder,
}) async {
  final selection = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['png', 'jpg', 'jpeg'],
    allowMultiple: true,
    withReadStream: true,
  );
  if (selection == null || selection.files.isEmpty || !isActive()) return false;
  if (selection.files.length > PdfFile.maxPageCount) {
    throw const FormatException('Archive page count is outside PDF limits');
  }
  final files = selection.files.length > 1 && confirmOrder != null
      ? await confirmOrder(selection.files)
      : selection.files;
  if (files == null || files.isEmpty || !isActive()) return false;
  if (files.length > PdfFile.maxPageCount) {
    throw const FormatException('Archive page count is outside PDF limits');
  }
  final firstName = files.first.name;
  final dot = firstName.lastIndexOf('.');
  final title = dot > 0 ? firstName.substring(0, dot) : firstName;
  onConvert();
  final pages = _ArchivePages();
  for (final file in files) {
    final image = await _readImage(file, isActive);
    if (image == null || !isActive()) return false;
    pages.add(await _encodePage(image));
    if (!isActive()) return false;
  }
  final bytes = await compute(_writeArchive, (
    pages: pages.items,
    title: title,
    outlines: const <PdfOutlineItem>[],
    properties: null,
  ));
  if (!isActive()) return false;
  return StudioFiles.save(
    bytes: bytes,
    fileName: '$title-PDF-A.pdf',
    ensureExtension: true,
    onStage: onSaveStage,
    shouldContinue: isActive,
    additionalSourcePaths: [
      if (!kIsWeb)
        for (final file in files)
          if (file.path case final String path) path,
    ],
  );
}

Future<List<PlatformFile>?> showStudioImageArchiveOrder(
  BuildContext context,
  List<PlatformFile> files,
  String Function(String en, String de, String ar) t,
) {
  final ordered = List<PlatformFile>.of(files);
  return showDialog<List<PlatformFile>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        void move(int from, int to) => setState(() {
          ordered.insert(to, ordered.removeAt(from));
        });

        const rowHeight = 48.0;
        final height = math.min(
          ordered.length * rowHeight,
          math.min(288.0, MediaQuery.sizeOf(context).height * .45),
        );
        return AlertDialog(
          title: Text(t('Page order', 'Seitenreihenfolge', 'ترتيب الصفحات')),
          content: SizedBox(
            width: 420,
            height: height,
            child: ListView.builder(
              itemCount: ordered.length,
              itemExtent: rowHeight,
              itemBuilder: (context, index) {
                final name = ordered[index].name;
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Text('${index + 1}'),
                  title: Tooltip(
                    message: name,
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.keyboard_arrow_up),
                        tooltip: t(
                          'Move up $name',
                          '$name nach oben',
                          'نقل $name لأعلى',
                        ),
                        onPressed: index == 0
                            ? null
                            : () => move(index, index - 1),
                      ),
                      IconButton(
                        icon: const Icon(Icons.keyboard_arrow_down),
                        tooltip: t(
                          'Move down $name',
                          '$name nach unten',
                          'نقل $name لأسفل',
                        ),
                        onPressed: index == ordered.length - 1
                            ? null
                            : () => move(index, index + 1),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(t('Cancel', 'Abbrechen', 'إلغاء')),
            ),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, ordered),
              child: Text(t('Continue', 'Weiter', 'متابعة')),
            ),
          ],
        );
      },
    ),
  );
}

void _checkInputSize(int length) {
  if (length <= 0 || length > PdfFile.maxSourceBytes) {
    throw const FormatException('Archive input is empty or too large');
  }
}

Future<Uint8List?> _readImage(
  PlatformFile file,
  bool Function() isActive,
) async {
  if (file.size > PdfFile.maxSourceBytes) _checkInputSize(file.size);
  if (file.bytes case final data? when data.isNotEmpty) {
    _checkInputSize(data.length);
    return data;
  }
  final stream =
      file.readStream ??
      (!kIsWeb && file.path != null ? File(file.path!).openRead() : null);
  if (stream == null) throw const FormatException('Empty image');
  final buffer = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    if (!isActive()) return null;
    if (chunk.isEmpty) continue;
    _checkInputSize(buffer.length + chunk.length);
    buffer.add(chunk);
  }
  _checkInputSize(buffer.length);
  return buffer.takeBytes();
}

void _checkRasterSize(int width, int height) {
  if (width <= 0 ||
      height <= 0 ||
      width > 65535 ||
      height > 65535 ||
      width > PdfImageCodec.maxPixels ~/ height) {
    throw const FormatException('Image exceeds the PDF raster size limit');
  }
}

Future<PdfImageArchivePage> _encodePage(
  Uint8List bytes, {
  ({double width, double height})? pageSize,
  String? label,
  List<PdfLinkAnnot> links = const [],
}) async {
  _checkInputSize(bytes.length);
  // Encoded image descriptors expose dimensions only on native platforms.
  if (PdfImageCodec.pngSize(bytes) case (
    width: final width,
    height: final height,
  )) {
    _checkRasterSize(width, height);
  } else {
    final jpeg = PdfImageCodec.jpegFrame(bytes);
    if (jpeg != null) _checkRasterSize(jpeg.width, jpeg.height);
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final ui.Image image;
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (!kIsWeb) _checkRasterSize(descriptor.width, descriptor.height);
      final codec = await descriptor.instantiateCodec();
      try {
        if (codec.frameCount != 1) {
          throw const FormatException('Archival images must have one frame');
        }
        image = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }

  final width = image.width;
  final height = image.height;
  final ByteData? data;
  try {
    _checkRasterSize(width, height);
    if (image.colorSpace != ui.ColorSpace.sRGB) {
      throw UnsupportedError('Archival export requires sRGB pixel data');
    }
    data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  } finally {
    image.dispose();
  }
  if (data == null) throw StateError('Image decoder returned no pixels');
  return compute(_encodeArchivePage, (
    width: width,
    height: height,
    rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    pageSize: pageSize,
    label: label,
    links: links,
  ));
}

PdfImageArchivePage _encodeArchivePage(
  ({
    int width,
    int height,
    Uint8List rgba,
    ({double width, double height})? pageSize,
    String? label,
    List<PdfLinkAnnot> links,
  })
  image,
) => PdfImageArchive.encodePage(
  width: image.width,
  height: image.height,
  rgba: image.rgba,
  pageSize: image.pageSize,
  label: image.label,
  links: image.links,
);

typedef _ArchiveInput = ({
  List<PdfImageArchivePage> pages,
  String title,
  List<PdfOutlineItem> outlines,
  PdfDocInfo? properties,
});

Uint8List _writeArchive(_ArchiveInput archive) => PdfImageArchive.writePages(
  archive.pages,
  title: archive.title,
  outlines: archive.outlines,
  properties: archive.properties,
);

Uint8List _writeSearchableArchive(
  ({_ArchiveInput input, Map<int, List<PdfOcrLine>> text, SfntFont font})
  archive,
) => PdfOcrTextLayer.write(
  _writeArchive(archive.input),
  archive.text,
  font: archive.font,
);
