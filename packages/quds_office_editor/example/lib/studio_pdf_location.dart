import 'dart:math' as math;

import 'package:quds_office_engine/pdf_file.dart';

typedef StudioPdfGoToTarget = ({int pageIndex, PdfDestination? destination});

const _fitNames = {
  'fit': PdfDestinationMode.fit,
  'fitb': PdfDestinationMode.fitB,
  'fith': PdfDestinationMode.fitH,
  'fitbh': PdfDestinationMode.fitBH,
  'fitv': PdfDestinationMode.fitV,
  'fitbv': PdfDestinationMode.fitBV,
};

/// Interprets a local PDF fragment against the open PDF.
StudioPdfGoToTarget? studioResolvePdfLocation(PdfFile file, String input) {
  if (!input.startsWith('#') || input.length > 32768) return null;
  final parts = input.substring(1).split(RegExp('[&#]'));
  if (parts.length > 16) return null;
  StudioPdfGoToTarget? target;
  for (final part in parts) {
    final separator = part.indexOf('=');
    if (separator <= 0) return null;
    final key = part.substring(0, separator).toLowerCase();
    final String value;
    try {
      value = Uri.decodeComponent(part.substring(separator + 1));
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
    switch (key) {
      case 'page':
        final index = file.resolvePageLabel(value, physical: true);
        if (index == null) return null;
        target = (pageIndex: index, destination: null);
      case 'nameddest':
        final destination = file.resolveNamedDestination(value);
        if (destination == null) return null;
        target = (pageIndex: destination.pageIndex, destination: destination);
      case 'zoom' || 'view' || 'viewrect':
        if (target == null) return null;
        final page = file.pageAt(target.pageIndex);
        if (page.rotate % 90 != 0) return null;
        final destination = _resolveView(page, target.pageIndex, key, value);
        if (destination == null) return null;
        target = (pageIndex: target.pageIndex, destination: destination);
      default:
        return null;
    }
  }
  return target;
}

double? _number(String raw) {
  final value = double.tryParse(raw);
  return value != null && value.isFinite && value.abs() <= 1e9 ? value : null;
}

({double left, double top}) _rawPoint(PdfPageInfo page, double x, double y) {
  final point = PdfPageView.fromView(page, x, y);
  return (left: page.cropBox.llx + point.x, top: page.cropBox.ury - point.y);
}

PdfDestination? _resolveView(
  PdfPageInfo page,
  int index,
  String key,
  String value,
) {
  final parts = value.split(',');
  if (key == 'zoom') {
    if (parts.length != 1 && parts.length != 3) return null;
    final scale = _number(parts.first);
    if (scale == null || scale <= 0) return null;
    final x = parts.length == 1 ? 0.0 : _number(parts[1]);
    final y = parts.length == 1 ? 0.0 : _number(parts[2]);
    if (x == null || y == null) return null;
    final p = _rawPoint(page, x, y);
    return PdfDestination(
      pageIndex: index,
      left: p.left,
      top: p.top,
      zoom: scale / 100,
    );
  }
  if (key == 'view') {
    final mode = _fitNames[parts.first.trim().toLowerCase()];
    if (mode == null || parts.length > 2) return null;
    if (mode == PdfDestinationMode.fit || mode == PdfDestinationMode.fitB) {
      return parts.length == 1
          ? PdfDestination(pageIndex: index, mode: mode)
          : null;
    }
    final offset = parts.length == 1 ? 0.0 : _number(parts[1]);
    if (offset == null) return null;
    final vertical =
        mode == PdfDestinationMode.fitV || mode == PdfDestinationMode.fitBV;
    final p = _rawPoint(page, vertical ? offset : 0, vertical ? 0 : offset);
    return PdfDestination(
      pageIndex: index,
      mode: mode,
      left: p.left,
      top: p.top,
    );
  }
  if (parts.length != 4) return null;
  final [x, y, width, height] = parts.map(_number).toList();
  if (x == null ||
      y == null ||
      width == null ||
      height == null ||
      width <= 0 ||
      height <= 0 ||
      x >= page.width ||
      y >= page.height ||
      x + width <= 0 ||
      y + height <= 0) {
    return null;
  }
  final a = _rawPoint(page, x, y);
  final b = _rawPoint(page, x + width, y + height);
  return PdfDestination(
    pageIndex: index,
    mode: PdfDestinationMode.fitR,
    left: math.min(a.left, b.left),
    top: math.max(a.top, b.top),
    right: math.max(a.left, b.left),
    bottom: math.min(a.top, b.top),
  );
}

/// A bookmark location with a view that can be copied and pasted into Go To.
/// A destination with an unspecified zoom or position component may depend on
/// the receiving reader's existing view.
String? studioBookmarkLocation(PdfPageInfo page, PdfDestination destination) {
  if (destination.pageIndex < 0 || page.rotate % 90 != 0) return null;
  final base = '#page=${destination.pageIndex + 1}';
  final mode = destination.mode;
  final left = destination.left;
  final top = destination.top;
  final right = destination.right;
  final bottom = destination.bottom;
  final zoom = destination.zoom;
  ({double x, double y}) viewPoint(double x, double y) =>
      PdfPageView.toView(page, x - page.cropBox.llx, page.cropBox.ury - y);
  bool valid(double? value) => value != null && _number('$value') != null;

  if (mode == PdfDestinationMode.xyz) {
    if (!valid(zoom) || zoom! <= 0 || !valid(zoom * 100)) return null;
    if (left == null && top == null) return '$base&zoom=${zoom * 100}';
    if (!valid(left) || !valid(top)) return null;
    final point = viewPoint(left!, top!);
    return '$base&zoom=${zoom * 100},${point.x},${point.y}';
  }

  if (mode == PdfDestinationMode.fitR) {
    if (!valid(left) || !valid(top) || !valid(right) || !valid(bottom)) {
      return null;
    }
    final a = viewPoint(left!, top!);
    final b = viewPoint(right!, bottom!);
    return '$base&viewrect=${math.min(a.x, b.x)},${math.min(a.y, b.y)},'
        '${(a.x - b.x).abs()},${(a.y - b.y).abs()}';
  }

  final fit = _fitNames.entries.firstWhere((entry) => entry.value == mode).key;
  if (mode == PdfDestinationMode.fit || mode == PdfDestinationMode.fitB) {
    return '$base&view=$fit';
  }
  final vertical =
      mode == PdfDestinationMode.fitV || mode == PdfDestinationMode.fitBV;
  final start = _rawPoint(page, 0, 0);
  final candidate = viewPoint(left ?? start.left, top ?? start.top);
  final offset = vertical ? candidate.x : candidate.y;
  return valid(offset) ? '$base&view=$fit,$offset' : null;
}
