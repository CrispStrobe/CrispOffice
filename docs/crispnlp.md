# Local language analysis with CrispNLP

In the desktop Word editor, place the cursor in a body or table paragraph, or select a passage within one paragraph. Open **Review → Language analysis → CrispNLP**, choose the language, and select **Download** if needed. Studio retrieves the selected compact GGUF from [cstr/CrispNLP-GGUF](https://huggingface.co/cstr/CrispNLP-GGUF). Check the model card for the MIT licence, corpus credits and limitations.

Choose **Analyze text**. Studio shows predicted parts of speech, grammatical splits where available, dependencies, heads and any detected names. Select the location icon beside a token to return to its original spelling in the document. An edit invalidates earlier results. This is a read-only analysis tool and never applies grammar corrections.

## German suggestions from Georges 1843

Start the [CrispNLP Georges helper](https://github.com/CrispStrobe/CrispEmbed/blob/main/tools/nlp/georges.py) with a prepared local index and Latin BERT files. Run `python3 georges.py serve DIR` from the helper directory. Use only a local service you trust. Office never installs this index automatically.

In the Word editor, select Latin text within one paragraph and choose **Review → Language analysis → CrispNLP → Latin → Inspect Latin offline**. You can also use **Analyze text**. Choose **Send this passage to local Georges 1843 (127.0.0.1)** to send the selection or current paragraph with eligible word positions, lemmas and parts of speech to port 8766. No text is sent while opening or inspecting the paragraph. Editing the text clears the results. Use short passages of at most 16,384 UTF-16 units and 256 eligible words.

A German suggestion appears under its word. Expand it to compare alternatives and see the difference between cosine scores. A larger gap indicates greater separation between the top candidates. It is not a probability. Review labels refer to the transcription only. Check OCR against the page using **Open the scan at ETH Zürich**. This external link opens only on request. Suggestions leave document text and the macron preview unchanged. Ambiguous lemmas, possible proper names flagged by the model, spelling guesses and unclear rankings may produce no result.

The command line offers the same option through `nlp latin --georges`. The output under `georges.results` points into `tokens` by zero-based index. The helper uses UTF-8 byte positions to distinguish repeated words.

```sh
printf 'Deus creavit caelum et terram.' | crispoffice --json nlp latin --georges -
```

To verify the connection against a prepared index containing the reviewed *creo* article, run `CRISPOFFICE_GEORGES_LIVE=1 dart test test/georges_test.dart` in `packages/crispoffice_cli`. Without that opt-in, the tests do not contact the helper.

Source credit goes to Karl Ernst Georges, *Lateinisch-deutsches Handwörterbuch*, Leipzig 1843, [ETH-Bibliothek Zürich, Rar 45845](https://doi.org/10.3931/e-rara-102286). The helper uses this edition’s sense identifiers.

## General Hebrew with vowel points

Select **Hebrew** in **Review → Language analysis → CrispNLP**. The updated helper uses bare spelling internally and returns the original spelling, including niqqud and cantillation. The CLI and desktop use the same model file. [Linux NLP preview 11](https://github.com/CrispStrobe/CrispOffice/releases/tag/nlp-linux-preview-11) · [Benchmark](https://github.com/CrispStrobe/CrispEmbed/blob/main/docs/validation/nlp/hebrew-clitics/README.md#pointed-input-in-general-hebrew)

```sh
bin/crispoffice nlp install -l he
printf '%s\n' 'הַשַּׁעַר הָרִאשׁוֹן בְּבֵאוּר הַתְּשׁוּבָה' | bin/crispoffice --json nlp analyze -l he -
```

## Biblical Hebrew

Choose **Biblical Hebrew** under **Review → Language analysis → CrispNLP** and approve its separate 9 MB download. Then analyze the selected text or paragraph. The default Hebrew model remains listed as **Hebrew**.

From the Linux preview directory, try

```sh
bin/crispoffice nlp install -l he-biblical
printf '%s\n' 'וַיְהִי דְבַר יְהוָה אֶל יוֹנָה' | bin/crispoffice --json nlp analyze -l he-biblical -
```

The [Biblical Hebrew evaluation](https://github.com/CrispStrobe/CrispEmbed/blob/main/docs/validation/nlp/hebrew-biblical/README.md) measured limited stem-tag agreement on pointed Jonah. The model remains experimental. Try the same checkpoint in the [browser demo](https://crispstrobe.github.io/CrispEmbed/nlp/#he-biblical).

### Biblical Hebrew clitics

Choose **Biblical Hebrew (clitics)** in Linux preview 10 or a newer build with support for this checkpoint. The analysis displays the literal pieces of a written word with their predicted parts of speech. The JSON field `segment_pos` corresponds to `segments` in order. Other token fields describe the complete written word. [Training, held-out benchmark and credits](https://github.com/CrispStrobe/CrispEmbed/blob/main/docs/validation/nlp/hebrew-clitics/README.md)

```sh
bin/crispoffice nlp install -l he-biblical-clitics
printf '%s\n' 'וַיְהִ֗י וְלֹא שָׁמַע אֶל דְּבַר יְהוָה' | bin/crispoffice --json nlp analyze -l he-biblical-clitics -
```

### Expanded Biblical Hebrew POS

Choose **Biblical Hebrew (expanded POS)** in Linux preview 9 or a newer build with support for this checkpoint. The model learns from the same 31 books and adds 37,829 labels, including particles and participles. It includes the STEPBible name dictionary. [Training, evaluation and corpus credits](https://github.com/CrispStrobe/CrispEmbed/blob/main/docs/validation/nlp/hebrew-expanded/README.md)

```sh
bin/crispoffice nlp install -l he-biblical-expanded
printf '%s\n' 'וְלֹא שָׁמַע אֶל דְּבַר יְהוָה' | bin/crispoffice --json nlp analyze -l he-biblical-expanded -
```

### 31 books with a proper-name dictionary

Choose **Biblical Hebrew (31 books, names)** in Linux preview 8 or a newer build with dictionary support. This 11 MB option combines the 31-book model with headwords from STEPBible.org and Tyndale House Cambridge under CC BY 4.0. CrispNLP uses the written forms and grammatical labels, omitting definitions and verse references. The download has its own file and checksum. [Benchmark and data credits](https://github.com/CrispStrobe/CrispEmbed/blob/main/docs/validation/nlp/hebrew-names/README.md)

```sh
bin/crispoffice nlp install -l he-biblical-library-names
printf '%s\n' 'וַיְהִי דְבַר יְהוָה אֶל יוֹנָה' | bin/crispoffice --json nlp analyze -l he-biblical-library-names -
```

### 31 books

For biblical passages choose **Biblical Hebrew (31 books)**. This 11 MB option learns from 31 books and uses separate embeddings for additional vowel marks. The [training report](https://github.com/CrispStrobe/CrispEmbed/blob/main/docs/validation/nlp/hebrew-library/README.md) compares both spelling views in five reserved books and documents the MACULA Hebrew and Open Scriptures credits. Its scores cover selected stem classes on supplied words. The previous downloads keep their own cache entries.

```sh
bin/crispoffice nlp install -l he-biblical-library
printf '%s\n' 'וַיְהִי דְבַר יְהוָה אֶל יוֹנָה' | bin/crispoffice --json nlp analyze -l he-biblical-library -
```

### Broader books

Select **Biblical Hebrew (broader books)** to try the separate 9 MB model trained with Genesis, Exodus and 1 Samuel. For the command line, use a build with `he-biblical-broader` in its model catalogue.

```sh
bin/crispoffice nlp install -l he-biblical-broader
printf '%s\n' 'וַיְהִי דְבַר יְהוָה אֶל יוֹנָה' | bin/crispoffice --json nlp analyze -l he-biblical-broader -
```

In the [held-out comparison](https://github.com/CrispStrobe/CrispEmbed/blob/main/docs/validation/nlp/hebrew-broader-books/README.md), coarse agreement rose from 64.38% to 75.59% on pointed Jonah and from 62.85% to 70.62% on pointed Esther. These figures cover selected stem classes on supplied words. Use the general Hebrew checkpoint for modern writing.

## Arabic part-of-speech evidence

The continued Arabic GGUF is the default choice for **Arabic** in the Studio
preview and CLI. On 57 overlap-screened passages it scores 78.01% POS on
matched written spans and 82.18% on matched literal component spans. The two
comparisons use different matched subsets. Use the predicted clitic splits
and POS as reading aids. [Hadith, jurisprudence and modern passage results](https://github.com/CrispStrobe/CrispEmbed/blob/main/docs/validation/nlp/arabic-morph-rerank/README.md#independent-classical-and-modern-passage-audit)

With a helper that supports literal Arabic component POS, Studio shows the clitics and their tags below the written word. In CLI JSON, `segment_pos` pairs with `segments` in order. The written word's `start` and `end` use the editor's UTF-16 offsets. [Shared Arabic fixture and benchmark](https://github.com/CrispStrobe/CrispEmbed/blob/main/docs/validation/nlp/arabic-joint-review/README.md)

## Qurʾanic Arabic

In Studio, open **Review → Language analysis → CrispNLP** and select **Qurʾanic Arabic**. Approve the separate 14 MB download. For general Arabic, choose the standard Arabic model.

```sh
bin/crispoffice nlp install -l ar-tafsir
printf '%s\n' 'إِذَا جَآءَ نَصْرُ ٱللَّهِ وَٱلْفَتْحُ' | bin/crispoffice --json nlp analyze -l ar-tafsir -
```

The [Tafsir Center evaluation](https://github.com/CrispStrobe/CrispEmbed/blob/main/docs/validation/nlp/arabic-tafsir/README.md) measures coarse stem agreement on words from reserved surahs. See the [browser example](https://crispstrobe.github.io/CrispEmbed/nlp/#ar-tafsir).

### Contextual Qurʾanic Arabic

Select **Qurʾanic Arabic (contextual)** in Studio and approve its separate 14 MB download. This optional model (`nlp-ar-v3-tafsir-encoder`) uses a context-adapted encoder and is experimental. **Qurʾanic Arabic** still selects the previous checkpoint and **Arabic** selects the general model.

```sh
bin/crispoffice nlp install -l ar-tafsir-encoder
printf '%s\n' 'إِذَا جَآءَ نَصْرُ ٱللَّهِ وَٱلْفَتْحُ' | bin/crispoffice --json nlp analyze -l ar-tafsir-encoder -
```

See the [CrispEmbed release](https://github.com/CrispStrobe/CrispEmbed/releases/tag/crispnlp-v3-tafsir-encoder) for the held-out comparison and evaluation limitations. Linux preview 5 includes the verified `crisp-ar` helper.

## Linux preview

The [Linux x64 preview](https://github.com/CrispStrobe/CrispOffice/releases/tag/nlp-linux-preview-5) includes the command line, graphical app, neural parser and Arabic verse scanner. Use an Ubuntu 24.04 x86-64 system with AVX2, GTK 3, and libsecret. Compare the archive with the published SHA-256 before extraction. It is unsigned. Keep the unpacked tree intact. Launch the GUI with `bin/crispoffice-desktop` and the CLI with `bin/crispoffice`. Both launchers use the included helpers unless an administrator has configured other paths. Models are downloaded separately.

The [new dependency decoder](https://github.com/CrispStrobe/CrispEmbed/blob/639e6d40d/docs/validation/nlp/trees/README.md) picks a complete tree for the predicted root. Hebrew name suggestions recover more named tokens, with more false positives. Set `CRISPEMBED_NLP_LEGACY_DECODE=1` before launch to reproduce the previous decoder. The POS models are unchanged. Keep suggestions separate from the source text.

This preview uses the [updated Arabic entity decoder](https://github.com/CrispStrobe/CrispEmbed/tree/crispnlp-wasm-v3/docs/validation/nlp/arabic-registers) by default. Try “سافر محمد من دمشق إلى بغداد.” and look for محمد as a person and دمشق and بغداد as places. The decoder finds more names on modern Arabic text, with more false positives. See the [package guide](https://github.com/CrispStrobe/CrispOffice/releases/download/nlp-linux-preview-5/crispnlp-linux.md) for commands and checksums.

### Verify the Linux installation

After extracting the preview, enter the package directory. The verse scanner works offline immediately. The first NLP request needs the corresponding model, available through the desktop download control or the CLI installation commands below.

```sh
printf '%s\n' 'قَلَمٌ # كَتَبَ' | bin/crispoffice linguistics arud -
printf '%s\n' 'Marcus in horto librum legit.' | bin/crispoffice --json nlp analyze -l la -
```

The first command checks the scanner connection. Its short input can be unrecognized as verse. The second returns the original spelling, UTF-16 offsets and predicted grammatical heads. An explicit `CRISPOFFICE_CRISP_AR` or `CRISP_ARUD_EXECUTABLE` setting takes precedence over the package copy.

## Desktop setup

The [Studio binary workflow](../.github/workflows/crispoffice-binaries.yml)
packages the standalone helper beside the executable for Windows x64, macOS
(Apple Silicon and Intel), and Linux x64. No model weights are bundled. Select
**Review → Language analysis → CrispNLP** and install a model. An existing
`CRISPOFFICE_CRISP_AR` override still takes priority. Unset it to use the
bundled copy.

For a separate CLI installation, run the following command on the target
desktop host from the repository root, replacing the last argument with the
directory containing the compiled CLI. Use Python 3.10+, Git, CMake and a C++17
toolchain (Visual Studio with Desktop development with C++ on Windows, Xcode
on macOS). Windows builds target x64.

```sh
python3 tools/proofing/crispnlp_native.py /path/to/cli-directory
```

The [packager](../tools/proofing/crispnlp_native.py) fetches pinned CrispEmbed
and ggml sources, builds a CPU helper, runs an Arabic mood check, and installs
the binary and licence notices. Use `--universal` for both macOS architectures.
For Studio on macOS, the release workflow installs before signing, uses the
child sandbox inheritance entitlements and verifies the ad hoc app signature.
Do not modify a signed app in place. These jobs do not notarize the app or
update existing release downloads.

### Prebuilt Linux helper

On Linux x86-64 with glibc 2.38 and GLIBCXX_3.4.32 or newer, run the
following commands from the repository root to stage the
[standalone release](https://github.com/CrispStrobe/CrispEmbed/releases/tag/crispnlp-v3-classical-frames).
The installer verifies the archive before replacing the helper and licence.
For offline use, add `--archive /path/to/crisp-ar-linux-x64.tar.gz`.

```sh
python3 packages/crisp_language/tool/install_crispnlp_linux.py "$HOME/.local/lib/crispnlp"
export CRISPOFFICE_CRISP_AR="$HOME/.local/lib/crispnlp/crisp-ar"
```

With classical Arabic enabled, Studio identifies the lexical class selected by
the passive, possessive and paired participle rules. A disagreeing neural tag
is displayed separately. CLI JSON retains `pos` and reports the supported
class as `stem_pos`. Existing tabular exports keep the original model tag.

### Building from source

Use a trusted build of [CrispEmbed with v3 support](https://github.com/CrispStrobe/CrispEmbed/tree/7a5d5590206cda1b51da57cf711474a831291434). Build the standalone tool in that checkout.

```sh
git submodule update --init ggml
cmake -S tools/arabic_nlp -B build-nlp -DCMAKE_BUILD_TYPE=Release
cmake --build build-nlp --config Release --target crisp-ar
export CRISPOFFICE_CRISP_AR="$PWD/build-nlp/crisp-ar"
```

Start Studio from the same environment. On Windows set the variable to the full path of `crisp-ar.exe`, usually under `build-nlp\Release`. Packagers can install the executable beside the Studio executable instead. A signed or sandboxed application needs an appropriately packaged helper. Studio never downloads executable code. Web and mobile builds omit this command.

For offline setup, set `CRISPOFFICE_CRISPNLP_MODELS` to an absolute directory and put the files in [Default models](#default-models) directly in it. The default is the `crispnlp` subdirectory of Studio's private data root. Delete the relevant file to remove a model. Choose **Verify and repair** to check an installed model and download a replacement only if verification fails. Studio verifies the replacement before publishing it. Symbolic links are refused. Studio checks the byte count and SHA-256 against its pinned catalogue on download and before every analysis. A different checkpoint with the same filename will fail verification.

Only an explicit download or repair contacts Hugging Face. Analysis sends at most 64 KiB of UTF-8 text through the local helper's standard input. The helper is asked to use the verified model file. Studio converts returned byte offsets to UTF-16 and checks the text again before selection. The engine allows up to 512 surface tokens per sentence. Select shorter passages if a request exceeds the limits or the 45-second timeout.

## Command line

### Choosing a tool

| What you need | Command | Result |
| --- | --- | --- |
| Grammatical analysis of a passage | `nlp analyze` | Experimental POS, dependencies and word splits in five languages |
| German, English or French analysis | `linguistics analyze` | spaCy tokens, lemmas, syntax and available entities |
| Alternative Arabic readings | `linguistics morphology --rank` | CAMeL readings ordered using the context model |
| Language or script | `linguistics detect` or `linguistics convert` | Language ranges or converted text |
| Proofreading or synonyms | `proof check` or `proof thesaurus` | Suggestions for review |

Use [the CLI guide](../packages/crispoffice_cli/README.md) for each engine's installation and flags. POS accuracy does not measure the quality of spelling corrections, names or dependency trees.

### Using the same models as Word

The [CLI](../packages/crispoffice_cli/README.md#local-linguistic-analysis) shares the desktop model directory, verifier and analysis engine. Use `crispoffice nlp models` to inspect the catalogue, `crispoffice nlp install -l ar` to fetch Arabic, then `crispoffice --json nlp analyze -l ar --document report.docx` to analyze the extracted text. The CLI also accepts plain UTF-8 files or stdin. Use `crispoffice nlp install -l ar --repair` to replace a damaged Arabic model. The CLI and Studio use the same catalogue and model checks from `packages/crisp_language`.

## Default models

The CLI and desktop select the same five Q8 models by default. Existing installations may need a one-time download of the selected files. The new [Arabic file](https://huggingface.co/cstr/CrispNLP-GGUF/tree/534282385c96b41eda3925255e86c92f7f6634fc/followup) is a separate download from the previous distilled Arabic model. In a terminal with the standalone `crisp-ar` helper configured, install the five active models and analyze a short sentence.

```sh
for lang in ar he fa la grc; do
    crispoffice nlp install -l "$lang"
done
printf 'وقال الفيلسوف إن العقل جوهر.' | crispoffice --json nlp analyze -l ar -
```

| Language | Default file | Supplied-token POS | Raw span and POS F1 |
| --- | --- | ---: | ---: |
| Arabic | `ar_v3_continued-q8_0.gguf` | 94.79% | 94.75% |
| Ancient Greek | `grc_v3_expanded-q8_0.gguf` | 87.50% | 87.44% |
| Hebrew | `he_v3_distilled-q8_0.gguf` | 91.81% | 90.82% |
| Persian | `fa_v3_distilled-q8_0.gguf` | 93.10% | 93.04% |
| Latin | `la_v3_distilled-q8_0.gguf` | 96.07% | 95.50% |

[Continued training](https://github.com/CrispStrobe/CrispEmbed/releases/tag/crispnlp-v3-continued) improved Arabic POS by 0.82 points on PADT. The Persian follow-up was inconclusive. Greek keeps the expanded model because the new candidate regressed. The improvement over the previous Hebrew variant is uncertain. Only Latin clears 95% here. Review unfamiliar genres separately. See the [paired measurements](https://github.com/CrispStrobe/CrispEmbed/blob/crispnlp-v3-distilled/docs/validation/nlp/distilled/README.md) for the earlier comparison. Run CrispEmbed's `check_apps.py` with the selected files to compare desktop CLI output against native inference.

Model selection is shared by the desktop and CLI. Restart after changing the setting. Older downloads remain available and no analysis starts a download.

| `CRISPNLP_REFINED` | Selection |
| --- | --- |
| Unset | Continued Arabic, expanded Greek and distilled Hebrew, Persian and Latin |
| `2` | Distilled Arabic, Hebrew, Persian and Latin with expanded Greek |
| `1` | Expanded Greek, component Hebrew and the original Arabic, Persian and Latin |
| `0` | Original compact models for all five languages |

Set `CRISPEMBED_ARABIC_NLP=0` to disable the local document pipeline entirely.

## Earlier Greek and Hebrew variants

Set `CRISPNLP_REFINED=1` before starting the desktop app or CLI. Then use the usual model download action. The [separate files](https://huggingface.co/cstr/CrispNLP-GGUF/tree/b077e72a6a20e0814ed8a4982213e0e1cd4d6127/refinement) preserve the original downloads. Set `CRISPNLP_REFINED=0` to return to the original models. Arabic, Persian and Latin are unchanged.

Expanded Greek Q8 scored 87.50% POS on Perseus, up from 85.25%. Hebrew with component supervision scored 91.27% on Knesset, up from 90.62%. The Hebrew improvement remains uncertain. Both are below 95%. See [the paired comparison](https://github.com/CrispStrobe/CrispEmbed/blob/feature/crisp-arabic/docs/validation/nlp/refinement/README.md).

```sh
export CRISPNLP_REFINED=1
crispoffice nlp install -l grc
crispoffice nlp install -l he
printf 'Ὁ παῖς γράφει.' | crispoffice --json nlp analyze -l grc -
printf 'הכנסת דנה בהצעה.' | crispoffice --json nlp analyze -l he -
```

On hosted Linux the compiled commands matched standalone C++ on all 37 sample tokens across five languages with each setting. To repeat the [comparison](https://github.com/CrispStrobe/CrispEmbed/blob/feature/crisp-arabic/tools/nlp/check_apps.py), put the five original Q8 files and both experimental Q8 files in the same model directory. Run the following from the CrispEmbed feature checkout, then repeat with `--original`.

```sh
python tools/nlp/check_apps.py /path/to/crisp-ar /path/to/models /path/to/folio /path/to/crispoffice --refined
```

## Verification

From `packages/quds_office_editor/example` after Flutter package resolution, run the focused tests and check the desktop adapter with the real executable. An empty model directory downloads the standard and optional checkpoints in the second command.

```sh
flutter test test/studio_crispnlp_test.dart test/studio_linguistic_analysis_test.dart
dart run tool/check_crispnlp.dart "$CRISPOFFICE_CRISP_AR" /path/to/compact-models
```

From `packages/crispoffice_cli`, set the two desktop environment variables to absolute paths before running the live test. With both variables present the suite also reads a real DOCX and compares its first token and UTF-16 boundaries with the stdin example.

```sh
dart test test/nlp_test.dart test/linguistics_test.dart test/proof_test.dart
```

For the five-language comparison use [CrispEmbed's desktop replay](https://github.com/CrispStrobe/CrispEmbed/blob/feature/crisp-arabic/tools/nlp/check_apps.py) in a checkout of CrispEmbed. It creates a temporary Folio library and uses existing Q8 files. The hosted Linux run matched all 37 sample tokens across the two commands and the standalone C++ implementation. That check measures agreement between interfaces. The held-out POS results above measure tag quality.

```sh
python tools/nlp/check_apps.py "$CRISPOFFICE_CRISP_AR" "$CRISPOFFICE_CRISPNLP_MODELS" /path/to/folio /path/to/crispoffice
```

### Related tools on Linux CPU

The hosted run exercised the [other CLI providers](../packages/crispoffice_cli/README.md#other-local-language-tools) with their separate data files. German, English and French spaCy returned successful analyses. Camel Morph returned readings with and without contextual ranking. CLD3 identified the English sample. The conversion checks stripped Hebrew points and converted Greek Beta Code. The English and German thesauri returned senses. AyaSpell used its verified Arabic dictionary. Harper's debug library exceeded the 15-second timeout during a concurrent Flutter run and passed in 10 seconds on the idle worker with the same timeout. Prefer an optimized native build for deployment.

To include live proofing cases, set `QUDS_HARPER_TEST_LIBRARY` and `QUDS_HUNSPELL_TEST_LIBRARY` to the respective library paths. Point `QUDS_HUNSPELL_TEST_ROOT` at a data directory with `ayaspell-ar` installed. Run `dart test test/proof_test.dart` from the CLI package. The editor checks are `flutter test test/word_thesaurus*test.dart` from `packages/quds_office_editor`.

## Optional classical Arabic morphology

Use an updated standalone `crisp-ar` with the
[CrispNLP classical pass](https://github.com/CrispStrobe/CrispEmbed/blob/b560cb93e606a50a4aa799c3fed3f889f953c725/docs/classical-arabic.md).
Set `CRISPNLP_CLASSICAL=1`, `CRISPNLP_AR_MANIFEST` to the local CAMeL
morphology manifest and `CRISPNLP_AR_SHA256` to its lowercase SHA-256 digest.
Enable the helper's morphology runtime with `CRISPEMBED_AR_MORPH=1`.
The Arabic GGUF is still needed. The app does not download the morphology bundle.

The desktop analysis dialog shows the selected form, lemma, available root
and morphological category alongside the neural POS. CLI JSON includes
`classical` with the rule identifier on supported tokens. Unset
`CRISPNLP_CLASSICAL` to restore model-only operation. Other languages
ignore this setting.

With classical mode enabled, optionally set `CRISPNLP_AR_ICHKIL` to the
absolute path of [Ichkil 0.3 Q8](https://huggingface.co/cstr/ichkil-GGUF/blob/e34a516ccb4105939ac611bb1b665117f8563358/ichkil-q8_0.gguf).
The desktop and CLI host verify SHA-256
`58512cdcb82777174786fee001cf03a6c81e527369ae2a4328e32a01070f19fd`
before passing the file to the standalone helper. A missing or mismatched
file stops the request. Unset the variable to disable vowel hints. They can
change the selected morphology while the neural POS remains unchanged.
No weights are downloaded by this option.
