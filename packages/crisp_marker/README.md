# crisp_marker

Adds vowel signs to Arabic and points to modern Hebrew with small neural models
in the GGUF format of [CrispEmbed](https://github.com/CrispStrobe/CrispEmbed).
Pure Dart: no native library, and in browsers a small WebAssembly module does
the arithmetic. Letters and marks that are in the text stay as they are.

```dart
final marker = Marker.read(bytes); // of the file of arabicMarkerModel
final marked = applyChanges(text, marker.changes(text));
```

`steps` marks many texts and lets a page draw in between. The models are not in
this repository; `src/models.dart` names their files with length and SHA-256.

## Models or rules

Words with all marks right, on texts that neither was trained on, as far as
their authors say. Rules are those of
[`crisp_diacritics`](../crisp_diacritics), version 0.2.0. Measured with
`tools/diacritics/score.py` of CrispEmbed.

| Text | Words | Rules | Model |
|---|---:|---:|---:|
| Arabic news (CATT) | 11,236 | 74.6 % | **88.9 %** (Ichkil) |
| Arabic WikiNews | 17,001 | 78.9 % | **88.2 %** (Ichkil) |
| Modern Hebrew, Dicta test texts | 6,123 | 76.9 % | **91.3 %** (Nakdimon) |
| Modern Hebrew, Nakdimon test texts | 20,816 | 83.7 % | **90.5 %** (Nakdimon) |
| Mishnah, six tractates | 14,085 | 79.2 % | 80.7 % (older-hebrew-points) |
| Greek, two works of Euripides and Xenophon | 15,604 | 92.4 % | 92.2 % (ancient-greek-accents) |

For Greek and older Hebrew a download would bring nothing, so that only the two
models that are better are offered. The Bible is no test, as the rules contain
all of it. The rules may have seen parts of the Mishnah.

A model marks 100 to 200 words in a second in each isolate; the rules are far
faster.

## Origin

`gguf.dart`, `kernel*.dart`, `layers.dart` and `marker.dart` come from
`folio_translate` in [CrispFolio](https://github.com/CrispStrobe/CrispFolio)
(MIT). There, `kernel_code.dart` is built and tested. The tiny models in
`test/fixtures` have random weights, and `marker.json` holds what PyTorch makes
of them.

- Ichkil 0.3.0 by Maaouia BenHamed, MIT
- Nakdimon 2.0.0 by Elazar Gershuni and Yuval Pinter, MIT
