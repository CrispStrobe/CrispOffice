import 'dart:io';

final _setting = Platform.environment['CRISPNLP_REFINED'];
// Preserve the two older catalogs as explicit compatibility choices.
final useRefinedNlp = _setting != '0';
final useDistilledNlp = useRefinedNlp && _setting != '1';
