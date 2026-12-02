import 'package:flutter/foundation.dart';

import 'studio_ocr_model_stub.dart'
    if (dart.library.io) 'studio_ocr_model_native.dart'
    as platform;

final studioOcrModel = platform.createStudioOcrModel();

const studioOcrModelId = 'lightonocr-2-q4';
const studioOcrModelTitle = 'LightOnOCR 2 (Q4)';
const studioOcrModelBytes = 654593120;
const studioOcrModelSha256 =
    'c162d1af62d24db1228fcbc3344e8aa3b572361240a5be741c738014e994536f';
final studioOcrModelSource = Uri.parse(
  'https://huggingface.co/cstr/lightonocr-GGUF/resolve/'
  'f7c097777d5e971df3813e6b28a4ab5647553ffd/lightonocr-1b-q4_k.gguf',
);

abstract class StudioOcrModel extends ChangeNotifier {
  Object? _scanOwner;
  bool get scanReserved => _scanOwner != null;

  bool reserveScan(Object owner) {
    if (scanReserved) return false;
    _scanOwner = owner;
    return true;
  }

  void releaseScan(Object owner) {
    if (identical(_scanOwner, owner)) _scanOwner = null;
  }

  Future<void> waitForRecognition() async {}
  bool get available;
  bool get installed;
  bool get busy;
  Future<void> refresh();
  Future<void> install(void Function(int, int) progress);
  void cancel();
  Future<void> remove();
  Future<String?> recognize(
    Uint8List bytes, {
    required bool pdf,
    Object? owner,
  });
  void cancelRecognition(Object owner) {}
}
