import 'package:crisp_diacritics/crisp_diacritics.dart';

/// Greek words with several readings, the most frequent first in ten works from
/// the sources of CrispFolio. An acute stands for the grave, too.
const _readings = [
  'αἴτια αἰτία',
  'ἀκοή ἀκοῇ',
  'ἄλλη ἄλλῃ',
  'ἆρ ἄρ',
  'ἄρα ἆρα',
  'αὗται αὐταί',
  'αὕτη αὐτῇ αὐτή αὑτῇ',
  'γῆ γῇ',
  'δεύτερα δευτέρα',
  'διανοίᾳ διάνοια',
  'διαφορά διάφορα διαφορᾷ',
  'διαφοράς διαφορᾶς',
  'διαφόρων διαφορῶν',
  'εἰμί εἰμι',
  'εἶπε εἰπέ',
  'εἰσί εἰσι',
  'εἰσιν εἰσίν',
  'ἑκάστη ἑκάστῃ',
  'ἑκάτερα ἑκατέρα ἑκατέρᾳ',
  'ἐνεργείᾳ ἐνέργεια',
  'ἑνί ἔνι',
  'ἐπιστημῶν ἐπιστήμων',
  'ἐστι ἔστι ἐστί',
  'ἐστιν ἔστιν ἐστίν',
  'ἕτερα ἑτέρα ἑτέρᾳ',
  'ἡ ἤ ᾖ ᾗ ἦ ἥ',
  'ἦν ἥν ἤν',
  'ἴδια ἰδίᾳ',
  'κοινῇ κοινή',
  'μία μιᾷ',
  'μονάς μόνας',
  'μόνῃ μόνη',
  'ὁ ὅ',
  'οἷα οἵα',
  'οἰκείᾳ οἰκεῖα οἰκεία',
  'ὅλη ὅλῃ',
  'ὅμοια ὁμοία',
  'ὄν ὅν',
  'ὁρᾷ ὅρα',
  'ὅρος ὄρος',
  'ὁρῶν ὅρων ὀρῶν',
  'ὅτε ὁτέ',
  'οὐ οὗ οὔ',
  'οὐδεμία οὐδεμιᾷ',
  'πάντῃ πάντη',
  'πῇ πῃ',
  'ποι ποῖ',
  'ποῖα ποιᾷ ποιά ποία',
  'ποίας ποιᾶς',
  'ποιόν ποῖον',
  'πολλή πολλῇ',
  'ποσόν πόσον',
  'ποτέ ποτε πότε',
  'που ποῦ πού',
  'πρότερα προτέρα προτέρᾳ',
  'πρώτη πρώτῃ',
  'πῶς πως',
  'σε σέ',
  'σοι σοί',
  'σοῦ σου',
  'τέχνη τέχνῃ',
  'τι τί',
  'τινα τινά τίνα',
  'τινας τινάς τίνας',
  'τινες τίνες τινές',
  'τινί τινι τίνι',
  'τινός τινος τίνος',
  'τινῶν τινων τίνων',
  'τις τίς',
  'τισι τισί τίσι',
  'τισιν τισίν τίσιν',
  'τότε τοτέ',
  'ὕλη ὕλῃ',
  'φαμέν φαμεν',
  'φασι φασί',
  'φασιν φασίν',
  'φημί φημι',
  'φής φῄς',
  'φησί φησι',
  'φησίν φησιν',
  'ὧν ὤν',
];

const _marks = {
  MarkKind.greekAccents,
  MarkKind.greekBreathings,
  MarkKind.greekOther,
};

String _bare(String word) => withoutMarks(word, _marks);

final Map<String, List<String>> _byWord = {
  for (final line in _readings)
    if (line.split(' ') case final readings) _bare(readings.first): readings,
};

const _acutes = 'άέήίόύώἄἅἔἕἤἥἴἵὄὅὔὕὤὥᾴῄῴᾔᾕ';
const _graves = 'ὰὲὴὶὸὺὼἂἃἒἓἢἣἲἳὂὃὒὓὢὣᾲῂῲᾒᾓ';

/// Words that lean on the one before them, so that it keeps its acute.
final _enclitic = RegExp(
  r'^\s+(γε|τε|περ|τοι|με|μου|μοι|σε|σου|σοι|ειμι|εστιν?|εσμεν|εισιν?|φημι|'
  r'φησιν?|φαμεν|φασιν?|τις|τι|τιν(α|ος|ι|ες|ων|ας)|τισιν?|ποτε|που|πως|πη)'
  r'(?![\p{L}\p{M}])',
  unicode: true,
);
final _word = RegExp(r"^([\p{Script=Greek}\p{M}]+)(['’ʼ᾽]?)$", unicode: true);
final _wordNext = RegExp(r'^\s+\p{L}', unicode: true);
final _vowel = RegExp('[αεηιουω]');

/// The readings of [word], which stands before [after], as far as its marks
/// allow them. With [graves], the last acute before another word is a grave.
List<String> studioGreekReadings(
  String word,
  String after, {
  bool graves = true,
}) {
  final match = _word.firstMatch(word);
  if (match == null) return const [];
  final letters = match[1]!, bare = _bare(letters);
  final found = _byWord[bare.toLowerCase()];
  if (found == null) return const [];
  final first = bare[0], capital = first != first.toLowerCase();
  // More than the first letter: a heading, which has no marks.
  if (bare.length > 1 && bare.substring(1) != bare.substring(1).toLowerCase()) {
    return const [];
  }
  final grave =
      graves &&
      match[2]!.isEmpty &&
      _wordNext.hasMatch(after) &&
      !_enclitic.hasMatch(
        after.length > 40 ? _bare(after.substring(0, 40)) : _bare(after),
      );
  final out = <String>[];
  for (var reading in found) {
    if (letters != bare && !_fits(letters.toLowerCase(), reading)) continue;
    if (grave && reading != 'τίς' && reading != 'τί') {
      reading = _withGrave(reading);
    }
    if (capital) {
      final upper = reading[0].toUpperCase();
      if (upper.length != 1) continue; // ᾗ would become two letters
      reading = '$upper${reading.substring(1)}';
    }
    out.add('$reading${match[2]}');
  }
  return out;
}

/// Whether [reading] has the breathing and iota subscript of [word].
bool _fits(String word, String reading) {
  const accents = {MarkKind.greekAccents};
  return withoutMarks(word, accents) == withoutMarks(reading, accents);
}

/// [reading] with a grave if its last syllable has the acute.
String _withGrave(String reading) {
  for (var i = reading.length - 1; i >= 0; i--) {
    final at = _acutes.indexOf(reading[i]);
    if (at >= 0) return reading.replaceRange(i, i + 1, _graves[at]);
    if (_vowel.hasMatch(_bare(reading[i]))) break;
  }
  return reading;
}
