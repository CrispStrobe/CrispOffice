import 'dart:typed_data';

import 'studio_ocr_model.dart';

StudioOcrModel createStudioOcrModel() => _Unavailable();

class _Unavailable extends StudioOcrModel {
  @override
  bool get available => false;
  @override
  bool get installed => false;
  @override
  bool get busy => false;
  @override
  Future<void> refresh() async {}
  @override
  Future<void> install(void Function(int, int) progress) async {
    throw StateError('OCR unavailable');
  }

  @override
  void cancel() {}
  @override
  Future<void> remove() async {}
  @override
  Future<String?> recognize(
    Uint8List bytes, {
    required bool pdf,
    Object? owner,
  }) async => null;
}
