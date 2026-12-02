import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

import 'studio_files.dart';

Future<bool> studioExportImageArchive({
  required bool Function() isActive,
  required VoidCallback onConvert,
  required void Function(StudioSaveStage) onSaveStage,
}) async {
  final selection = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['png', 'jpg', 'jpeg'],
    withData: true,
  );
  if (selection == null || selection.files.isEmpty || !isActive()) return false;
  final file = selection.files.single;
  final image = file.bytes;
  if (image == null || image.isEmpty)
    throw const FormatException('Empty image');
  final dot = file.name.lastIndexOf('.');
  final title = dot > 0 ? file.name.substring(0, dot) : file.name;
  onConvert();
  final bytes = await _buildArchive(image, title);
  if (!isActive()) return false;
  return StudioFiles.save(
    bytes: bytes,
    fileName: '$title-PDF-A.pdf',
    ensureExtension: true,
    onStage: onSaveStage,
  );
}

Future<Uint8List> _buildArchive(Uint8List bytes, String title) async {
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
  return compute(_writeArchive, (
    width: width,
    height: height,
    rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    title: title,
  ));
}

Uint8List _writeArchive(
  ({int width, int height, Uint8List rgba, String title}) image,
) => PdfImageArchive.write(
  width: image.width,
  height: image.height,
  rgba: image.rgba,
  title: image.title,
);
