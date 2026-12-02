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

typedef StudioOcrWeight = ({
  String name,
  Uri source,
  int bytes,
  String digest,
  String? asset,
});

final class StudioOcrPackage {
  const StudioOcrPackage(
    this.id,
    this.title,
    this.weights, {
    this.tesseract = false,
    this.visualRtl = false,
    this.genericLine = false,
    this.mail = true,
    this.licence = 'Apache 2.0',
    this.licenceUrl = 'https://www.apache.org/licenses/LICENSE-2.0',
  });

  final String id;
  final String title;
  final List<StudioOcrWeight> weights;
  final bool tesseract;
  final bool visualRtl;
  final bool genericLine;
  final bool mail;
  final String licence;
  final String licenceUrl;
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
  asset: null,
);

final studioLightOnOcr =
    StudioOcrPackage(studioOcrModelId, studioOcrModelTitle, [
      (
        name: 'model.gguf',
        source: studioOcrModelSource,
        bytes: studioOcrModelBytes,
        digest: studioOcrModelSha256,
        asset: null,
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

final _paddleSmallRecognizer = _weight(
  'model.gguf',
  'cstr/PP-OCRv6_small_rec-GGUF',
  '7bcdd84946a8046c40fab8c383b274ca2cdf04d9',
  'PP-OCRv6_small_rec-f16.gguf',
  11022496,
  '770fa910a574cb7c4b3924c8b2a8ddce9bc9913d562f9e8eab33397cc7961e98',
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

StudioOcrPackage _tesseractPackage(
  String id,
  String label,
  String language,
  int bytes,
  String digest, {
  bool visualRtl = false,
}) => StudioOcrPackage(
  'tesseract-$id',
  'Tesseract LSTM $label (Q8)',
  [_paddleDetector, _tesseract(language, bytes, digest)],
  tesseract: true,
  visualRtl: visualRtl,
);

final studioOcrPackages = <StudioOcrPackage>[
  studioLightOnOcr,
  StudioOcrPackage('pp-ocr-v6-tiny', 'PP-OCRv6 Tiny detector + Small text', [
    _weight(
      'detector.gguf',
      'cstr/PP-OCRv6-tiny-det-GGUF',
      'ea48411f2f3ee9fc72578ddfebec57515a587ed1',
      'PP-OCRv6_tiny_det-f16.gguf',
      878592,
      '3b165a16a33b05521a6b374837dad9beff5e8e89164e700b9abe187f9923de50',
    ),
    _paddleSmallRecognizer,
  ]),
  StudioOcrPackage('pp-ocr-v6-small', 'PP-OCRv6 Small (F16)', [
    _paddleDetector,
    _paddleSmallRecognizer,
  ]),
  StudioOcrPackage('pp-ocr-v6-medium', 'PP-OCRv6 Medium (F16)', [
    _paddleDetector,
    _weight(
      'model.gguf',
      'cstr/PP-OCRv6_medium_rec-GGUF',
      'c67c83efd46f8efc4a0183fc26afbc06b6235ae7',
      'PP-OCRv6_medium_rec-f16.gguf',
      38756416,
      '8aeac742d9a7325f3f487f5c05cb69389e4642f333857e4e95b95891a263f2e7',
    ),
  ], mail: false),
  StudioOcrPackage(
    'trocr-small-handwritten',
    'TrOCR Small Handwritten · English (Q8)',
    [
      _paddleDetector,
      _weight(
        'model.gguf',
        'cstr/trocr-small-handwritten-GGUF',
        '24a118e60533478cd385b581aa9b272210086286',
        'trocr-small-handwritten-q8_0.gguf',
        67508320,
        'b91b684fe6a72d99d6b4babcd628bc1f2a749b1e4741fef86f1f19f57ca0471f',
      ),
    ],
    mail: false,
    genericLine: true,
    licence: 'MIT',
    licenceUrl: 'https://huggingface.co/microsoft/trocr-small-handwritten',
  ),
  _tesseractPackage(
    'en',
    'English',
    'eng',
    1617408,
    'dffd3f05d23d3eed979d1c4dd3b7555192c2b0e16c494e6146a9a232e9fe7e74',
  ),
  _tesseractPackage(
    'de',
    'Deutsch',
    'deu',
    513952,
    '7d41b26510033db7118ecc4f5b3b0b9d7fa91a5467695d552086a6b6a98b5a23',
  ),
  _tesseractPackage(
    'ar',
    'العربية',
    'ara',
    1590240,
    '9fd77094214a43e0325a2f0c2c1470237cffdcef3b13efe0882c1d0ed99b3853',
    visualRtl: true,
  ),
  _tesseractPackage(
    'fr',
    'Français',
    'fra',
    477248,
    '6b1924b07f53c96602f55bd348169b3fb4c8a3eac932975bfc3d24aded6e3cec',
  ),
  _tesseractPackage(
    'es',
    'Español',
    'spa',
    1614272,
    '235899923a64f90404966ed2a9363b1570703f91ceaa8bec1df23883d652bcd9',
  ),
  _tesseractPackage(
    'it',
    'Italiano',
    'ita',
    927968,
    '32dfc9a9043f55e0d16ec5d34b3774f2d206e4822b6f306c4be0f58e410bd495',
  ),
  _tesseractPackage(
    'nl',
    'Nederlands',
    'nld',
    471744,
    'f34ffbb572bfb9e8734bf944bfebb5db7d587fd025d05812b69027826164d0fe',
  ),
  _tesseractPackage(
    'pt',
    'Português',
    'por',
    927968,
    '9bb273ec04180a51630259947a4775bac1548aedcd712736da1ffbed8da475da',
  ),
  StudioOcrPackage('tesseract-la', 'Tesseract LSTM Latin (F16)', [
    _paddleDetector,
    (
      name: 'model.gguf',
      source: Uri.https(
        'github.com',
        '/tesseract-ocr/tessdata_best/blob/e12c65a915945e4c28e237a9b52bc4a8f39a0cec/lat.traineddata',
      ),
      bytes: 1872448,
      digest:
          '0896c5d7f7f45714624383ec4b794cc272c1599d6e0fa5dfc989eefe9ba77777',
      asset: 'assets/ocr/tesseract-lat-f16.gguf',
    ),
  ], tesseract: true),
];

abstract class StudioOcrModel extends ChangeNotifier {
  Object? _scanOwner;
  bool get scanReserved => _scanOwner != null;

  bool reserveScan(Object owner) {
    if (scanReserved) return false;
    _scanOwner = owner;
    notifyListeners();
    return true;
  }

  void releaseScan(Object owner) {
    if (!identical(_scanOwner, owner)) return;
    _scanOwner = null;
    notifyListeners();
  }

  Future<void> waitForRecognition() async {}
  bool get available;
  bool get installed;
  bool get mailInstalled => activePackageId != null;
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
  Future<void> recognizePdf({
    required Future<Uint8List> Function() readBytes,
    required String packageId,
    required Iterable<int> pages,
    required Object owner,
    required void Function(int page, String? text) onPage,
    bool forceRaster = false,
  }) => Future.error(UnsupportedError('PDF OCR unavailable'));

  void cancelRecognition(Object owner) {}
}
