import 'dart:async';
import 'dart:convert';

import 'package:crispoffice_credentials/crispoffice_credentials.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_assistant_client.dart';
import 'package:quds_office_studio/studio_assistant_panel.dart';
import 'package:quds_office_studio/studio_assistant_settings.dart';
import 'package:quds_office_studio/studio_recent_files.dart';
import 'package:quds_office_studio/studio_ribbon_preferences.dart';
import 'package:quds_office_studio/studio_settings.dart';
import 'package:quds_office_studio/studio_strings.dart';
import 'package:quds_office_studio/studio_window.dart';
import 'package:quds_office_studio/suite_workspace.dart';

const _settings = AssistantSettings(model: 'test-writing-model');

http.Response _answer(String text) => http.Response(
  jsonEncode({
    'choices': [
      {
        'message': {'role': 'assistant', 'content': text},
        'finish_reason': 'stop',
      },
    ],
    'usage': {'prompt_tokens': 10, 'completion_tokens': 6, 'total_tokens': 16},
  }),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

WordEditorController _controller({bool selected = true}) {
  final document = WmlDocument.empty(text: 'Before old after');
  document.sections.single.blocks.add(
    WmlParagraph(inlines: [WmlRun(text: 'PRIVATE_UNSELECTED_PARAGRAPH')]),
  );
  final controller = WordEditorController(document: document);
  controller.proofing.enabled = false;
  controller.caret
    ..paragraphIndex = 0
    ..logicalIndex = 10
    ..selectionAnchorParagraph = 0
    ..selectionAnchor = selected ? 7 : 10;
  return controller;
}

class _PanelFixture {
  _PanelFixture(this.controller, this.client, this.store, this.requests);

  final WordEditorController controller;
  final StudioAssistantClient client;
  final StudioAssistantSettingsStore store;
  final List<http.Request> requests;
  final Object documentId = Object();

  Widget app({
    WordEditorController? activeController,
    Object? activeDocumentId,
    bool canMutate = true,
    StudioLanguage language = StudioLanguage.en,
    double width = 400,
  }) => MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topRight,
        child: SizedBox(
          width: width,
          child: StudioAssistantPanel(
            controller: activeController ?? controller,
            documentId: activeDocumentId ?? documentId,
            documentName: 'Writing.docx',
            canMutate: canMutate,
            language: language,
            client: client,
            settingsStore: store,
            onClose: () {},
          ),
        ),
      ),
    ),
  );
}

Future<_PanelFixture> _fixture(
  WidgetTester tester,
  Future<http.Response> Function(http.Request) respond, {
  bool selected = true,
  AssistantSettings settings = _settings,
  Future<SecureStorage> Function()? credentials,
}) async {
  final requests = <http.Request>[];
  final client = StudioAssistantClient(
    createClient: () => MockClient((request) {
      requests.add(request);
      return respond(request);
    }),
  );
  final secrets = InMemorySecureStorage();
  final store = StudioAssistantSettingsStore(
    settingsBackend: MemoryStudioSettingsBackend(),
    credentials: credentials ?? () async => secrets,
  );
  await store.save(settings);
  if (settings.usesApiKey) {
    await store.saveApiKey(settings, 'widget-test-secret');
  }
  final controller = _controller(selected: selected);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    client.dispose();
    controller.dispose();
  });
  return _PanelFixture(controller, client, store, requests);
}

Future<void> _tap(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      100,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('assistant-conversation')),
        matching: find.byType(Scrollable),
      ),
    );
  }
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _send(
  WidgetTester tester,
  String prompt, {
  bool pending = false,
}) async {
  await tester.enterText(
    find.byKey(const ValueKey('assistant-prompt')),
    prompt,
  );
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('assistant-send')));
  if (pending) {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
  } else {
    await tester.pumpAndSettle();
  }
}

Future<void> _conversationEnd(WidgetTester tester) async {
  final scroll = tester
      .widget<ListView>(find.byKey(const ValueKey('assistant-conversation')))
      .controller!;
  scroll.jumpTo(scroll.position.maxScrollExtent);
  await tester.pumpAndSettle();
}

