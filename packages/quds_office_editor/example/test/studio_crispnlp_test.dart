import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crisp_language/crispnlp.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_crispnlp_dialog.dart';

const _word = 'وقال';
String _response({int start = 0, int head = 0}) => jsonEncode({
  'text': _word,
  'tokens': [
    {
      'text': _word,
      'start': start,
      'end': 8,
      'pos': 'VERB',
      'dep': 'root',
      'head': head,
      'segments': ['و', 'قال'],
    },
  ],
  'entities': <Object>[],
});

final class _Host implements CrispNlpHost {
  final answer = Completer<CrispNlpResult>();
  String? input;
  CrispNlpModel? modelUsed;
  bool ready = false;
  bool closed = false;
  @override
  bool get available => true;
  @override
  bool installed(CrispNlpModel model) => ready;
  @override
  Future<void> install(CrispNlpModel model) async {
    ready = true;
  }

  @override
  Future<CrispNlpResult> analyze(CrispNlpModel model, String text) {
    input = text;
    modelUsed = model;
    return answer.future;
  }

  @override
  void close() {
    closed = true;
  }
}

Future<WordEditorController> _start(WidgetTester tester, _Host host) async {
  final controller = WordEditorController(
    document: WmlDocument(
      sections: [
        WmlSection(
          blocks: [
            WmlParagraph(inlines: [WmlRun(text: '😀 $_word')]),
          ],
        ),
      ],
    )..proofingLanguage = 'ar',
    config: const OfficeSurfaceConfig(autofocus: false),
  );
  addTearDown(controller.dispose);
  controller.documentCaret
    ..paragraphIndex = 0
    ..selectionAnchorParagraph = 0
    ..selectionAnchor = 3
    ..logicalIndex = 7;
  await tester.pumpWidget(
    MaterialApp(
      home: StudioCrispNlpDialog(controller: controller, host: host),
    ),
  );
  await tester.tap(find.text('Download'));
  await tester.pumpAndSettle();
  expect(host.input, isNull);
  await tester.tap(find.text('Analyze text'));
  await tester.pump();
  expect(host.input, _word);
  return controller;
}

