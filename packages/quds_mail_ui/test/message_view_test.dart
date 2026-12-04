import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_ui/quds_mail_ui.dart';

import 'fixtures/mail_fixture.dart';
import 'support/runtime_network_guard.dart';

final class _Policy implements MailExternalResourcePolicy {
  int links = 0, resources = 0;
  MailResourceDecision decision = MailResourceDecision.deny;
  Completer<MailResourceDecision>? pending;
  @override
  Future<MailResourceDecision> openLink(Uri target) {
    links++;
    return pending?.future ?? Future.value(decision);
  }

  @override
  Future<MailResourceDecision> loadRemoteResource(Uri target) async {
    resources++;
    return MailResourceDecision.deny;
  }
}

Widget _app(
  Widget child, {
  TextDirection direction = TextDirection.ltr,
  double scale = 1,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: Directionality(
      textDirection: direction,
      child: Scaffold(body: child),
    ),
  ),
);

void main() {
  for (final rich in [false, true]) {
    testWidgets(
      'read-only selection shift-click and drag-scroll (HTML: $rich)',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        await tester.binding.setSurfaceSize(const Size(600, 400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final lines = [
          for (var i = 0; i < 80; i++) 'Mail line $i with more text.',
        ];
        final controller = MailReaderController(
          result: mailFixture(
            html: rich ? lines.map((line) => '<p>$line</p>').join() : null,
            plainText: lines.join('\n'),
          ),
          preferHtml: rich,
          includeHeaders: false,
        );
        addTearDown(controller.dispose);
        String? clipboard;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboard = (call.arguments as Map)['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        await tester.pumpWidget(
          _app(MailMessageView(controller: controller, richHtml: rich)),
        );
        await tester.pumpAndSettle();
        final firstLine = rich
            ? find.byWidgetPredicate(
                (widget) =>
                    widget is RichText &&
                    widget.text.toPlainText() == lines.first,
              )
            : find.byType(MailSelectionSurface);
        final start = tester.getTopLeft(firstLine) + const Offset(2, 8);
        Future<String> selection() async {
          if (!rich) return controller.selectedText;
          clipboard = null;
          await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
          await tester.pump();
          return clipboard ?? '';
        }

        await tester.tapAt(start, kind: PointerDeviceKind.mouse);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.tapAt(
          start + const Offset(170, 0),
          kind: PointerDeviceKind.mouse,
        );
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(await selection(), startsWith('Mail line'));
        clipboard = null;
        await tester.tap(
          find.byKey(const ValueKey('mail-copy')),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(clipboard, startsWith('Mail line'));

        final scroll = find.byKey(const ValueKey('mail-reader-scroll'));
        final viewport = tester.getRect(scroll);
        final position = tester
            .widget<CustomScrollView>(scroll)
            .controller!
            .position;
        await tester.pump(const Duration(milliseconds: 600));
        final down = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
        );
        await down.moveTo(Offset(start.dx + 100, viewport.bottom + 14));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 40));
        }
        expect(position.pixels, greaterThan(60));
        await down.up();
        await tester.pumpAndSettle();
        final forward = await selection();
        expect(forward, startsWith('Mail line 0'));
        expect(forward, contains(lines[8]));

        position.jumpTo(600);
        await tester.pumpAndSettle();
        final up = await tester.startGesture(
          viewport.centerLeft + const Offset(55, 30),
          kind: PointerDeviceKind.mouse,
        );
        await up.moveTo(Offset(viewport.left + 42, viewport.top - 14));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 40));
        }
        expect(position.pixels, lessThan(540));
        await up.up();
        await tester.pumpAndSettle();
        final stopped = position.pixels;
        await tester.pump(const Duration(milliseconds: 250));
        expect(position.pixels, stopped);
        expect(await selection(), contains('Mail line'));
      },
    );
  }

  testWidgets(
    'reader shows the subject and moves lower priority commands into More',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = MailReaderController(result: mailFixture());
      addTearDown(controller.dispose);
      var dispatched = 0;
      await tester.pumpWidget(
        _app(
          MailMessageView(
            controller: controller,
            messageActions: [
              MailReaderAction(
                key: const ValueKey('fixture-secondary'),
                icon: const Icon(Icons.history),
                label: 'Fixture history',
                onPressed: () => dispatched++,
                secondary: true,
              ),
              for (var index = 0; index < 7; index++)
                MailReaderAction(
                  icon: const Icon(Icons.reply),
                  label: 'Primary $index',
                  onPressed: () {},
                ),
            ],
          ),
        ),
      );
      final subject = find.byKey(const ValueKey('mail-reader-subject'));
      expect(tester.widget<Text>(subject).data, 'Fixture subject');
      expect(find.byTooltip('Primary 0'), findsOneWidget);
      expect(find.byTooltip('Fixture history'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mail-reader-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('fixture-secondary')));
      await tester.pumpAndSettle();
      expect(dispatched, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'address lines stay compact and copy full addresses from the dialog',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(380, 650));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const addresses = [
        MailAddress(
          'first@example.test',
          displayName: 'First recipient with a long display name',
        ),
        MailAddress('second@example.test', displayName: 'Second recipient'),
      ];
      final bytes = MailBytes(
        utf8.encode('From: sender@example.test\r\n\r\nBody.'),
      );
      final controller = MailReaderController(
        result: MailParseResult(
          status: MailParseStatus.complete,
          message: MailMessage(
            raw: bytes,
            envelope: MailEnvelope(subject: 'Long address list', to: addresses),
            body: const MailBody(plainText: 'Body.'),
          ),
        ),
      );
      addTearDown(controller.dispose);
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await tester.pumpWidget(_app(MailMessageView(controller: controller)));
      final addressLine = tester.widget<Text>(
        find.byKey(const ValueKey('mail-metadata-to')),
      );
      expect(addressLine.maxLines, 1);
      expect(addressLine.overflow, TextOverflow.ellipsis);
      expect(
        find.byTooltip(
          'First recipient with a long display name <first@example.test>, '
          'Second recipient <second@example.test>',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('mail-metadata-open-to')));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNWidgets(2));
      await tester.tap(find.byKey(const ValueKey('mail-metadata-copy-1')));
      expect(copied, ['second@example.test']);
      await tester.tap(find.byKey(const ValueKey('mail-metadata-copy-all')));
      expect(copied, [
        'second@example.test',
        'first@example.test, second@example.test',
      ]);
      controller.replaceResult(mailFixture());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mail-metadata-copy-all')));
      expect(copied, hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'one attachment shows a compact tile without repeated inventory',
    (tester) async {
      final attachment = byteAttachment(mediaType: 'application/pdf');
      final controller = MailReaderController(
        result: mailFixture(
          plainText: 'Attachments:\nThe writer included this heading.',
          attachments: [attachment],
        ),
        includeHeaders: false,
      );
      addTearDown(controller.dispose);
      final opened = <MailAttachment>[], saved = <MailAttachment>[];
      await tester.pumpWidget(
        _app(
          MailMessageView(
            controller: controller,
            onOpenAttachment: (part) async => opened.add(part),
            onSaveAttachment: (part) async => saved.add(part),
            onSaveAllAttachments: (_) async {},
          ),
        ),
      );
      expect(find.byType(ExpansionTile), findsNothing);
      expect(find.text('Attachments (1)'), findsNothing);
      expect(
        find.byKey(const ValueKey('mail-attachment-count')),
        findsOneWidget,
      );
      expect(find.text('original.bin'), findsOneWidget);
      expect(find.text('4 bytes'), findsOneWidget);
      expect(find.byIcon(Icons.picture_as_pdf_outlined), findsOneWidget);
      expect(
        find.byTooltip('original.bin\napplication/pdf · 4 bytes'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('mail-attachment-save-all')),
        findsNothing,
      );
      expect(
        controller.decodedText.trim(),
        'Attachments:\nThe writer included this heading.',
      );
      await tester.tap(find.byKey(const ValueKey('mail-attachment-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mail-attachment-save-0')));
      await tester.pumpAndSettle();
      expect(opened, [attachment]);
      expect(saved, [attachment]);
    },
  );

  testWidgets('attachment tiles adapt from three columns to two and one', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final attachments = [
      for (var index = 0; index < 3; index++)
        byteAttachment(partPath: '1.${index + 2}'),
    ];
    final controller = MailReaderController(
      result: mailFixture(attachments: attachments),
    );
    addTearDown(controller.dispose);
    final batches = <List<MailAttachment>>[];
    await tester.pumpWidget(
      _app(
        MailMessageView(
          controller: controller,
          onOpenAttachment: (_) async {},
          onSaveAttachment: (_) async {},
          onSaveAllAttachments: (parts) async => batches.add(parts),
        ),
      ),
    );
    double row(int index) => tester
        .getTopLeft(find.byKey(ValueKey('mail-attachment-tile-$index')))
        .dy;
    expect(row(0), row(1));
    expect(row(1), row(2));
    await tester.tap(find.byKey(const ValueKey('mail-attachment-save-all')));
    await tester.pumpAndSettle();
    expect(batches, [attachments]);

    await tester.binding.setSurfaceSize(const Size(600, 700));
    await tester.pumpAndSettle();
    expect(row(0), row(1));
    expect(row(2), greaterThan(row(1)));

    await tester.binding.setSurfaceSize(const Size(340, 700));
    await tester.pumpAndSettle();
    expect(row(1), greaterThan(row(0)));
    expect(row(2), greaterThan(row(1)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows envelope metadata and opens raw headers', (tester) async {
    final raw = utf8.encode(
      'From: Alice <alice@example.test>\r\n'
      'To: Reader <reader@example.test>\r\n'
      'Cc: Copy <copy@example.test>\r\n'
      'Bcc: Hidden <hidden@example.test>\r\n'
      'Date: Mon, 23 Nov 2026 09:42:00 +0000\r\n'
      'Subject: Metadata test\r\n\r\n'
      'Hello metadata.',
    );
    final controller = MailReaderController(
      result: MailParseResult(
        status: MailParseStatus.complete,
        original: MailBytes(raw),
        message: MailMessage(
          raw: MailBytes(raw),
          envelope: MailEnvelope(
            subject: 'Metadata test',
            from: const [
              MailAddress('alice@example.test', displayName: 'Alice'),
            ],
            to: const [
              MailAddress('reader@example.test', displayName: 'Reader'),
            ],
            cc: const [MailAddress('copy@example.test', displayName: 'Copy')],
            bcc: const [
              MailAddress('hidden@example.test', displayName: 'Hidden'),
            ],
            sentAt: DateTime.utc(2026, 11, 23, 9, 42),
          ),
          body: const MailBody(plainText: 'Hello metadata.'),
        ),
      ),
    );
    await tester.pumpWidget(_app(MailMessageView(controller: controller)));
    expect(find.byKey(const ValueKey('mail-metadata')), findsOneWidget);
    expect(find.textContaining('alice@example.test'), findsWidgets);
    expect(find.textContaining('reader@example.test'), findsOneWidget);
    expect(find.textContaining('copy@example.test'), findsOneWidget);
    expect(find.textContaining('hidden@example.test'), findsOneWidget);
    expect(find.textContaining('2026'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mail-inspect-headers')));
    await tester.pumpAndSettle();
    final headers = tester.widget<SelectableText>(
      find.byKey(const ValueKey('mail-headers-text')),
    );
    expect(headers.data, contains('Bcc: Hidden <hidden@example.test>'));
    expect(headers.data, contains('Subject: Metadata test'));
    await tester.tap(find.byKey(const ValueKey('mail-copy-headers')));
    await tester.pump();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    controller.dispose();
  });

  testWidgets('reader actions stay on one row and date moves right', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = MailReaderController(
      result: mailFixture(
        html: '<p>Hello metadata.</p>',
        plainText: 'Hello metadata.',
        sentAt: DateTime.utc(2026, 11, 23, 9, 42),
      ),
    );
    await tester.pumpWidget(
      _app(
        MailMessageView(controller: controller, onOpenSource: (_, _) async {}),
      ),
    );
    final actionKeys = [
      'mail-select-all',
      'mail-copy',
      'mail-find',
      'mail-source',
      'mail-hex',
      'mail-inspect-headers',
      'mail-toggle-format',
    ];
    final rows = {
      for (final key in actionKeys)
        tester.getTopLeft(find.byKey(ValueKey(key))).dy.roundToDouble(),
    };
    expect(rows, hasLength(1));
    final from = tester.getTopLeft(
      find.byKey(const ValueKey('mail-metadata-from')),
    );
    final date = tester.getTopLeft(
      find.byKey(const ValueKey('mail-metadata-date')),
    );
    expect(date.dx, greaterThan(from.dx));
    controller.dispose();
  });

  testWidgets(
    'disposing the view invalidates a pending explicit link decision',
    (tester) async {
      final controller = MailReaderController(
        result: mailFixture(html: '<a href="https://a.invalid">A</a>'),
      );
      final policy = _Policy()..pending = Completer<MailResourceDecision>();
      var opens = 0;
      await tester.pumpWidget(
        _app(
          MailMessageView(
            controller: controller,
            externalResources: policy,
            onOpenApprovedLink: (uri) async {
              opens++;
            },
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('mail-link-0')));
      await tester.pumpWidget(const SizedBox());
      policy.pending!.complete(MailResourceDecision.allow);
      await tester.pumpAndSettle();
      expect(opens, 0);
      expect(tester.takeException(), isNull);
      controller.dispose();
    },
  );

  testWidgets(
    'find chrome accepts arbitrary query and finds attachment names',
    (tester) async {
      final controller = MailReaderController(
        result: mailFixture(
          plainText: 'Arbitrary query text',
          attachments: [byteAttachment()],
        ),
      );
      await tester.pumpWidget(_app(MailMessageView(controller: controller)));
      await tester.tap(find.byKey(const ValueKey('mail-find')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('mail-find-input')),
        'original.bin',
      );
      await tester.pumpAndSettle();
      expect(controller.searchMatches, isEmpty);
      expect(controller.attachmentSearchMatches, [0]);
      expect(find.text('1 match'), findsOneWidget);
      await tester.tap(find.byTooltip('Next match (F3)'));
      await tester.pumpAndSettle();
      expect(controller.activeSearchAttachment, 0);
      expect(controller.selectedText, 'original.bin');
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'runtime network denial is active, independently of the injected policy',
    (tester) async {
      final guard = RuntimeNetworkGuard();
      await guard.run(() async {
        guard.probe();
      });
      expect(guard.attempts, 1);
    },
  );

  testWidgets(
    'hostile saved HTML causes zero policy and runtime outbound requests',
    (tester) async {
      // Bootstrap Flutter test assets before placing the independent runtime guard.
      await tester.pumpWidget(
        _app(
          const Column(
            children: [Text('Bootstrap complete'), Icon(Icons.copy)],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final controller = MailReaderController(
        result: mailFixture(html: hostileHtml),
      );
      final policy = _Policy(), guard = RuntimeNetworkGuard();
      var opens = 0;
      await guard.run(() async {
        await tester.pumpWidget(
          _app(
            MailMessageView(
              controller: controller,
              externalResources: policy,
              onOpenApprovedLink: (uri) async {
                opens++;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(MailSelectionSurface), findsOneWidget);
        expect(policy.links, 0);
        expect(policy.resources, 0);
        expect(opens, 0);
        expect(guard.attempts, 0);
      });
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'link activation is denied until host policy explicitly approves it',
    (tester) async {
      final controller = MailReaderController(
        result: mailFixture(
          html:
              '<a href="https://approved.invalid/start?redirect=https://next.invalid/">Link</a>',
        ),
      );
      final policy = _Policy();
      final opened = <Uri>[];
      await tester.pumpWidget(
        _app(
          MailMessageView(
            controller: controller,
            externalResources: policy,
            onOpenApprovedLink: (uri) async {
              opened.add(uri);
            },
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('mail-link-0')));
      await tester.pumpAndSettle();
      expect(policy.links, 1);
      expect(opened, isEmpty);
      expect(find.text('The host did not approve this link.'), findsOneWidget);
      policy.decision = MailResourceDecision.allow;
      await tester.tap(find.byKey(const ValueKey('mail-link-0')));
      await tester.pumpAndSettle();
      expect(opened.single.host, 'approved.invalid');
      expect(opened.single.query, contains('next.invalid'));
      expect(policy.resources, 0);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets('rich review gets the label of the actual tapped anchor', (
    tester,
  ) async {
    final target = Uri.parse('https://destination.example/action');
    final controller = MailReaderController(
      result: mailFixture(
        html:
            '<p><a href="$target">ordinary label</a></p>'
            '<p><a href="$target">https://<b>displayed.example</b></a></p>',
      ),
    );
    final policy = _Policy()..decision = MailResourceDecision.allow;
    final labels = <String?>[];
    final opened = <Uri>[];
    await tester.pumpWidget(
      _app(
        MailMessageView(
          controller: controller,
          richHtml: true,
          externalResources: policy,
          reviewLink: (uri, label) async {
            labels.add(label);
            return label == 'ordinary label' ? uri : null;
          },
          onOpenApprovedLink: (uri) async => opened.add(uri),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.text('https://displayed.example', findRichText: true),
    );
    await tester.pumpAndSettle();
    expect(labels, ['https://displayed.example']);
    expect(opened, isEmpty);
    final ordinary = tester.getRect(
      find.text('ordinary label', findRichText: true),
    );
    await tester.tapAt(Offset(ordinary.left + 4, ordinary.center.dy));
    await tester.pumpAndSettle();
    expect(opened, [target]);
    expect(policy.resources, 0);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('late review cannot launch after the read message changes', (
    tester,
  ) async {
    final controller = MailReaderController(
      result: mailFixture(
        plainText: 'See https://destination.example/action.',
        html: null,
      ),
    );
    final policy = _Policy()..decision = MailResourceDecision.allow;
    final pending = Completer<Uri?>();
    final opened = <Uri>[];
    await tester.pumpWidget(
      _app(
        MailMessageView(
          controller: controller,
          externalResources: policy,
          reviewLink: (_, _) => pending.future,
          onOpenApprovedLink: (uri) async => opened.add(uri),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('mail-link-0')));
    await tester.pump();
    expect(policy.links, 1);
    controller.replaceResult(mailFixture(plainText: 'a new message'));
    pending.complete(Uri.parse('https://destination.example/action'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets(
    'late link approval cannot act on a replaced message or disposed view',
    (tester) async {
      final controller = MailReaderController(
        result: mailFixture(html: '<a href="https://a.invalid">A</a>'),
      );
      final policy = _Policy()..pending = Completer<MailResourceDecision>();
      var opens = 0;
      await tester.pumpWidget(
        _app(
          MailMessageView(
            controller: controller,
            externalResources: policy,
            onOpenApprovedLink: (uri) async {
              opens++;
            },
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('mail-link-0')));
      controller.replaceResult(mailFixture(plainText: 'A new message'));
      policy.pending!.complete(MailResourceDecision.allow);
      await tester.pumpAndSettle();
      expect(opens, 0);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'attachment and source/hex callbacks receive exact immutable snapshots',
    (tester) async {
      final attachment = byteAttachment();
      final result = mailFixture(attachments: [attachment]);
      final controller = MailReaderController(result: result);
      MailAttachment? opened;
      final sources = <(MailBytes, MailSourceView)>[];
      await tester.pumpWidget(
        _app(
          MailMessageView(
            controller: controller,
            onOpenAttachmentReadOnly: (value) async {
              opened = value;
            },
            onOpenSource: (bytes, view) async {
              sources.add((bytes, view));
            },
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('mail-attachment-0')));
      await tester.tap(find.byKey(const ValueKey('mail-source')));
      await tester.tap(find.byKey(const ValueKey('mail-hex')));
      await tester.pumpAndSettle();
      expect(identical(opened, attachment), isTrue);
      expect(opened!.content.bytes, [0, 1, 128, 255]);
      expect(() => opened!.content.bytes[0] = 99, throwsUnsupportedError);
      expect(sources.map((value) => value.$2), MailSourceView.values);
      for (final (bytes, _) in sources) {
        expect(identical(bytes, result.original), isTrue);
        expect(bytes.bytes, [255, 0, 13, 10, 65]);
      }
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets('received attachments expose Open, Save and Save all', (
    tester,
  ) async {
    final first = byteAttachment(partPath: '2');
    final second = byteAttachment(partPath: '3');
    final controller = MailReaderController(
      result: mailFixture(attachments: [first, second]),
    );
    addTearDown(controller.dispose);
    final opened = <MailAttachment>[];
    final saved = <MailAttachment>[];
    await tester.pumpWidget(
      _app(
        MailMessageView(
          controller: controller,
          onOpenAttachment: (attachment) async => opened.add(attachment),
          onSaveAttachment: (attachment) async => saved.add(attachment),
          onSaveAllAttachments: (attachments) async =>
              saved.addAll(attachments),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('mail-attachment-save-all')));
    await tester.pumpAndSettle();
    expect(saved, [first, second]);

    final open = find.text(first.displayName).first;
    await tester.ensureVisible(open);
    await tester.tap(open);
    final save = find.byKey(const ValueKey('mail-attachment-save-1'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(opened, [first]);
    expect(saved, [first, second, second]);
  });

  testWidgets(
    'custom RenderBox supports keyboard select/copy and meaningful semantics',
    (tester) async {
      final controller = MailReaderController(
        result: mailFixture(plainText: 'Visible decoded text.'),
      );
      String? copied;
      await tester.pumpWidget(
        _app(
          MailMessageView(
            controller: controller,
            onCopy: (text) async {
              copied = text;
            },
          ),
        ),
      );
      final surface = find.byType(MailSelectionSurface);
      expect(tester.renderObject(surface), isA<RenderMailSelectionSurface>());
      await tester.tap(surface);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(copied, controller.decodedText);
      final semantics = tester.ensureSemantics();
      expect(
        tester.getSemantics(surface).getSemanticsData().label,
        'Decoded message, read only',
      );
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets('render rejection remains visible with exact source fallback', (
    tester,
  ) async {
    final controller = MailReaderController(
      result: mailFixture(plainText: 'x' * 200),
      budget: const MailReadBudget(maxRenderTextBytes: 100),
    );
    await tester.pumpWidget(
      _app(
        MailMessageView(
          controller: controller,
          onOpenSource: (bytes, view) async {},
        ),
      ),
    );
    expect(find.text('Message display unavailable'), findsOneWidget);
    expect(find.byType(MailSelectionSurface), findsNothing);
    expect(find.byKey(const ValueKey('mail-source')), findsOneWidget);
    expect(
      find.text('Decoded text exceeds the rendering limit.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('compact enlarged RTL view preserves actions without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = MailReaderController(
      result: mailFixture(plainText: 'مرحبا بالعالم\nMixed text here.'),
      mode: MailReaderMode.preview,
    );
    await tester.pumpWidget(
      _app(
        MailMessageView(
          controller: controller,
          compact: true,
          onOpenSource: (bytes, view) async {},
        ),
        direction: TextDirection.rtl,
        scale: 2,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // A completely decoded message has no status line, in any reader mode.
    expect(find.byKey(const ValueKey('mail-reader-status')), findsNothing);
    expect(find.byType(MailSelectionSurface), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('bounded CID PNG decodes locally under runtime network denial', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const Column(children: [Text('Bootstrap complete'), Icon(Icons.copy)]),
      ),
    );
    await tester.pumpAndSettle();
    final controller = MailReaderController(
      result: mailFixture(
        html: '<img src="cid:pixel">',
        attachments: [
          byteAttachment(
            cid: 'pixel',
            mediaType: 'image/png',
            bytes: onePixelPng(),
          ),
        ],
      ),
    );
    final guard = RuntimeNetworkGuard();
    await guard.run(() async {
      await tester.pumpWidget(_app(MailMessageView(controller: controller)));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.byType(RawImage), findsOneWidget);
      expect(guard.attempts, 0);
      expect(tester.takeException(), isNull);
    });
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}
