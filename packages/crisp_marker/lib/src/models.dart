/// A published model, pinned to one version of its file.
final class MarkerModel {
  const MarkerModel({
    required this.id,
    required this.title,
    required this.language,
    required this.bytes,
    required this.sha256,
    required this.source,
    required this.licence,
    required this.credit,
  });

  final String id, title;

  /// Primary language subtag.
  final String language;
  final int bytes;
  final String sha256;
  final String source;
  final String licence;

  /// Who made it, for the user to see.
  final String credit;
}

/// More of the words come out right than by the rules of `crisp_diacritics`.
/// For Greek and older Hebrew, models are no better than the rules; see
/// README.md.
const arabicMarkerModel = MarkerModel(
  id: 'marks-ichkil',
  title: 'Ichkil 0.3.0, Arabic vowel signs',
  language: 'ar',
  bytes: 7496640,
  sha256: '58512cdcb82777174786fee001cf03a6c81e527369ae2a4328e32a01070f19fd',
  source:
      'https://huggingface.co/cstr/ichkil-GGUF/resolve/'
      'e34a516ccb4105939ac611bb1b665117f8563358/ichkil-q8_0.gguf',
  licence: 'MIT',
  credit: 'Ichkil 0.3.0 by Maaouia BenHamed',
);

/// For modern Hebrew. It makes more mistakes in the Bible than the rules.
const hebrewMarkerModel = MarkerModel(
  id: 'marks-nakdimon',
  title: 'Nakdimon 2.0.0, modern Hebrew points',
  language: 'he',
  bytes: 15820192,
  sha256: '1a0e012a1fa14826426d8df488f4b3e418024cbfe5eebc9e7952e3ffbad6f5ef',
  source:
      'https://huggingface.co/cstr/nakdimon-GGUF/resolve/'
      '0d2ec27da3e5bf3d6d089677f47b925c7dcab85e/nakdimon-f16.gguf',
  licence: 'MIT',
  credit: 'Nakdimon 2.0.0 by Elazar Gershuni and Yuval Pinter',
);

const markerModels = [arabicMarkerModel, hebrewMarkerModel];
