import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

import 'studio_print_dialog.dart';

/// Prepares a print-only spool from the open PDF. The parsed document and
/// compressed pages stay in one worker. Only the current page crosses to
/// Flutter's graphics isolate and back.
Future<StudioPrintResult?> studioPrepareRestrictedPdfPrint({
  required PdfFile file,
  required List<int> indices,
  required bool Function() shouldContinue,
  required ValueChanged<int> onPage,
}) async {
  if (!shouldContinue()) return null;
  final pages = PdfLowResolutionPrint.plan(file, indices);
  if (kIsWeb) {
    return _spool(
      file,
      pages,
      rasterizePdfLowResolutionPrintPage,
      onPage,
      shouldContinue: shouldContinue,
    );
  }

  final events = ReceivePort();
  final messages = StreamIterator<Object?>(events);
  Isolate? worker;
  try {
    worker = await Isolate.spawn(
      _prepareInWorker,
      (file, pages, events.sendPort),
      onError: events.sendPort,
      onExit: events.sendPort,
      debugName: 'Prepare restricted PDF print',
    );
    if (!await messages.moveNext() || messages.current is! SendPort) {
      throw StateError('The PDF print worker could not start');
    }
    final commands = messages.current! as SendPort;
    while (shouldContinue() && await messages.moveNext()) {
      if (!shouldContinue()) return null;
      switch (messages.current) {
        case (
          final PdfLowResolutionPrintPageSpec spec,
          final PdfDisplayList page,
        ):
          final rgba = await rasterizePdfLowResolutionPrintPage(page, spec);
          if (!shouldContinue()) return null;
          commands.send(TransferableTypedData.fromList([rgba]));
        case final int completed:
          onPage(completed);
        case final StudioPrintResult result:
          return result;
        default:
          throw StateError('The PDF print worker could not prepare the job');
      }
    }
    return null;
  } finally {
    worker?.kill(priority: Isolate.immediate);
    await messages.cancel();
    events.close();
  }
}

void _prepareInWorker(
  (PdfFile, List<PdfLowResolutionPrintPageSpec>, SendPort) request,
) async {
  final (file, pages, parent) = request;
  final commands = ReceivePort();
  final input = StreamIterator<Object?>(commands);
  parent.send(commands.sendPort);
  final StudioPrintResult? result;
  try {
    result = await _spool(file, pages, (page, spec) async {
      parent.send((spec, page));
      if (!await input.moveNext() || input.current is! TransferableTypedData) {
        throw StateError('Missing PDF print pixels');
      }
      return (input.current! as TransferableTypedData)
          .materialize()
          .asUint8List();
    }, parent.send);
  } finally {
    await input.cancel();
    commands.close();
  }
  Isolate.exit(parent, result);
}

Future<StudioPrintResult?> _spool(
  PdfFile file,
  List<PdfLowResolutionPrintPageSpec> specs,
  Future<Uint8List> Function(PdfDisplayList, PdfLowResolutionPrintPageSpec)
  rasterize,
  ValueChanged<int> onPage, {
  bool Function()? shouldContinue,
}) async {
  final pages = <PdfLowResolutionPrintPage>[];
  var encodedBytes = 0;
  for (final spec in specs) {
    if (shouldContinue?.call() == false) return null;
    final page = file.printDisplayList(spec.pageIndex);
    final rgba = await rasterize(page, spec);
    if (shouldContinue?.call() == false) return null;
    final encoded = PdfLowResolutionPrint.encodePage(spec, rgba: rgba);
    encodedBytes += encoded.encodedByteLength;
    if (encodedBytes > PdfLowResolutionPrint.maxSpoolBytes) {
      throw const FormatException('Restricted print job is too large');
    }
    pages.add(encoded);
    onPage(pages.length);
  }
  if (shouldContinue?.call() == false) return null;
  return StudioPrintResult(
    PdfLowResolutionPrint.writePages(pages),
    specs.first.width,
    specs.first.height,
  );
}