Future<void> _hostFrames(WidgetTester tester) async {
  // The actual document canvas keeps its caret ticker running while focused.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Map<String, Object?> _payload(http.Request request) =>
    jsonDecode(request.body) as Map<String, Object?>;

List<Map<String, Object?>> _messages(http.Request request) =>
    (_payload(request)['messages']! as List<Object?>)
        .cast<Map<String, Object?>>();

Map<String, Object?> _requestContent(http.Request request) =>
    jsonDecode(_messages(request).last['content']! as String)
        as Map<String, Object?>;

List<String> _text(WordEditorController controller) => [
  for (final paragraph in controller.document.paragraphs) paragraph.text,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('discloses the actual endpoint and AI limitations before sending', (
    tester,
  ) async {
    final fixture = await _fixture(
      tester,
      (_) async => _answer('Check this answer.'),
      settings: const AssistantSettings(
        providerId: 'nebius',
        baseUrl: 'https://gateway.example:8443/project-a/v1/',
        model: 'test-writing-model',
      ),
    );
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();

    expect(fixture.requests, isEmpty);
    expect(
      find
          .text(
            'This AI model can give wrong facts or invented references. Check answers before applying or sharing.',
          )
          .hitTestable(),
      findsOneWidget,
    );
    expect(
      find
          .text(
            'Your message, context, and recent conversation go to https://gateway.example:8443.',
          )
          .hitTestable(),
      findsOneWidget,
    );
    expect(find.textContaining('widget-test-secret'), findsNothing);
    expect(find.textContaining('go to Nebius'), findsNothing);

    await _send(tester, 'Write one sentence.');

    expect(
      fixture.requests.single.url,
      Uri.parse('https://gateway.example:8443/project-a/v1/chat/completions'),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a selection rewrite is previewed before one undoable edit', (
    tester,
  ) async {
    final fixture = await _fixture(
      tester,
      (_) async => _answer('New\nparagraph'),
    );
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    expect(fixture.requests, isEmpty);
    await _tap(tester, 'assistant-task-improve');
    await tester.tap(find.byKey(const ValueKey('assistant-send')));
    await tester.pumpAndSettle();

    expect(fixture.requests, hasLength(1));
    final request = fixture.requests.single;
    final content = _requestContent(request);
    expect(content['task'], 'improve');
    expect(
      (content['documentContext']! as Map<String, Object?>)['text'],
      'old',
    );
    expect(request.body, isNot(contains('PRIVATE_UNSELECTED_PARAGRAPH')));
    expect(request.body, isNot(contains('widget-test-secret')));
    expect(_payload(request).containsKey('tools'), isFalse);
    expect(request.headers['authorization'], 'Bearer widget-test-secret');
    expect(_text(fixture.controller), [
      'Before old after',
      'PRIVATE_UNSELECTED_PARAGRAPH',
    ]);
    expect(fixture.controller.canUndo, isFalse);
    expect(fixture.controller.isDirty, isFalse);

    await _tap(tester, 'assistant-replace-0');
    expect(
      find.byKey(const ValueKey('assistant-edit-preview')),
      findsOneWidget,
    );
    expect(find.text('Original selection'), findsOneWidget);
    expect(_text(fixture.controller).first, 'Before old after');
    await _tap(tester, 'assistant-apply-edit');

    expect(_text(fixture.controller), [
      'Before New',
      'paragraph after',
      'PRIVATE_UNSELECTED_PARAGRAPH',
    ]);
    expect(fixture.controller.isDirty, isTrue);
    fixture.controller.undo();
    await tester.pumpAndSettle();
    expect(_text(fixture.controller), [
      'Before old after',
      'PRIVATE_UNSELECTED_PARAGRAPH',
    ]);
    expect(fixture.controller.canUndo, isFalse);
    fixture.controller.redo();
    await tester.pumpAndSettle();
    expect(_text(fixture.controller).take(2), [
      'Before New',
      'paragraph after',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'canceling an edit preview leaves the document and undo unchanged',
    (tester) async {
      final fixture = await _fixture(
        tester,
        (_) async => _answer('replacement'),
      );
      await tester.pumpWidget(fixture.app());
      await tester.pumpAndSettle();
      await _send(tester, 'Improve the selection');
      await _tap(tester, 'assistant-replace-0');
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(_text(fixture.controller).first, 'Before old after');
      expect(fixture.controller.isDirty, isFalse);
      expect(fixture.controller.canUndo, isFalse);
      expect(
        find.byKey(const ValueKey('assistant-edit-preview')),
        findsNothing,
      );
    },
  );

  testWidgets('a manual edit during preview rejects the stale response', (
    tester,
  ) async {
    final fixture = await _fixture(
      tester,
      (_) async => _answer('AI replacement'),
    );
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    await _send(tester, 'Improve the selection');
    await _tap(tester, 'assistant-replace-0');
    fixture.controller.insertText('manual change');
    await tester.pump();
    await _tap(tester, 'assistant-apply-edit');

    expect(_text(fixture.controller).first, 'Before manual change after');
    await _conversationEnd(tester);
    expect(find.byKey(const ValueKey('assistant-error')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('assistant-error'))).data,
      contains('changed'),
    );
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const ValueKey('assistant-replace-0')),
          )
          .onPressed,
      isNull,
    );
    fixture.controller.undo();
    expect(_text(fixture.controller).first, 'Before old after');
    expect(fixture.controller.canUndo, isFalse);
  });

  testWidgets('stopping a request discards a late response without edits', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    final fixture = await _fixture(tester, (_) => pending.future);
    addTearDown(() {
      if (!pending.isCompleted) pending.complete(_answer('late reply'));
    });
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    await _send(tester, 'Improve the selection', pending: true);
    expect(fixture.requests, hasLength(1));
    await tester.tap(find.byKey(const ValueKey('assistant-stop')));
    await tester.pumpAndSettle();
    pending.complete(_answer('late reply'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('assistant-response-0')), findsNothing);
    await _conversationEnd(tester);
    expect(find.text('Request stopped.'), findsOneWidget);
    expect(_text(fixture.controller).first, 'Before old after');
    expect(fixture.controller.canUndo, isFalse);
    expect(find.byKey(const ValueKey('assistant-send')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching documents drops the old request and conversation', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    final fixture = await _fixture(tester, (_) => pending.future);
    addTearDown(() {
      if (!pending.isCompleted) pending.complete(_answer('old document reply'));
    });
    final nextController = _controller();
    addTearDown(nextController.dispose);
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    await _send(tester, 'Summarize this document', pending: true);
    await tester.pumpWidget(
      fixture.app(activeController: nextController, activeDocumentId: Object()),
    );
    await tester.pumpAndSettle();
    pending.complete(_answer('old document reply'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('assistant-response-0')), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('assistant-prompt')))
          .controller!
          .text,
      isEmpty,
    );
    expect(fixture.controller.canUndo, isFalse);
    expect(nextController.canUndo, isFalse);
    expect(_text(nextController).first, 'Before old after');
    expect(tester.takeException(), isNull);
  });

  testWidgets('read-only mode allows answers and disables document actions', (
    tester,
  ) async {
    final fixture = await _fixture(
      tester,
      (_) async => _answer('A clear answer.'),
    );
    await tester.pumpWidget(fixture.app(canMutate: false));
    await tester.pumpAndSettle();
    await _send(tester, 'Explain the selection');

    expect(find.byKey(const ValueKey('assistant-response-0')), findsOneWidget);
    for (final key in ['assistant-replace-0', 'assistant-insert-0']) {
      expect(
        tester.widget<OutlinedButton>(find.byKey(ValueKey(key))).onPressed,
        isNull,
      );
    }
    expect(_text(fixture.controller).first, 'Before old after');
    expect(fixture.controller.canUndo, isFalse);
  });

  testWidgets('no-context mode also clears old conversation before sending', (
    tester,
  ) async {
    final fixture = await _fixture(
      tester,
      (_) async => _answer('PREVIOUS_RESPONSE_PRIVATE_CONTEXT'),
    );
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    await _send(tester, 'Rewrite my selection');
    await tester.tap(find.byKey(const ValueKey('assistant-context-selection')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No document context').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('assistant-response-0')), findsNothing);
    await _send(tester, 'Write a paragraph about trees');

    expect(fixture.requests, hasLength(2));
    final request = fixture.requests.last;
    expect(_messages(request), hasLength(2));
    expect(_requestContent(request).containsKey('documentContext'), isFalse);
    expect(request.body, isNot(contains('PRIVATE_UNSELECTED_PARAGRAPH')));
    expect(request.body, isNot(contains('PREVIOUS_RESPONSE_PRIVATE_CONTEXT')));
    expect(request.body, isNot(contains('Before old after')));
  });

  testWidgets(
    'a collapsed cursor uses document context and previews insertion',
    (tester) async {
      final fixture = await _fixture(
        tester,
        (_) async => _answer(' inserted'),
        selected: false,
      );
      await tester.pumpWidget(fixture.app());
      await tester.pumpAndSettle();
      await _send(tester, 'Continue this thought');
      final context =
          _requestContent(fixture.requests.single)['documentContext']!
              as Map<String, Object?>;
      expect(context['scope'], 'document');
      expect(context['text'], 'Before old after\nPRIVATE_UNSELECTED_PARAGRAPH');
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('assistant-replace-0')),
            )
            .onPressed,
        isNull,
      );
      await _tap(tester, 'assistant-insert-0');
      expect(_text(fixture.controller).first, 'Before old after');
      await _tap(tester, 'assistant-apply-edit');

      expect(_text(fixture.controller).first, 'Before old inserted after');
      fixture.controller.undo();
      expect(_text(fixture.controller).first, 'Before old after');
      expect(fixture.controller.canUndo, isFalse);
    },
  );

  testWidgets('keyless Ollama sends without opening the credential vault', (
    tester,
  ) async {
    var credentialCalls = 0;
    final fixture = await _fixture(
      tester,
      (_) async => _answer('A locally generated answer.'),
      settings: const AssistantSettings(
        providerId: 'ollama',
        model: 'local-model',
      ),
      credentials: () async {
        credentialCalls++;
        throw StateError('The credential vault is locked.');
      },
    );
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    expect(credentialCalls, 0);
    await _send(tester, 'Improve this selection');

    expect(credentialCalls, 0);
    expect(fixture.requests, hasLength(1));
    expect(
      fixture.requests.single.url.toString(),
      'http://localhost:11434/v1/chat/completions',
    );
    expect(
      fixture.requests.single.headers.containsKey('authorization'),
      isFalse,
    );
    expect(find.byKey(const ValueKey('assistant-response-0')), findsOneWidget);
    expect(fixture.controller.canUndo, isFalse);
  });

  for (final language in [StudioLanguage.de, StudioLanguage.ar]) {
    testWidgets('panel and answer fit a 320 pixel window in ${language.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = await _fixture(
        tester,
        (_) async => _answer(
          language == StudioLanguage.ar
              ? 'هذه إجابة عربية واضحة.'
              : 'Ein hilfreicher Vorschlag für die Verständigung.',
        ),
      );
      await tester.pumpWidget(fixture.app(language: language, width: 320));
      await tester.pumpAndSettle();
      await _send(tester, 'Summarize this passage');

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('assistant-send')).hitTestable(),
        findsOneWidget,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('assistant-replace-0')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('assistant-replace-0')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Studio exposes a document assistant and creates no client on launch',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1000));
      final supported = StudioWindow.supported;
      StudioWindow.supported = false;
      final preferences = StudioRibbonPreferences(persist: false);
      final secrets = InMemorySecureStorage();
      final store = StudioAssistantSettingsStore(
        settingsBackend: MemoryStudioSettingsBackend(),
        credentials: () async => secrets,
      );
      await store.save(_settings);
      await store.saveApiKey(_settings, 'workspace-test-key');
      var clientsCreated = 0;
      var requests = 0;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        preferences.dispose();
        StudioWindow.supported = supported;
        await tester.binding.setSurfaceSize(null);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: SuiteWorkspace(
            initialWord: (
              name: 'Report.docx',
              document: WmlDocument.empty(text: 'A report to review.'),
            ),
            ribbonPreferences: preferences,
            settingsStore: StudioSettingsStore(
              backend: MemoryStudioSettingsBackend(),
            ),
            recentFiles: StudioRecentFiles(MemoryStudioSettingsBackend()),
            assistantSettingsStore: store,
            assistantClientFactory: () {
              clientsCreated++;
              return StudioAssistantClient(
                createClient: () => MockClient((_) async {
                  requests++;
                  return _answer('The report is about a review.');
                }),
              );
            },
          ),
        ),
      );
      await tester.pump();
      final controller = tester
          .widget<QudsWordEditor>(find.byType(QudsWordEditor))
          .controller;
      controller.proofing.enabled = false;
      await tester.pump(const Duration(milliseconds: 500));
      expect(clientsCreated, 0);
      expect(requests, 0);
      await tester.tap(find.byKey(const ValueKey('studio-assistant-toggle')));
      await _hostFrames(tester);
      expect(clientsCreated, 1);
      expect(requests, 0);
      expect(
        find.byKey(const ValueKey('studio-assistant-panel')),
        findsOneWidget,
      );
      await _send(tester, 'What is this report about?', pending: true);
      await _hostFrames(tester);
      expect(requests, 1);
      expect(controller.document.paragraphs.single.text, 'A report to review.');
      expect(controller.isDirty, isFalse);
      await tester.binding.setSurfaceSize(const Size(380, 780));
      await _hostFrames(tester);
      expect(
        find.byKey(const ValueKey('assistant-response-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('assistant-send')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('assistant-close')));
      await _hostFrames(tester);
      expect(
        find.byKey(const ValueKey('studio-assistant-panel')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
