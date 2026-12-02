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

const _pdfArchiveChannel = MethodChannel('com.crispoffice/pdf_archive');

/// Renders a fixed snapshot and holds only the compressed pages between calls.
Future<Uint8List?> studioBuildPdfArchive({
  required Future<Uint8List> Function() readBytes,
  required int pageCount,
  required String title,
  required bool Function() shouldContinue,
  required void Function(int completed) onPage,
  bool keepText = true,
  bool keepLinks = true,
}) async {
  if (pageCount <= 0) throw const FormatException('Archive requires pages');
  if (!shouldContinue()) return null;
  final staging = await Directory.systemTemp.createTemp('office-pdf-archive-');
  try {
    final source = File.fromUri(staging.uri.resolve('source.pdf'));
    await source.writeAsBytes(await readBytes());
    final pages = <PdfImageArchivePage>[];
    final text = <int, List<PdfOcrLine>>{};
    for (var index = 0; index < pageCount; index++) {
      if (!shouldContinue()) return null;
      final page = await _pdfArchiveChannel
          .invokeMapMethod<String, Object?>('renderPage', {
            'path': source.path,
            'pageIndex': index,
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
        pages.add(
          await _encodePage(
            png,
            pageSize: (width: width.toDouble(), height: height.toDouble()),
            label: page?['label'] as String?,
            links: keepLinks ? _decodeArchiveLinks(page?['links']) : const [],
          ),
        );
        if (keepText) {
          final lines = _decodeArchiveText(page?['textLines']);
          if (lines.isNotEmpty) text[index] = lines;
        }
      } else {
        throw const FormatException('Unexpected archive page result');
      }
      if (!shouldContinue()) return null;
      onPage(index + 1);
    }
    if (!shouldContinue()) return null;
    final outlines = keepLinks
        ? _decodeArchiveOutline(
            await _pdfArchiveChannel.invokeListMethod<Object?>('readOutline', {
              'path': source.path,
            }),
          )
        : const <PdfOutlineItem>[];
    if (!shouldContinue()) return null;
    final Uint8List archive;
    if (text.isEmpty) {
      archive = await compute(_writeArchive, (
        pages: pages,
        title: title,
        outlines: outlines,
      ));
    } else {
      await StudioFiles.installBundledAssets();
      if (!shouldContinue()) return null;
      final font = StudioFiles.bundledFont('LiberationSans-Regular.ttf');
      if (font == null)
        throw StateError('The archive text font is unavailable');
      archive = await compute(_writeSearchableArchive, (
        pages: pages,
        title: title,
        outlines: outlines,
        text: text,
        font: font,
      ));
    }
    return shouldContinue() ? archive : null;
  } finally {
    await staging.delete(recursive: true);
  }
}

List<PdfOcrLine> _decodeArchiveText(Object? payload) {
  if (payload == null) return const [];
  if (payload is! List)
    throw const FormatException('Unexpected archive text result');
  return [
    for (final item in payload)
      switch (item) {
        {
          'text': final String text,
          'x': final num x,
          'y': final num y,
          'dx': final num dx,
          'dy': final num dy,
          'height': final num height,
        } =>
          (
            text: text,
            x: x.toDouble(),
            y: y.toDouble(),
            dx: dx.toDouble(),
            dy: dy.toDouble(),
            height: height.toDouble(),
            words: _decodeArchiveWordPositions((item as Map)['words']),
          ),
        _ => throw const FormatException('Unexpected archive text position'),
      },
  ];
}

List<PdfLinkAnnot> _decodeArchiveLinks(Object? payload) {
  if (payload == null) return const [];
  if (payload is! List) {
    throw const FormatException('Unexpected archive links result');
  }
  return [
    for (final item in payload)
      if (item case {
        'x': final num x,
        'y': final num y,
        'width': final num width,
        'height': final num height,
      })
        PdfLinkAnnot(
          x: x.toDouble(),
          y: y.toDouble(),
          width: width.toDouble(),
          height: height.toDouble(),
          uri: item['uri'] is String ? item['uri'] as String : null,
          destPage: item['pageIndex'] is int ? item['pageIndex'] as int : null,
          destX: item['targetX'] is num
              ? (item['targetX'] as num).toDouble()
              : null,
          destY: item['targetY'] is num
              ? (item['targetY'] as num).toDouble()
              : null,
        ),
  ];
}

List<PdfOutlineItem> _decodeArchiveOutline(List<Object?>? payload) {
  if (payload == null) return const [];
  final outlines = <PdfOutlineItem>[];
  for (final item in payload) {
    if (item case {'title': final String title}) {
      final children = _decodeArchiveOutline(item['children'] as List?);
      final isOpen = item['isOpen'] != false;
      outlines.add(switch (item) {
        {'pageIndex': final int pageIndex} => PdfOutlineItem(
          title: title,
          pageIndex: pageIndex,
          destX: (item['targetX'] as num?)?.toDouble() ?? 0,
          destY: (item['targetY'] as num?)?.toDouble() ?? 0,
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
  }
  return outlines;
}

List<PdfOcrWordRange>? _decodeArchiveWordPositions(Object? payload) {
  if (payload == null) return null;
  if (payload is! List) {
    throw const FormatException('Unexpected archive word result');
  }
  return [
    for (final item in payload)
      switch (item) {
        {'start': final num start, 'end': final num end} => (
          start: start.toDouble(),
          end: end.toDouble(),
        ),
        _ => throw const FormatException('Unexpected archive word position'),
      },
  ];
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
  final files = selection.files.length > 1 && confirmOrder != null
      ? await confirmOrder(selection.files)
      : selection.files;
  if (files == null || files.isEmpty || !isActive()) return false;
  final firstName = files.first.name;
  final dot = firstName.lastIndexOf('.');
  final title = dot > 0 ? firstName.substring(0, dot) : firstName;
  onConvert();
  final pages = <PdfImageArchivePage>[];
  for (final file in files) {
    final image = await _readImage(file);
    if (!isActive()) return false;
    pages.add(await _encodePage(image));
    if (!isActive()) return false;
  }
  final bytes = await compute(_writeArchive, (
    pages: pages,
    title: title,
    outlines: const <PdfOutlineItem>[],
  ));
  if (!isActive()) return false;
  return StudioFiles.save(
    bytes: bytes,
    fileName: '$title-PDF-A.pdf',
    ensureExtension: true,
    onStage: onSaveStage,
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

Future<Uint8List> _readImage(PlatformFile file) async {
  final Uint8List? bytes;
  if (file.bytes case final data?) {
    bytes = data;
  } else if (file.readStream case final stream?) {
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      buffer.add(chunk);
    }
    bytes = buffer.takeBytes();
  } else {
    bytes = !kIsWeb && file.path != null
        ? await file.xFile.readAsBytes()
        : null;
  }
  if (bytes == null || bytes.isEmpty)
    throw const FormatException('Empty image');
  return bytes;
}

Future<PdfImageArchivePage> _encodePage(
  Uint8List bytes, {
  ({double width, double height})? pageSize,
  String? label,
  List<PdfLinkAnnot> links = const [],
}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final ui.Image image;
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (!kIsWeb &&
          descriptor.width * descriptor.height > PdfImageCodec.maxPixels) {
        throw const FormatException('Image exceeds the PDF raster size limit');
      }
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
    if (width * height > PdfImageCodec.maxPixels) {
      throw const FormatException('Image exceeds the PDF raster size limit');
    }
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

Uint8List _writeArchive(
  ({
    List<PdfImageArchivePage> pages,
    String title,
    List<PdfOutlineItem> outlines,
  })
  archive,
) => PdfImageArchive.writePages(
  archive.pages,
  title: archive.title,
  outlines: archive.outlines,
);

Uint8List _writeSearchableArchive(
  ({
    List<PdfImageArchivePage> pages,
    String title,
    List<PdfOutlineItem> outlines,
    Map<int, List<PdfOcrLine>> text,
    SfntFont font,
  })
  archive,
) => PdfOcrTextLayer.write(
  _writeArchive((
    pages: archive.pages,
    title: archive.title,
    outlines: archive.outlines,
  )),
  archive.text,
  font: archive.font,
);
