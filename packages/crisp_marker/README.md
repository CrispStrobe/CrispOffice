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
[`crisp_diacritics`](../crisp_diacritics) as of 25 December 2026. Measured with
`tools/diacritics/score.py` of CrispEmbed.

| Text | Words | Rules | Model |
|---|---:|---:|---:|
| Arabic news (CATT) | 11,236 | 74.6 % | **88.9 %** (Ichkil) |
| Arabic WikiNews | 17,001 | 78.9 % | **88.2 %** (Ichkil) |
| Modern Hebrew, Dicta test texts | 6,123 | 77.0 % | **91.3 %** (Nakdimon) |
| Modern Hebrew, Nakdimon test texts | 20,816 | 83.7 % | **90.5 %** (Nakdimon) |
| Mishnah, six tractates | 14,085 | 80.4 % | 80.7 % (older-hebrew-points) |
| Greek, two works of Euripides and Xenophon | 15,604 | 92.4 % | 92.2 % (ancient-greek-accents) |

For Greek and older Hebrew a download would bring nothing, so that only the two
models that are better are offered. The Bible is no test, as the rules contain
all of it. The rules may have seen parts of the Mishnah.

A model marks 100 to 200 words in a second in each isolate; the rules are far
faster.

## Doubtful words

`steps(…, onWord: …)` also tells each word with a second reading and how sure
the model is at the letter where it is least sure. `isDoubtful` is below 0.8, a
limit that was chosen on these same texts. On the first 5,100 to 6,000 words of the texts:

| Text | Doubtful words | Wrong among them | Share of all wrong words | Second reading right where the first is wrong |
|---|---:|---:|---:|---:|
| Arabic news (CATT) | 17.6 % | 36.6 % | 59.9 % | 47.2 % |
| Classical Arabic | 9.1 % | 30.3 % | 75.4 % | 63.8 % |
| Modern Hebrew, Dicta test texts | 15.9 % | 44.4 % | 78.2 % | 35.9 % |
| Modern Hebrew, Nakdimon test texts | 12.9 % | 45.7 % | 74.9 % | 41.2 % |

This finds more than showing the words where rules and model differ: with as
many words shown, 72 instead of 51 % of the wrong words in the news and 88
instead of 70 % in the Dicta texts. The product over all letters of a word is
worse for Arabic (64 % in the news). The rules' reading as a third choice would
be right for only 5 to 14 % of the wrong words shown, so it is not offered.
`tool/doubts.dart` writes the words of a file with these numbers.

## Origin

`gguf.dart`, `kernel*.dart`, `layers.dart` and `marker.dart` come from
`folio_translate` in [CrispFolio](https://github.com/CrispStrobe/CrispFolio)
(MIT). There, `kernel_code.dart` is built and tested. The tiny models in
`test/fixtures` have random weights, and `marker.json` holds what PyTorch makes
of them.

- Ichkil 0.3.0 by Maaouia BenHamed, MIT
- Nakdimon 2.0.0 by Elazar Gershuni and Yuval Pinter, MIT
