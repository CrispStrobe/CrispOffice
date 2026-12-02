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

typedef StudioOcrWeight = ({String name, Uri source, int bytes, String digest});

final class StudioOcrPackage {
  const StudioOcrPackage(
    this.id,
    this.title,
    this.weights, {
    this.tesseract = false,
  });

  final String id;
  final String title;
  final List<StudioOcrWeight> weights;
  final bool tesseract;
  int get bytes => weights.fold(0, (total, weight) => total + weight.bytes);
}

StudioOcrWeight _weight(
  String name,
  String repository,
  String revision,
  String file,
  int bytes,
  String digest,
) => (
  name: name,
  source: Uri.https('huggingface.co', '/$repository/resolve/$revision/$file'),
  bytes: bytes,
  digest: digest,
);

final studioLightOnOcr =
    StudioOcrPackage(studioOcrModelId, studioOcrModelTitle, [
      (
        name: 'model.gguf',
        source: studioOcrModelSource,
        bytes: studioOcrModelBytes,
        digest: studioOcrModelSha256,
      ),
    ]);

final _paddleDetector = _weight(
  'detector.gguf',
  'cstr/PP-OCRv6-small-det-GGUF',
  'a4d2cee6b6370e6219cbccc41ca8757fd9092145',
  'PP-OCRv6_small_det-f16.gguf',
  4941280,
  'ccfce83cb0b360ab13e50c35c19b89e9415c69b8bf3e9fbac9dcb56f16990ca6',
);

StudioOcrWeight _tesseract(String language, int bytes, String digest) =>
    _weight(
      'model.gguf',
      'cstr/tesseract-lstm-GGUF',
      'e5ec90633b66bc683cb18d941d4f9816ac51127a',
      'tesseract-$language-q8_0.gguf',
      bytes,
      digest,
    );

final studioOcrPackages = <StudioOcrPackage>[
  studioLightOnOcr,
  StudioOcrPackage('pp-ocr-v6-small', 'PP-OCRv6 Small (F16)', [
    _paddleDetector,
    _weight(
      'model.gguf',
      'cstr/PP-OCRv6_small_rec-GGUF',
      '7bcdd84946a8046c40fab8c383b274ca2cdf04d9',
      'PP-OCRv6_small_rec-f16.gguf',
      11022496,
      '770fa910a574cb7c4b3924c8b2a8ddce9bc9913d562f9e8eab33397cc7961e98',
    ),
  ]),
  StudioOcrPackage('tesseract-en', 'Tesseract LSTM English (Q8)', [
    _paddleDetector,
    _tesseract(
      'eng',
      1617408,
      'dffd3f05d23d3eed979d1c4dd3b7555192c2b0e16c494e6146a9a232e9fe7e74',
    ),
  ], tesseract: true),
  StudioOcrPackage('tesseract-de', 'Tesseract LSTM Deutsch (Q8)', [
    _paddleDetector,
    _tesseract(
      'deu',
      513952,
      '7d41b26510033db7118ecc4f5b3b0b9d7fa91a5467695d552086a6b6a98b5a23',
    ),
  ], tesseract: true),
];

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
  List<StudioOcrPackage> get packages => [studioLightOnOcr];
  String? get activePackageId => installed ? studioOcrModelId : null;
  bool packageInstalled(String id) => id == studioOcrModelId && installed;
  Future<void> usePackage(String id) async {}
  Future<void> installPackage(String id, void Function(int, int) progress) =>
      install(progress);
  Future<void> removePackage(String id) => remove();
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