void main() {
  test('the immutable model URLs match the language and variant', () {
    expect(
      CrispNlpModel.values.map((m) => m.code),
      unorderedEquals([
        'ar',
        'he',
        'fa',
        'grc',
        'la',
        'he-biblical',
        'he-biblical-broader',
        'he-biblical-library',
        'he-biblical-library-names',
        'he-biblical-expanded',
        'he-biblical-clitics',
        'ar-tafsir',
        'ar-tafsir-encoder',
      ]),
    );
    for (final model in CrispNlpModel.values) {
      expect(model.uri.host, 'huggingface.co');
      expect(
        model.uri.path,
        matches(RegExp(r'^/cstr/CrispNLP-GGUF/resolve/[0-9a-f]{40}/')),
      );
      if (model == CrispNlpModel.tafsirArabic) {
        expect(model.uri.pathSegments.last, 'ar_v3_tafsir-mixed.gguf');
        expect(model.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
        continue;
      }
      if (model == CrispNlpModel.tafsirArabicEncoder) {
        expect(model.uri.pathSegments.last, 'ar_v3_tafsir-encoder-mixed.gguf');
        expect(model.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
        continue;
      }
      final variant = model == CrispNlpModel.biblicalHebrew
          ? 'biblical'
          : model == CrispNlpModel.broaderBiblicalHebrew
          ? 'biblical-broader'
          : model == CrispNlpModel.libraryBiblicalHebrew
          ? 'biblical-library'
          : model == CrispNlpModel.namesBiblicalHebrew
          ? 'biblical-library-names'
          : model == CrispNlpModel.expandedBiblicalHebrew
          ? 'biblical-expanded'
          : model == CrispNlpModel.cliticBiblicalHebrew
          ? 'biblical-clitics'
          : switch (Platform.environment['CRISPNLP_REFINED']) {
              '0' => null,
              '1' => const {'grc': 'expanded', 'he': 'components'}[model.code],
              '2' => const {
                'grc': 'expanded',
                'he': 'distilled',
                'fa': 'distilled',
                'la': 'distilled',
                'ar': 'distilled',
              }[model.code],
              _ => const {
                'grc': 'expanded',
                'he': 'distilled',
                'fa': 'distilled',
                'la': 'distilled',
                'ar': 'continued',
              }[model.code],
            };
      expect(
        model.uri.pathSegments.last,
        '${model.language}_v3_${variant ?? "md"}-q8_0.gguf',
      );
      expect(model.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
    }
  });

  for (final (chosen, source) in [
    (CrispNlpModel.biblicalHebrew, 'וַיְהִי דְבַר יְהוָה'),
    (CrispNlpModel.broaderBiblicalHebrew, 'וַיְהִי בִּימֵי אֲחַשְׁוֵרוֹשׁ'),
    (CrispNlpModel.libraryBiblicalHebrew, 'וַיְהִי בִּימֵי אֲחַשְׁוֵרוֹשׁ'),
    (CrispNlpModel.namesBiblicalHebrew, 'וַיְהִי בִּימֵי אֲחַשְׁוֵרוֹשׁ'),
    (CrispNlpModel.expandedBiblicalHebrew, 'וְלֹא שָׁמַע אֶל דְּבַר יְהוָה'),
    (
      CrispNlpModel.cliticBiblicalHebrew,
      'וַיְהִ֗י וְלֹא שָׁמַע אֶל דְּבַר יְהוָה',
    ),
    (CrispNlpModel.tafsirArabic, 'إِذَا جَآءَ نَصْرُ ٱللَّهِ وَٱلْفَتْحُ'),
    (
      CrispNlpModel.tafsirArabicEncoder,
      'إِذَا جَآءَ نَصْرُ ٱللَّهِ وَٱلْفَتْحُ',
    ),
  ]) {
    testWidgets('Studio can select and analyze ${chosen.label}', (
      tester,
    ) async {
      final host = _Host();
      final controller = WordEditorController(
        document: WmlDocument(
          sections: [
            WmlSection(
              blocks: [
                WmlParagraph(inlines: [WmlRun(text: source)]),
              ],
            ),
          ],
        )..proofingLanguage = chosen.language,
        config: const OfficeSurfaceConfig(autofocus: false),
      );
      addTearDown(controller.dispose);
      controller.documentCaret
        ..paragraphIndex = 0
        ..logicalIndex = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StudioCrispNlpDialog(controller: controller, host: host),
        ),
      );
      await tester.tap(find.byKey(const Key('crispnlp-language')));
      await tester.pumpAndSettle();
      final option = find.text(chosen.label).last;
      await tester.ensureVisible(option);
      await tester.pumpAndSettle();
      await tester.tap(option);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Analyze text'));
      await tester.pump();
      expect(host.modelUsed, chosen);
      expect(host.input, source);
      if (chosen == CrispNlpModel.cliticBiblicalHebrew) {
        final word = source.split(' ').first;
        host.answer.complete(
          decodeCrispNlp(
            source,
            jsonEncode({
              'text': source,
              'tokens': [
                {
                  'text': word,
                  'start': 0,
                  'end': utf8.encode(word).length,
                  'pos': 'VERB',
                  'dep': 'root',
                  'head': 0,
                  'segments': ['וַ', word.substring(2)],
                  'segment_pos': ['CCONJ', 'VERB'],
                },
              ],
              'entities': <Object>[],
            }),
          ),
        );
      } else {
        host.answer.complete((tokens: <CrispNlpToken>[], entities: <String>[]));
      }
      await tester.pumpAndSettle();
      if (chosen == CrispNlpModel.cliticBiblicalHebrew) {
        expect(
          find.textContaining('וַ (CCONJ) + יְהִ֗י (VERB)'),
          findsOneWidget,
        );
      }
    });
  }

  test('a corrupt installation fails before starting any executable', () async {
    final root = await Directory.systemTemp.createTemp('crispnlp-test');
    addTearDown(() => root.delete(recursive: true));
    const model = CrispNlpModel.greek;
    final host = NativeCrispNlpHost(
      directory: root,
      executable: Platform.resolvedExecutable,
    );
    addTearDown(host.close);
    await File('${root.path}/${model.filename}').writeAsString('invalid');
    await expectLater(host.analyze(model, 'ὁ'), throwsFormatException);
  });

  test(
    'repeated tokens and supplementary characters use exact byte offsets',
    () {
      const text = '😀 אב אב';
      final output = decodeCrispNlp(
        text,
        jsonEncode({
          'text': text,
          'tokens': [
            for (final index in [0, 5, 10])
              {
                'start': index,
                'end': index + 4,
                'text': index == 0 ? '😀' : 'אב',
                'pos': 'NOUN',
                'dep': 'obj',
                'head': 1,
                'segments': <String>[],
              },
          ],
          'entities': [
            {'start': 10, 'end': 14, 'label': 'PER'},
          ],
        }),
      );
      expect(output.tokens.last.start, 6);
      expect(output.tokens.last.end, 8);
      expect(output.entities.single, 'אב (PER)');
      expect(
        () => decodeCrispNlp(_word, _response(start: 1)),
        throwsFormatException,
      );
      expect(
        () => decodeCrispNlp(_word, _response(head: 1)),
        throwsFormatException,
      );
      expect(
        () => decodeCrispNlp('changed', _response()),
        throwsFormatException,
      );
    },
  );

  testWidgets('only analyzes on request and reveals the exact source token', (
    tester,
  ) async {
    final host = _Host();
    final controller = await _start(tester, host);
    host.answer.complete(decodeCrispNlp(_word, _response()));
    await tester.pumpAndSettle();
    expect(find.textContaining('VERB'), findsOneWidget);
    expect(find.textContaining('و + قال'), findsOneWidget);
    await tester.tap(find.byTooltip('Select token in document'));
    await tester.pump();
    expect(controller.documentCaret.normalizedRange.startIdx, 3);
    expect(controller.documentCaret.normalizedRange.endIdx, 7);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(host.closed, isTrue);
  });

  testWidgets('late analysis cannot replace a changed paragraph', (
    tester,
  ) async {
    final host = _Host();
    final controller = await _start(tester, host);
    controller.insertText('جديد');
    host.answer.complete(decodeCrispNlp(_word, _response()));
    await tester.pumpAndSettle();
    expect(find.textContaining('VERB'), findsNothing);
    expect(find.byKey(const Key('crispnlp-status')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
