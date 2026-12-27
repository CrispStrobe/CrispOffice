import 'package:quds_office_engine/quds_office_engine.dart'
    show withoutOptionalMarks;

/// [text] as the searches in mail compare it: in lower case, and Hebrew, Greek,
/// Arabic and Syriac letters without their marks, so that a name typed without
/// vowel signs finds the one that has them. Accents on Latin letters stay.
String mailSearchText(String text) {
  final letters = withoutOptionalMarks(text).toLowerCase();
  return letters.contains('ς') ? letters.replaceAll('ς', 'σ') : letters;
}

/// SQLite takes a vowel sign for the end of a word, so the indexes hold the
/// letters alone. This finds the rows of older versions that may still have
/// marks: any Greek letter, since one character can be a letter with accents.
const marksGlob =
    '*[\u0370-\u03FF\u1F00-\u1FFF\u0591-\u05C7\uFB1D-\uFB4F\u0610-\u061A'
    '\u0622-\u0626\u0640\u064B-\u065F\u0670\u0671\u06A9\u06CC\u06D6-\u06ED'
    '\u06C0-\u06C2\u06D3\u0711\u0730-\u074A\u08CA-\u08FF]*';
