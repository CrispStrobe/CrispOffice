import 'dart:io';

final _setting = Platform.environment['CRISPNLP_REFINED'];
final useDistilledNlp = _setting == '2';
final useRefinedNlp = _setting == '1' || useDistilledNlp;
