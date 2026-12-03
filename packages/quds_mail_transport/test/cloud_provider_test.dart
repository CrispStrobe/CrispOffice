import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:quds_mail_core/quds_mail_core.dart';
import 'package:quds_mail_transport/src/cloud/configuration.dart';
import 'package:quds_mail_transport/src/cloud/cursor.dart';
import 'package:quds_mail_transport/src/cloud/http.dart';
import 'package:quds_mail_transport/src/cloud/provider.dart';
import 'package:test/test.dart';

const _address = 'owner@example.test';
final _account = MailAccountId(
  'cloud',
  profile: MailProfileId('personal', hostId: 'office'),
);
final _other = MailAccountId('other', profile: _account.profile);
final _mailbox = MailMailboxId('INBOX', account: _account);

T _value<T>(MailResult<T> result) {
  expect(result, isA<MailSuccess<T>>());
  return (result as MailSuccess<T>).value;
}

MailProblem _problem<T>(MailResult<T> result, MailProblemCode code) {
  expect(result, isA<MailFailure<T>>());
  final problem = (result as MailFailure<T>).problem;
  expect(problem.code, code);
  return problem;
}

MailCloudHttpResponse _json(
  Object value, {
  int status = 200,
  Map<String, String> headers = const {},
}) => MailCloudHttpResponse(
  statusCode: status,
  headers: headers,
  body: utf8.encode(jsonEncode(value)),
);

MailCloudHttpResponse _error(
  int status, {
  String code = 'fixtureFailure',
  String? retry,
}) => _json(
  {
    'error': {
      'code': code,
      'message': 'secret error text owner@example.test',
      'errors': [
        {'reason': code},
      ],
    },
  },
  status: status,
  headers: {'Retry-After': ?retry},
);

Map<String, Object?> _gmailItem(
  String id, {
  List<String> labels = const ['INBOX', 'UNREAD'],
  String subject = 'Subject',
}) => {
  'id': id,
  'labelIds': labels,
  'payload': {
    'headers': [
      {'name': 'From', 'value': 'sender@example.test'},
      {'name': 'To', 'value': _address},
      {'name': 'Subject', 'value': subject},
      {'name': 'Date', 'value': 'Thu, 19 Nov 2026 12:00:00 +0000'},
      {'name': 'Message-ID', 'value': '<$id@example.test>'},
    ],
  },
};

Map<String, Object?> _graphItem(
  String id, {
  bool read = false,
  String parent = 'INBOX',
  String subject = 'Subject',
}) => {
  'id': id,
  'subject': subject,
  'isRead': read,
  'isDraft': false,
  'flag': {'flagStatus': 'notFlagged'},
  'parentFolderId': parent,
  'from': {
    'emailAddress': {'address': 'sender@example.test', 'name': 'Sender'},
  },
  'toRecipients': [
    {
      'emailAddress': {'address': _address},
    },
  ],
  'replyTo': <Object?>[],
  'ccRecipients': <Object?>[],
  'bccRecipients': <Object?>[],
  'sentDateTime': '2026-11-19T12:00:00Z',
  'internetMessageId': '<$id@example.test>',
};

String _next({
  String folder = 'INBOX',
  bool delta = false,
  String token = 'page2',
  String host = 'graph.microsoft.com',
}) =>
    'https://$host/v1.0/me/mailFolders/$folder/messages${delta ? '/delta' : ''}?%24skiptoken=$token';

const _wireText =
    'From: owner@example.test\r\nTo: visible@example.test\r\n'
    'Subject: Private subject\r\nMIME-Version: 1.0\r\n'
    'Content-Type: text/plain; charset=utf-8\r\n\r\nPrivate body\r\n';

MailPreparedMessage _prepared({
  String wire = _wireText,
  List<String> recipients = const [
    'visible@example.test',
    'hidden@example.test',
  ],
  String sender = _address,
  MailAccountId? account,
}) => MailPreparedMessage(
  account: account ?? _account,
  draftId: 'draft-1',
  draftRevision: 1,
  wire: MailBytes(Uint8List.fromList(utf8.encode(wire))),
  envelope: MailTransportEnvelope(sender: sender, recipients: recipients),
);

final class _Tokens implements MailCloudTokenSource {
  final calls = <bool>[];
  bool disposed = false;
  Future<MailResult<MailCloudAccessToken>> Function(bool)? handler;

  @override
  Future<MailResult<MailCloudAccessToken>> accessToken(
    MailOperationLease lease, {
    bool forceRefresh = false,
  }) async {
    calls.add(forceRefresh);
    return handler?.call(forceRefresh) ??
        MailSuccess(
          MailCloudAccessToken(
            value: forceRefresh
                ? 'refreshed-secret-token'
                : 'initial-secret-token',
            expiresAt: DateTime.now().add(const Duration(hours: 1)),
          ),
        );
  }

  @override
  void dispose() {
    disposed = true;
  }
}

typedef _Handler =
    FutureOr<MailCloudHttpResponse> Function(MailCloudHttpRequest request);

final class _Transport implements MailCloudHttpTransport {
  _Transport(this.service);
  final MailCloudService service;
  final requests = <MailCloudHttpRequest>[];
  _Handler? handler;
  _Handler? profileHandler;
  bool closed = false;
  Duration? lastTimeout;
  int? lastResponseLimit;

  bool profile(MailCloudHttpRequest request) =>
      request.uri.path == '/gmail/v1/users/me/profile' ||
      request.uri.path == '/v1.0/me';

  List<MailCloudHttpRequest> get mailRequests =>
      requests.where((request) => !profile(request)).toList();

  @override
  Future<MailCloudHttpResponse> send(
    MailCloudHttpRequest request, {
    required MailOperationLease lease,
    required Duration timeout,
    required int maxResponseBytes,
  }) async {
    requests.add(request);
    lastTimeout = timeout;
    lastResponseLimit = maxResponseBytes;
    if (profile(request)) {
      return profileHandler?.call(request) ??
          _json(
            service == MailCloudService.gmail
                ? {'emailAddress': _address, 'historyId': '100'}
                : {
                    'id': 'remote-user-1',
                    'mail': _address,
                    'userPrincipalName': _address,
                  },
          );
    }
    if (handler == null) throw StateError('Unexpected fixture mail request');
    return handler!(request);
  }

  @override
  void close() {
    closed = true;
  }
}

final class _Harness {
  _Harness(
    this.service, {
    MailCloudLimits limits = const MailCloudLimits(),
    MailCloudLogSink? log,
    String address = _address,
    MailAccountId? account,
  }) {
    transport = _Transport(service);
    provider = ApiMailCloudProvider(
      configuration: MailCloudConfiguration(
        account: account ?? _account,
        service: service,
        mailboxAddress: address,
      ),
      tokenSource: tokens,
      transport: transport,
      limits: limits,
      log: log,
    );
  }
  final MailCloudService service;
  final session = MailAccountSession(_account);
  final tokens = _Tokens();
  late final _Transport transport;
  late final ApiMailCloudProvider provider;
  MailOperationLease get lease => session.begin();
  MailOpaqueIdentity identity([String id = 'message-1']) => MailOpaqueIdentity(
    account: _account,
    provider: service == MailCloudService.gmail
        ? MailProviderKind.gmail
        : MailProviderKind.graph,
    value: id,
  );
  Future<MailResult<MailHeaderPage>> headers({
    MailCursor? cursor,
    int limit = 10,
  }) => provider.fetchHeaders(
    _mailbox,
    cursor: cursor,
    limit: limit,
    lease: lease,
  );
  Future<MailResult<MailSyncPage>> changes({
    MailCursor? cursor,
    int limit = 10,
  }) => provider.pullChanges(
    _mailbox,
    cursor: cursor,
    limit: limit,
    lease: lease,
  );
  Future<MailSubmissionResult> send({
    MailPreparedMessage? message,
    MailOperationLease? lease,
  }) => provider.submit(
    message ?? _prepared(),
    attemptId: 'attempt-1',
    lease: lease ?? this.lease,
  );
}

void main() {
  test(
    'Microsoft 365 resolves the Inbox by its well-known folder alias',
    () async {
      final h = _Harness(MailCloudService.microsoft365);
      h.transport.handler = (request) {
        expect(request.uri.path, '/v1.0/me/mailFolders/inbox');
        expect(request.uri.queryParameters[r'$select'], 'id');
        return _json({'id': 'localized-inbox-id'});
      };
      expect(
        _value(await h.provider.resolveInbox(h.lease)),
        MailMailboxId('localized-inbox-id', account: h.provider.account),
      );
    },
  );

  test('Gmail identifies the Inbox independently of the label name', () async {
    final h = _Harness(MailCloudService.gmail);
    h.transport.handler = (_) => _json({
      'labels': [
        {'id': 'INBOX', 'name': 'Posteingang'},
        {'id': 'Label_1', 'name': 'Project'},
      ],
    });
    final folders = _value(await h.provider.listMailboxes(h.lease));
    expect(folders.where((folder) => folder.isInbox).single.id.value, 'INBOX');
  });

  group('provider-side search', () {
    test(
      'Gmail uses literal field query, label scope and approximate count',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (request) {
          if (request.uri.path.endsWith('/messages')) {
            expect(
              request.uri.queryParameters['q'],
              'subject:"meeting OR from:other"',
            );
            expect(request.uri.queryParameters['labelIds'], 'INBOX');
            expect(request.uri.queryParameters['maxResults'], '3');
            return _json({
              'messages': [
                {'id': 'a'},
                {'id': 'b'},
                {'id': 'c'},
              ],
              'resultSizeEstimate': 125,
            });
          }
          return _json(_gmailItem(request.uri.pathSegments.last));
        };
        final result = _value(
          await h.provider.search(
            MailProviderSearchRequest(
              mailbox: _mailbox,
              query: 'meeting OR from:other',
              field: MailProviderSearchField.subject,
              maxResults: 2,
            ),
            lease: h.lease,
          ),
        );
        expect(result.messages, hasLength(2));
        expect(result.hasMore, isTrue);
        expect(result.totalCount, 125);
        expect(result.countPrecision, MailSearchCountPrecision.estimate);
        expect(
          h.transport.mailRequests.every((request) => request.method == 'GET'),
          isTrue,
        );
      },
    );

    test(
      'Gmail follows bounded search pages and rechecks label membership',
      () async {
        final h = _Harness(
          MailCloudService.gmail,
          limits: const MailCloudLimits(maxPageSize: 1),
        );
        h.transport.handler = (request) {
          if (request.uri.path.endsWith('/messages')) {
            final next = request.uri.queryParameters['pageToken'];
            return _json(
              next == null
                  ? {
                      'messages': [
                        {'id': 'moved'},
                      ],
                      'nextPageToken': 'page2',
                    }
                  : {
                      'messages': [
                        {'id': 'kept'},
                      ],
                    },
            );
          }
          final id = request.uri.pathSegments.last;
          return _json(
            _gmailItem(id, labels: id == 'moved' ? ['OTHER'] : ['INBOX']),
          );
        };
        final result = _value(
          await h.provider.search(
            MailProviderSearchRequest(
              mailbox: _mailbox,
              query: 'owner@example.test',
              field: MailProviderSearchField.from,
            ),
            lease: h.lease,
          ),
        );
        expect(
          result.messages.map((m) => (m.remote as MailOpaqueIdentity).value),
          ['kept'],
        );
        expect(result.hasMore, isFalse);
        expect(result.countPrecision, MailSearchCountPrecision.unknown);
      },
    );

    test('Gmail received bounds use UTC epochs and inclusive post-filter', () async {
      final h = _Harness(MailCloudService.gmail);
      final start = DateTime.utc(2026, 11, 25);
      final end = DateTime.utc(2026, 11, 26);
      h.transport.handler = (request) {
        if (request.uri.path.endsWith('/messages')) {
          expect(
            request.uri.queryParameters['q'],
            'subject:"invoice" after:${start.millisecondsSinceEpoch ~/ 1000 - 1} before:${end.millisecondsSinceEpoch ~/ 1000}',
          );
          return _json({
            'messages': [
              {'id': 'before'},
              {'id': 'start'},
              {'id': 'end'},
            ],
          });
        }
        final id = request.uri.pathSegments.last;
        final time = id == 'before'
            ? start.subtract(const Duration(milliseconds: 1))
            : id == 'end'
            ? end
            : start;
        return _json({
          ..._gmailItem(id),
          'internalDate': '${time.millisecondsSinceEpoch}',
        });
      };
      final result = _value(
        await h.provider.search(
          MailProviderSearchRequest(
            mailbox: _mailbox,
            query: 'invoice',
            field: MailProviderSearchField.subject,
            receivedAfter: start,
            receivedBefore: end,
          ),
          lease: h.lease,
        ),
      );
      expect(
        result.messages.map((m) => (m.remote as MailOpaqueIdentity).value),
        ['start'],
      );
    });

    test(
      'Graph uses quoted KQL, exact folder scope and received-date bounds',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        h.transport.handler = (request) {
          expect(request.uri.path, '/v1.0/me/mailFolders/INBOX/messages');
          expect(
            jsonDecode(request.uri.queryParameters[r'$search']!),
            'body:"hello OR from:other" AND received>=2026-11-25 AND received<2026-11-26',
          );
          expect(
            request.uri.queryParameters[r'$select'],
            contains('receivedDateTime'),
          );
          return _json({
            'value': [
              {..._graphItem('a'), 'receivedDateTime': '2026-11-25T10:00:00Z'},
            ],
          });
        };
        final result = _value(
          await h.provider.search(
            MailProviderSearchRequest(
              mailbox: _mailbox,
              query: 'hello OR from:other',
              receivedAfter: DateTime.utc(2026, 11, 25),
              receivedBefore: DateTime.utc(2026, 11, 26),
            ),
            lease: h.lease,
          ),
        );
        expect(result.messages, hasLength(1));
        expect(result.hasMore, isFalse);
        expect(result.totalCount, isNull);
        expect(result.countPrecision, MailSearchCountPrecision.unknown);
      },
    );

    test('Graph bounded continuation preserves account and folder', () async {
      final h = _Harness(
        MailCloudService.microsoft365,
        limits: const MailCloudLimits(maxPageSize: 1),
      );
      h.transport.handler = (request) => _json(
        request.uri.queryParameters.containsKey(r'$skiptoken')
            ? {
                'value': [_graphItem('b')],
              }
            : {
                'value': [_graphItem('a')],
                '@odata.nextLink': _next(),
              },
      );
      final result = _value(
        await h.provider.search(
          MailProviderSearchRequest(
            mailbox: _mailbox,
            query: 'hello',
            maxResults: 1,
          ),
          lease: h.lease,
        ),
      );
      expect(result.messages, hasLength(1));
      expect(result.hasMore, isTrue);
      expect(h.transport.mailRequests, hasLength(2));
    });

    for (final service in MailCloudService.values) {
      test(
        '${service.name} rejects foreign owners and query delimiters before IO',
        () async {
          final h = _Harness(service);
          for (final query in ['bad" OR from:x', r'bad\', 'wild*']) {
            _problem(
              await h.provider.search(
                MailProviderSearchRequest(
                  mailbox: _mailbox,
                  query: query,
                  field: MailProviderSearchField.subject,
                ),
                lease: h.lease,
              ),
              MailProblemCode.unsupported,
            );
          }
          _problem(
            await h.provider.search(
              MailProviderSearchRequest(
                mailbox: MailMailboxId('INBOX', account: _other),
                query: 'x',
              ),
              lease: h.lease,
            ),
            MailProblemCode.invalidInput,
          );
          expect(h.transport.requests, isEmpty);
        },
      );

      test(
        '${service.name} stale search never publishes delayed results',
        () async {
          final h = _Harness(service);
          final entered = Completer<void>();
          final released = Completer<MailCloudHttpResponse>();
          h.transport.handler = (_) {
            entered.complete();
            return released.future;
          };
          final pending = h.provider.search(
            MailProviderSearchRequest(
              mailbox: _mailbox,
              query: 'hello',
              field: MailProviderSearchField.subject,
            ),
            lease: h.lease,
          );
          await entered.future;
          h.session.invalidate();
          released.complete(
            _json(
              service == MailCloudService.gmail
                  ? {'messages': <Object?>[]}
                  : {'value': <Object?>[]},
            ),
          );
          _problem(await pending, MailProblemCode.staleOperation);
        },
      );
    }

    test('unsupported fields and Graph sub-day ranges are explicit', () async {
      final gmail = _Harness(MailCloudService.gmail);
      _problem(
        await gmail.provider.search(
          MailProviderSearchRequest(mailbox: _mailbox, query: 'hello'),
          lease: gmail.lease,
        ),
        MailProblemCode.unsupported,
      );
      expect(
        gmail.provider.searchFields,
        isNot(contains(MailProviderSearchField.body)),
      );
      final graph = _Harness(MailCloudService.microsoft365);
      _problem(
        await graph.provider.search(
          MailProviderSearchRequest(
            mailbox: _mailbox,
            query: 'hello',
            receivedAfter: DateTime.utc(2026, 11, 25, 12),
          ),
          lease: graph.lease,
        ),
        MailProblemCode.unsupported,
      );
      expect(gmail.transport.requests, isEmpty);
      expect(graph.transport.requests, isEmpty);
    });

    test(
      'Graph rejects continuation redirection and foreign result membership',
      () async {
        for (final payload in [
          {'value': <Object?>[], '@odata.nextLink': _next(folder: 'OTHER')},
          {
            'value': [_graphItem('a', parent: 'OTHER')],
          },
          {
            'value': [_graphItem('a')],
            '@odata.nextLink': _next(host: 'attacker.example.test'),
          },
        ]) {
          final h = _Harness(MailCloudService.microsoft365);
          h.transport.handler = (_) => _json(payload);
          final result = await h.provider.search(
            MailProviderSearchRequest(mailbox: _mailbox, query: 'hello'),
            lease: h.lease,
          );
          expect(result, isA<MailFailure<MailProviderSearchResult>>());
          expect(h.transport.mailRequests, hasLength(1));
        }
      },
    );

    test('Gmail rejects malformed estimates, missing membership and repeated tokens', () async {
      for (final malformed in [-1, 1.5, '12']) {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (_) => _json({'resultSizeEstimate': malformed});
        _problem(
          await h.provider.search(
            MailProviderSearchRequest(
              mailbox: _mailbox,
              query: 'hello',
              field: MailProviderSearchField.subject,
            ),
            lease: h.lease,
          ),
          MailProblemCode.providerFailure,
        );
      }
      final h = _Harness(MailCloudService.gmail);
      h.transport.handler = (_) => _json({'nextPageToken': 'same'});
      _problem(
        await h.provider.search(
          MailProviderSearchRequest(
            mailbox: _mailbox,
            query: 'hello',
            field: MailProviderSearchField.subject,
          ),
          lease: h.lease,
        ),
        MailProblemCode.providerFailure,
      );
      expect(h.transport.mailRequests, hasLength(2));
      final missing = _Harness(MailCloudService.gmail);
      missing.transport.handler = (request) =>
          request.uri.path.endsWith('/messages')
          ? _json({
              'messages': [
                {'id': 'a'},
              ],
            })
          : _json({
              'id': 'a',
              'payload': {'headers': <Object?>[]},
            });
      _problem(
        await missing.provider.search(
          MailProviderSearchRequest(
            mailbox: _mailbox,
            query: 'hello',
            field: MailProviderSearchField.subject,
          ),
          lease: missing.lease,
        ),
        MailProblemCode.providerFailure,
      );
    });
  });


  group('provider Archive', () {
    test(
      'Gmail removes only INBOX and preserves all other label intent',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (request) {
          expect(request.method, 'POST');
          expect(
            request.uri.path,
            '/gmail/v1/users/me/messages/message-1/modify',
          );
          expect(jsonDecode(utf8.decode(request.body)), {
            'removeLabelIds': ['INBOX'],
          });
          return _json({
            'id': 'message-1',
            'labelIds': ['UNREAD', 'STARRED', 'IMPORTANT', 'Label_Project'],
          });
        };
        _value(
          await h.provider.apply(
            MailArchive(id: 'archive-one', message: h.identity()),
            h.lease,
          ),
        );
        expect(h.transport.mailRequests, hasLength(1));
      },
    );

    for (final body in <Map<String, Object?>>[
      {
        'id': 'message-1',
        'labelIds': ['INBOX', 'UNREAD'],
      },
      {
        'id': 'another-message',
        'labelIds': ['UNREAD'],
      },
      {'id': 'message-1'},
      {
        'id': 'message-1',
        'labelIds': ['UNREAD', 'UNREAD'],
      },
      {
        'id': 'message-1',
        'labelIds': ['UNREAD', 7],
      },
    ]) {
      test('Gmail keeps unconfirmed Archive uncertain: $body', () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (_) => _json(body);
        final report = await const MailBulkFlagRunner().run(
          plan: MailBulkFlagPlan(
            id: 'archive-selection',
            mailbox: _mailbox,
            action: MailBulkFlagAction.archive,
            messages: [h.identity(), h.identity('message-2')],
          ),
          lease: h.lease,
          apply: h.provider.apply,
          isScopeCurrent: () => true,
        );
        expect(report.uncertainCount, 1);
        expect(report.unattemptedCount, 1);
        expect(report.items.first.problem?.mutationMayHaveOccurred, isTrue);
        expect(h.transport.mailRequests, hasLength(1));
      });
    }

    for (final status in [400, 429, 503]) {
      test(
        'Gmail Archive HTTP $status retains no-write versus uncertain evidence',
        () async {
          final h = _Harness(MailCloudService.gmail);
          h.transport.handler = (_) => _error(status, retry: '13');
          final result = await h.provider.apply(
            MailArchive(id: 'archive-one', message: h.identity()),
            h.lease,
          );
          final problem = (result as MailFailure<MailUnit>).problem;
          expect(problem.mutationMayHaveOccurred, status == 503);
          expect(h.transport.mailRequests, hasLength(1));
          if (status == 429) {
            expect(problem.retryAfter, const Duration(seconds: 13));
          }
        },
      );
    }

    test('Gmail explicit empty labels confirm Inbox removal', () async {
      final h = _Harness(MailCloudService.gmail);
      h.transport.handler = (_) =>
          _json({'id': 'message-1', 'labelIds': <String>[]});
      _value(
        await h.provider.apply(
          MailArchive(id: 'archive-one', message: h.identity()),
          h.lease,
        ),
      );
    });

    test('Gmail cancelled archive never acquires a token or submits', () async {
      final h = _Harness(MailCloudService.gmail);
      final lease = h.lease;
      h.session.dispose();
      _problem(
        await h.provider.apply(
          MailArchive(id: 'archive-one', message: h.identity()),
          lease,
        ),
        MailProblemCode.staleOperation,
      );
      expect(h.tokens.calls, isEmpty);
      expect(h.transport.requests, isEmpty);
    });

    test(
      'Graph resolves the ordinary well-known Archive before a separate move',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        h.transport.handler = (request) {
          expect(request.method, 'GET');
          expect(request.uri.path, '/v1.0/me/mailFolders/archive');
          expect(request.uri.queryParameters, {r'$select': 'id,displayName'});
          expect(request.headers['Prefer'], contains('ImmutableId'));
          return _json({'id': 'exact-archive-id', 'displayName': 'Archiv'});
        };
        final folder = _value(
          await h.provider.resolveArchiveDestination(h.lease),
        );
        expect(folder.id, MailMailboxId('exact-archive-id', account: _account));
        expect(folder.displayName, 'Archiv');
        expect(h.transport.mailRequests, hasLength(1));
      },
    );

    for (final status in [404, 403, 503]) {
      test(
        'Graph archive lookup HTTP $status preserves discovery failures',
        () async {
          final h = _Harness(MailCloudService.microsoft365);
          h.transport.handler = (_) => _error(status);
          final result = await h.provider.resolveArchiveDestination(h.lease);
          final problem = (result as MailFailure<MailMailbox>).problem;
          expect(problem.code == MailProblemCode.unsupported, status == 404);
          expect(problem.mutationMayHaveOccurred, isFalse);
          expect(h.transport.mailRequests, hasLength(1));
        },
      );
    }

    for (final body in <Map<String, Object?>>[
      {'id': '', 'displayName': 'Archive'},
      {'id': 'some-id'},
      {'id': 'bad\nidentity', 'displayName': 'Archive'},
    ]) {
      test(
        'Graph rejects malformed ordinary Archive metadata: $body',
        () async {
          final h = _Harness(MailCloudService.microsoft365);
          h.transport.handler = (_) => _json(body);
          _problem(
            await h.provider.resolveArchiveDestination(h.lease),
            MailProblemCode.providerFailure,
          );
        },
      );
    }

    test(
      'Graph archive lookup rejects cross-account ownership before tokens',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        _problem(
          await h.provider.resolveArchiveDestination(
            MailAccountSession(_other).begin(),
          ),
          MailProblemCode.invalidInput,
        );
        expect(h.tokens.calls, isEmpty);
        expect(h.transport.requests, isEmpty);
      },
    );

    test(
      'Graph cannot publish a late Archive identity after session retirement',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        final started = Completer<void>();
        final gate = Completer<MailCloudHttpResponse>();
        h.transport.handler = (_) {
          started.complete();
          return gate.future;
        };
        final pending = h.provider.resolveArchiveDestination(h.lease);
        await started.future;
        h.session.dispose();
        gate.complete(_json({'id': 'archive-id', 'displayName': 'Archive'}));
        _problem(await pending, MailProblemCode.staleOperation);
      },
    );

    test('Gmail never invents a folder destination', () async {
      final h = _Harness(MailCloudService.gmail);
      _problem(
        await h.provider.resolveArchiveDestination(h.lease),
        MailProblemCode.unsupported,
      );
      expect(h.tokens.calls, isEmpty);
      expect(h.transport.requests, isEmpty);
    });

    test('Graph rejects Gmail Archive before credentials or network', () async {
      final h = _Harness(MailCloudService.microsoft365);
      final problem = _problem(
        await h.provider.apply(
          MailArchive(id: 'archive-one', message: h.identity()),
          h.lease,
        ),
        MailProblemCode.unsupported,
      );
      expect(problem.mutationMayHaveOccurred, isFalse);
      expect(h.tokens.calls, isEmpty);
      expect(h.transport.requests, isEmpty);
    });
  });

  group('foreground move/delete evidence', () {
    for (final service in MailCloudService.values) {
      for (final action in [
        if (service == MailCloudService.microsoft365) MailBulkFlagAction.move,
        MailBulkFlagAction.delete,
      ]) {
        for (final status in [400, 429, 503]) {
          test(
            '${service.name} ${action.name} HTTP $status preserves dispatch evidence',
            () async {
              final h = _Harness(service);
              var mutations = 0;
              h.transport.handler = (request) {
                if (request.method == 'GET') {
                  expect(request.uri.path, endsWith('/deleteditems'));
                  return _json({'id': 'trash-id'});
                }
                expect(request.method, 'POST');
                expect(
                  request.uri.path,
                  endsWith(
                    service == MailCloudService.gmail ? '/trash' : '/move',
                  ),
                );
                if (++mutations == 1) return _error(status, retry: '17');
                expect(status, 400, reason: 'Only definite failures continue');
                if (service == MailCloudService.gmail) {
                  return _json({
                    'id': 'message-2',
                    'labelIds': ['TRASH'],
                  });
                }
                expect(request.headers['Prefer'], contains('ImmutableId'));
                final body =
                    jsonDecode(utf8.decode(request.body))
                        as Map<String, Object?>;
                return _json({
                  'id': 'message-2',
                  'parentFolderId': body['destinationId'],
                }, status: 201);
              };
              final report = await MailBulkFlagRunner().run(
                plan: MailBulkFlagPlan(
                  id: 'membership-evidence',
                  mailbox: _mailbox,
                  action: action,
                  destination: action == MailBulkFlagAction.move
                      ? MailMailboxId('destination', account: _account)
                      : null,
                  messages: [h.identity(), h.identity('message-2')],
                ),
                lease: h.lease,
                apply: h.provider.apply,
                isScopeCurrent: () => true,
              );
              expect(
                report.items.first.problem?.mutationMayHaveOccurred,
                status == 503,
              );
              expect(report.failedCount, status == 503 ? 0 : 1);
              expect(report.uncertainCount, status == 503 ? 1 : 0);
              expect(report.confirmedCount, status == 400 ? 1 : 0);
              expect(report.unattemptedCount, status == 400 ? 0 : 1);
              expect(mutations, status == 400 ? 2 : 1);
              if (status == 429) {
                expect(report.stopReason, MailBulkFlagStopReason.rateLimited);
                expect(
                  report.items.first.problem?.retryAfter,
                  const Duration(seconds: 17),
                );
              }
              expect(
                h.transport.mailRequests.any(
                  (request) => request.method == 'DELETE',
                ),
                isFalse,
              );
            },
          );
        }
      }

      test(
        '${service.name} unconfirmed trash response stays uncertain',
        () async {
          final h = _Harness(service);
          h.transport.handler = (request) {
            if (request.method == 'GET') return _json({'id': 'trash-id'});
            return _json({
              'id': 'message-1',
              if (service == MailCloudService.gmail)
                'labelIds': ['INBOX']
              else
                'parentFolderId': 'INBOX',
            });
          };
          final result = await h.provider.apply(
            MailDelete(id: 'trash-unconfirmed', message: h.identity()),
            h.lease,
          );
          final problem = _problem(result, MailProblemCode.conflict);
          expect(problem.mutationMayHaveOccurred, isTrue);
          expect(
            h.transport.mailRequests.where(
              (request) => request.method == 'POST',
            ),
            hasLength(1),
          );
        },
      );
    }

    test(
      'Graph oversize destination is refused before token or network',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        final result = await h.provider.apply(
          MailMove(
            id: 'invalid-destination',
            message: h.identity(),
            destination: MailMailboxId('x' * 2049, account: _account),
          ),
          h.lease,
        );
        final problem = _problem(result, MailProblemCode.invalidInput);
        expect(problem.mutationMayHaveOccurred, isFalse);
        expect(h.tokens.calls, isEmpty);
        expect(h.transport.requests, isEmpty);
      },
    );
  });

  group('read-only membership observation', () {
    for (final service in MailCloudService.values) {
      test(
        '${service.name} records current exact location and trash with GET only',
        () async {
          final h = _Harness(service);
          var inTrash = false;
          h.transport.handler = (request) {
            expect(request.method, 'GET');
            expect(request.body, isEmpty);
            if (service == MailCloudService.gmail) {
              expect(request.uri.path, endsWith('/messages/message-1'));
              expect(request.uri.queryParameters, {
                'format': 'minimal',
                'fields': 'id,labelIds',
              });
              return _json({
                'id': 'message-1',
                'labelIds': [inTrash ? 'TRASH' : 'Label_Case', 'STARRED'],
              });
            }
            expect(request.headers['Prefer'], 'IdType="ImmutableId"');
            if (request.uri.path.endsWith('/deleteditems')) {
              expect(request.uri.queryParameters, {r'$select': 'id'});
              return _json({'id': 'Trash_Opaque'});
            }
            expect(request.uri.path, endsWith('/messages/message-1'));
            expect(request.uri.queryParameters, {
              r'$select': 'id,parentFolderId',
            });
            return _json({
              'id': 'message-1',
              'parentFolderId': inTrash ? 'Trash_Opaque' : 'Folder_Case',
            });
          };
          final first = _value(
            await h.provider.observeMembership(h.identity(), lease: h.lease),
          );
          expect(first.identity, h.identity());
          expect(first.kind, MailMembershipObservationKind.present);
          expect(
            first.mailboxes.map((folder) => folder.value),
            service == MailCloudService.gmail
                ? ['Label_Case', 'STARRED']
                : ['Folder_Case'],
          );
          expect(first.isDeleted, isFalse);
          inTrash = true;
          final second = _value(
            await h.provider.observeMembership(h.identity(), lease: h.lease),
          );
          expect(second.isDeleted, isTrue);
          expect(
            second.deletionMailbox?.value,
            service == MailCloudService.gmail ? 'TRASH' : 'Trash_Opaque',
          );
          expect(
            h.transport.requests.every(
              (request) => request.method == 'GET' && request.body.isEmpty,
            ),
            isTrue,
          );
          expect(
            h.transport.mailRequests,
            hasLength(service == MailCloudService.gmail ? 2 : 4),
          );
        },
      );

      test(
        '${service.name} only an exact-message 404 is an absence observation',
        () async {
          final h = _Harness(service);
          h.transport.handler = (_) => _error(
            404,
            code: service == MailCloudService.gmail
                ? 'notFound'
                : 'ErrorItemNotFound',
          );
          final missing = _value(
            await h.provider.observeMembership(h.identity(), lease: h.lease),
          );
          expect(missing.kind, MailMembershipObservationKind.missing);
          expect(missing.identity, h.identity());
          expect(missing.mailboxes, isEmpty);
          expect(missing.isDeleted, isNull);
          expect(h.transport.mailRequests, hasLength(1));
          for (final (status, code) in [
            (401, MailProblemCode.authenticationRequired),
            (403, MailProblemCode.permissionDenied),
            (410, MailProblemCode.conflict),
            (429, MailProblemCode.quotaExceeded),
            (503, MailProblemCode.unavailable),
          ]) {
            h.transport.handler = (_) => _error(status);
            expect(
              _problem(
                await h.provider.observeMembership(
                  h.identity(),
                  lease: h.lease,
                ),
                code,
              ).mutationMayHaveOccurred,
              isFalse,
            );
          }
          h.transport.profileHandler = (_) => _error(404);
          final before = h.transport.mailRequests.length;
          _problem(
            await h.provider.observeMembership(h.identity(), lease: h.lease),
            MailProblemCode.conflict,
          );
          expect(h.transport.mailRequests.length, before);
        },
      );

      test(
        '${service.name} omitted or malformed membership never means empty',
        () async {
          final h = _Harness(service);
          final malformed = service == MailCloudService.gmail
              ? <Map<String, Object?>>[
                  {'id': 'message-1'},
                  {'id': 'message-1', 'labelIds': null},
                  {'id': 'message-1', 'labelIds': 'INBOX'},
                  {
                    'id': 'message-1',
                    'labelIds': [1],
                  },
                  {
                    'id': 'message-1',
                    'labelIds': [''],
                  },
                  {
                    'id': 'message-1',
                    'labelIds': ['TRASH', 'TRASH'],
                  },
                  {
                    'id': 'message-1',
                    'labelIds': ['bad\nlabel'],
                  },
                  {
                    'id': 'MESSAGE-1',
                    'labelIds': ['TRASH'],
                  },
                ]
              : <Map<String, Object?>>[
                  {'id': 'message-1'},
                  {'id': 'message-1', 'parentFolderId': null},
                  {'id': 'message-1', 'parentFolderId': 1},
                  {'id': 'message-1', 'parentFolderId': ''},
                  {'id': 'message-1', 'parentFolderId': 'bad\nfolder'},
                  {'id': 'MESSAGE-1', 'parentFolderId': 'Trash_Opaque'},
                ];
          for (final data in malformed) {
            h.transport.handler = (_) => _json(data);
            _problem(
              await h.provider.observeMembership(h.identity(), lease: h.lease),
              MailProblemCode.providerFailure,
            );
          }
          expect(
            h.transport.mailRequests.every(
              (request) => request.uri.path.endsWith('/messages/message-1'),
            ),
            isTrue,
          );
        },
      );

      test(
        '${service.name} invalid identity and stale leases avoid tokens and IO',
        () async {
          final h = _Harness(service);
          _problem(
            await h.provider.observeMembership(
              MailOpaqueIdentity(
                account: _other,
                provider: h.identity().provider,
                value: 'message-1',
              ),
              lease: h.lease,
            ),
            MailProblemCode.invalidInput,
          );
          _problem(
            await h.provider.observeMembership(
              MailOpaqueIdentity(
                account: _account,
                provider: MailProviderKind.ews,
                value: 'message-1',
              ),
              lease: h.lease,
            ),
            MailProblemCode.invalidInput,
          );
          _problem(
            await h.provider.observeMembership(
              h.identity(),
              lease: MailAccountSession(_other).begin(),
            ),
            MailProblemCode.invalidInput,
          );
          final stale = h.lease;
          h.session.invalidate();
          _problem(
            await h.provider.observeMembership(h.identity(), lease: stale),
            MailProblemCode.staleOperation,
          );
          final cancellation = MailCancellationSource();
          final cancelled = h.session.begin(cancellation: cancellation.token);
          cancellation.cancel();
          _problem(
            await h.provider.observeMembership(h.identity(), lease: cancelled),
            MailProblemCode.cancelled,
          );
          expect(h.tokens.calls, isEmpty);
          expect(h.transport.requests, isEmpty);
        },
      );

      for (final cancel in [false, true]) {
        test(
          '${service.name} ${cancel ? 'cancelled' : 'retired'} check rejects late membership',
          () async {
            final h = _Harness(service);
            final started = Completer<void>();
            final release = Completer<MailCloudHttpResponse>();
            h.transport.handler = (_) {
              started.complete();
              return release.future;
            };
            final cancellation = MailCancellationSource();
            final pending = h.provider.observeMembership(
              h.identity(),
              lease: h.session.begin(cancellation: cancellation.token),
            );
            await started.future;
            if (cancel) {
              cancellation.cancel();
            } else {
              h.session.invalidate();
            }
            _problem(
              await pending,
              cancel
                  ? MailProblemCode.cancelled
                  : MailProblemCode.staleOperation,
            );
            release.complete(
              _json(
                service == MailCloudService.gmail
                    ? {
                        'id': 'message-1',
                        'labelIds': ['TRASH'],
                      }
                    : {'id': 'message-1', 'parentFolderId': 'Trash_Opaque'},
              ),
            );
            await Future<void>.delayed(Duration.zero);
            expect(h.transport.mailRequests, hasLength(1));
            expect(h.transport.mailRequests.single.method, 'GET');
          },
        );
      }

      test('${service.name} oversized membership is a failed check', () async {
        final h = _Harness(
          service,
          limits: const MailCloudLimits(maxHeaderBytes: 128),
        );
        h.transport.handler = (_) =>
            _json({'id': 'message-1', 'unexpected': 'x' * 256});
        _problem(
          await h.provider.observeMembership(h.identity(), lease: h.lease),
          MailProblemCode.quotaExceeded,
        );
      });
    }

    test(
      'Graph mailbox-level and unspecified 404 errors remain failed checks',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        for (final code in [
          'MailboxNotEnabledForRESTAPI',
          'MailboxNotSupportedForRESTAPI',
          'unknown',
          '',
        ]) {
          h.transport.handler = (_) => _error(404, code: code);
          _problem(
            await h.provider.observeMembership(h.identity(), lease: h.lease),
            MailProblemCode.conflict,
          );
        }
        h.transport.handler = (_) => _json({}, status: 404);
        _problem(
          await h.provider.observeMembership(h.identity(), lease: h.lease),
          MailProblemCode.conflict,
        );
        expect(
          h.transport.mailRequests.every((request) => request.method == 'GET'),
          isTrue,
        );
      },
    );

    test('Gmail unspecified 404 does not invent a missing message', () async {
      final h = _Harness(MailCloudService.gmail);
      h.transport.handler = (_) => _error(404, code: 'unknown');
      _problem(
        await h.provider.observeMembership(h.identity(), lease: h.lease),
        MailProblemCode.conflict,
      );
    });

    test(
      'Gmail explicit empty labels are a complete label observation',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (_) =>
            _json({'id': 'message-1', 'labelIds': <String>[]});
        final observed = _value(
          await h.provider.observeMembership(h.identity(), lease: h.lease),
        );
        expect(observed.kind, MailMembershipObservationKind.present);
        expect(observed.mailboxes, isEmpty);
        expect(observed.isDeleted, isFalse);
      },
    );

    test('Gmail label count respects the configured mailbox budget', () async {
      final h = _Harness(
        MailCloudService.gmail,
        limits: const MailCloudLimits(maxMailboxes: 2),
      );
      h.transport.handler = (_) => _json({
        'id': 'message-1',
        'labelIds': ['INBOX', 'TRASH', 'STARRED'],
      });
      _problem(
        await h.provider.observeMembership(h.identity(), lease: h.lease),
        MailProblemCode.quotaExceeded,
      );
    });

    test(
      'Graph Deleted Items 404 does not turn a present message into missing',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        h.transport.handler = (request) =>
            request.uri.path.endsWith('/deleteditems')
            ? _error(404)
            : _json({'id': 'message-1', 'parentFolderId': 'INBOX'});
        _problem(
          await h.provider.observeMembership(h.identity(), lease: h.lease),
          MailProblemCode.conflict,
        );
        expect(h.transport.mailRequests, hasLength(2));
      },
    );

    test(
      'Graph refuses malformed Deleted Items IDs without fabricating status',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        for (final data in <Map<String, Object?>>[
          {},
          {'id': null},
          {'id': ''},
          {'id': 2},
          {'id': 'bad\nfolder'},
        ]) {
          h.transport.handler = (request) =>
              request.uri.path.endsWith('/deleteditems')
              ? _json(data)
              : _json({'id': 'message-1', 'parentFolderId': 'INBOX'});
          _problem(
            await h.provider.observeMembership(h.identity(), lease: h.lease),
            MailProblemCode.providerFailure,
          );
        }
      },
    );

    test(
      'Graph cancelling during trash-folder lookup discards partial evidence',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        final started = Completer<void>();
        final release = Completer<MailCloudHttpResponse>();
        h.transport.handler = (request) {
          if (request.uri.path.endsWith('/deleteditems')) {
            started.complete();
            return release.future;
          }
          return _json({'id': 'message-1', 'parentFolderId': 'Trash_Opaque'});
        };
        final cancellation = MailCancellationSource();
        final pending = h.provider.observeMembership(
          h.identity(),
          lease: h.session.begin(cancellation: cancellation.token),
        );
        await started.future;
        cancellation.cancel();
        _problem(await pending, MailProblemCode.cancelled);
        release.complete(_json({'id': 'Trash_Opaque'}));
        await Future<void>.delayed(Duration.zero);
        expect(h.transport.mailRequests, hasLength(2));
        expect(
          h.transport.mailRequests.every((request) => request.method == 'GET'),
          isTrue,
        );
      },
    );
  });

  group('read-only flag observation', () {
    for (final service in MailCloudService.values) {
      test(
        '${service.name} reads exact fresh flags using metadata only',
        () async {
          final h = _Harness(service);
          var read = false;
          var flagged = true;
          h.transport.handler = (request) {
            expect(request.method, 'GET');
            expect(request.body, isEmpty);
            expect(request.uri.path, endsWith('/messages/message-1'));
            if (service == MailCloudService.gmail) {
              expect(request.uri.queryParameters, {
                'format': 'minimal',
                'fields': 'id,labelIds',
              });
              return _json({
                'id': 'message-1',
                'labelIds': [if (!read) 'UNREAD', if (flagged) 'STARRED'],
              });
            }
            expect(request.uri.queryParameters, {
              r'$select': 'id,isRead,isDraft,flag',
            });
            return _json({
              'id': 'message-1',
              'isRead': read,
              'isDraft': false,
              'flag': {'flagStatus': flagged ? 'flagged' : 'complete'},
            });
          };
          final first = _value(
            await h.provider.observeFlags(h.identity(), lease: h.lease),
          );
          expect(first.identity, h.identity());
          expect(first.kind, MailFlagObservationKind.present);
          expect(first.flags, const MailMessageFlags(isFlagged: true));
          expect(
            h.transport.lastResponseLimit,
            h.provider.limits.maxHeaderBytes,
          );
          read = true;
          flagged = false;
          final second = _value(
            await h.provider.observeFlags(h.identity(), lease: h.lease),
          );
          expect(second.flags, const MailMessageFlags(isRead: true));
          expect(h.transport.mailRequests, hasLength(2));
          expect(h.transport.requests.where(h.transport.profile), hasLength(2));
          expect(h.tokens.calls, [false, false]);
        },
      );

      test(
        '${service.name} exact message 404 is absence, other statuses fail',
        () async {
          final h = _Harness(service);
          h.transport.handler = (_) => _error(404);
          final missing = _value(
            await h.provider.observeFlags(h.identity(), lease: h.lease),
          );
          expect(missing.identity, h.identity());
          expect(missing.kind, MailFlagObservationKind.missing);
          expect(missing.flags, isNull);
          for (final (status, expected) in [
            (401, MailProblemCode.authenticationRequired),
            (403, MailProblemCode.permissionDenied),
            (410, MailProblemCode.conflict),
            (429, MailProblemCode.quotaExceeded),
            (503, MailProblemCode.unavailable),
          ]) {
            h.transport.handler = (_) => _error(status);
            final problem = _problem(
              await h.provider.observeFlags(h.identity(), lease: h.lease),
              expected,
            );
            expect(problem.mutationMayHaveOccurred, isFalse);
          }
          expect(
            h.transport.requests.every(
              (request) => request.method == 'GET' && request.body.isEmpty,
            ),
            isTrue,
          );
        },
      );

      test(
        '${service.name} account verification 404 is not message absence',
        () async {
          final h = _Harness(service);
          h.transport.profileHandler = (_) => _error(404);
          _problem(
            await h.provider.observeFlags(h.identity(), lease: h.lease),
            MailProblemCode.conflict,
          );
          expect(h.transport.mailRequests, isEmpty);
        },
      );

      test(
        '${service.name} mismatched returned identity is rejected',
        () async {
          final h = _Harness(service);
          h.transport.handler = (_) => _json(
            service == MailCloudService.gmail
                ? {'id': 'another-message', 'labelIds': <String>[]}
                : {
                    'id': 'another-message',
                    'isRead': false,
                    'isDraft': false,
                    'flag': {'flagStatus': 'notFlagged'},
                  },
          );
          _problem(
            await h.provider.observeFlags(h.identity(), lease: h.lease),
            MailProblemCode.providerFailure,
          );
        },
      );

      test(
        '${service.name} malformed or omitted flags are not known false',
        () async {
          final h = _Harness(service);
          final malformed = service == MailCloudService.gmail
              ? <Map<String, Object?>>[
                  {'id': 'message-1'},
                  {'id': 'message-1', 'labelIds': null},
                  {'id': 'message-1', 'labelIds': 'UNREAD'},
                  {
                    'id': 'message-1',
                    'labelIds': [true],
                  },
                ]
              : <Map<String, Object?>>[
                  {'id': 'message-1', 'isRead': false, 'isDraft': false},
                  {
                    'id': 'message-1',
                    'isRead': false,
                    'isDraft': false,
                    'flag': {},
                  },
                  {
                    'id': 'message-1',
                    'isRead': false,
                    'isDraft': false,
                    'flag': {'flagStatus': 'unknown'},
                  },
                  {
                    'id': 'message-1',
                    'isRead': 'false',
                    'isDraft': false,
                    'flag': {'flagStatus': 'notFlagged'},
                  },
                  {
                    'id': 'message-1',
                    'isRead': false,
                    'flag': {'flagStatus': 'notFlagged'},
                  },
                ];
          for (final data in malformed) {
            h.transport.handler = (_) => _json(data);
            _problem(
              await h.provider.observeFlags(h.identity(), lease: h.lease),
              MailProblemCode.providerFailure,
            );
          }
        },
      );

      test(
        '${service.name} invalid scope and stale/cancelled leases avoid tokens',
        () async {
          final h = _Harness(service);
          _problem(
            await h.provider.observeFlags(
              MailOpaqueIdentity(
                account: _other,
                provider: h.identity().provider,
                value: 'message-1',
              ),
              lease: h.lease,
            ),
            MailProblemCode.invalidInput,
          );
          _problem(
            await h.provider.observeFlags(
              MailOpaqueIdentity(
                account: _account,
                provider: service == MailCloudService.gmail
                    ? MailProviderKind.graph
                    : MailProviderKind.gmail,
                value: 'message-1',
              ),
              lease: h.lease,
            ),
            MailProblemCode.invalidInput,
          );
          _problem(
            await h.provider.observeFlags(
              h.identity(),
              lease: MailAccountSession(_other).begin(),
            ),
            MailProblemCode.invalidInput,
          );
          final stale = h.lease;
          h.session.invalidate();
          _problem(
            await h.provider.observeFlags(h.identity(), lease: stale),
            MailProblemCode.staleOperation,
          );
          final cancellation = MailCancellationSource();
          final cancelled = h.session.begin(cancellation: cancellation.token);
          cancellation.cancel();
          _problem(
            await h.provider.observeFlags(h.identity(), lease: cancelled),
            MailProblemCode.cancelled,
          );
          expect(h.tokens.calls, isEmpty);
          expect(h.transport.requests, isEmpty);
        },
      );

      test(
        '${service.name} late flags cannot revive a retired account',
        () async {
          final h = _Harness(service);
          final started = Completer<void>();
          final released = Completer<MailCloudHttpResponse>();
          h.transport.handler = (_) {
            started.complete();
            return released.future;
          };
          final pending = h.provider.observeFlags(h.identity(), lease: h.lease);
          await started.future;
          h.session.invalidate();
          _problem(await pending, MailProblemCode.staleOperation);
          released.complete(
            _json(
              service == MailCloudService.gmail
                  ? {
                      'id': 'message-1',
                      'labelIds': ['STARRED'],
                    }
                  : {
                      'id': 'message-1',
                      'isRead': false,
                      'isDraft': false,
                      'flag': {'flagStatus': 'flagged'},
                    },
            ),
          );
          await Future<void>.delayed(Duration.zero);
          expect(h.transport.mailRequests, hasLength(1));
          expect(h.transport.mailRequests.single.method, 'GET');
        },
      );

      test(
        '${service.name} oversized metadata cannot settle history',
        () async {
          final h = _Harness(
            service,
            limits: const MailCloudLimits(maxHeaderBytes: 128),
          );
          h.transport.handler = (_) => _json(
            service == MailCloudService.gmail
                ? {
                    'id': 'message-1',
                    'labelIds': ['UNREAD'],
                    'unexpected': 'x' * 256,
                  }
                : {
                    'id': 'message-1',
                    'isRead': false,
                    'isDraft': false,
                    'flag': {'flagStatus': 'notFlagged'},
                    'unexpected': 'x' * 256,
                  },
          );
          _problem(
            await h.provider.observeFlags(h.identity(), lease: h.lease),
            MailProblemCode.quotaExceeded,
          );
        },
      );
    }
  });

  for (final service in MailCloudService.values) {
    for (final status in [429, 499, 410]) {
      test(
        '${service.name} dispatched HTTP $status stops later bulk writes',
        () async {
          final h = _Harness(service);
          h.transport.handler = (_) => _error(status, retry: '90');
          final report = await MailBulkFlagCoordinator().run(
            plan: MailBulkFlagPlan(
              id: 'ambiguous-cloud-response',
              mailbox: _mailbox,
              provider: h.identity().provider,
              action: MailBulkFlagAction.flag,
              messages: [h.identity('one'), h.identity('two')],
            ),
            lease: h.lease,
            apply: (operation, lease) async => MailBulkFlagAttempt.fromResult(
              await h.provider.apply(operation, lease),
            ),
            isScopeCurrent: () => true,
          );
          final limited = status == 429;
          expect(report.uncertainCount, limited ? 0 : 1);
          expect(report.failedCount, limited ? 1 : 0);
          expect(report.unattemptedCount, 1);
          expect(report.items.first.problem?.mutationMayHaveOccurred, !limited);
          expect(
            report.stopReason,
            limited
                ? MailBulkFlagStopReason.rateLimited
                : MailBulkFlagStopReason.uncertain,
          );
          expect(report.requiresRefresh, !limited);
          if (limited) {
            expect(
              report.items.first.problem?.code,
              MailProblemCode.quotaExceeded,
            );
            expect(
              report.items.first.problem?.retryAfter,
              const Duration(seconds: 90),
            );
          }
          expect(h.transport.mailRequests, hasLength(1));
        },
      );
    }

    test(
      '${service.name} bulk distinguishes explicit rejection and uncertain write',
      () async {
        final h = _Harness(service);
        var calls = 0;
        h.transport.handler = (request) {
          calls++;
          if (calls == 1) return _error(409);
          if (calls == 3) return _error(503);
          return _json(
            service == MailCloudService.gmail
                ? {
                    'id': 'two',
                    'labelIds': ['INBOX'],
                  }
                : {'id': 'two', 'isRead': true},
          );
        };
        final report = await MailBulkFlagCoordinator().run(
          plan: MailBulkFlagPlan(
            id: 'cloud-bulk',
            mailbox: _mailbox,
            provider: h.identity().provider,
            action: MailBulkFlagAction.markRead,
            messages: [
              h.identity('one'),
              h.identity('two'),
              h.identity('three'),
              h.identity('four'),
            ],
          ),
          lease: h.lease,
          apply: (operation, lease) async => MailBulkFlagAttempt.fromResult(
            await h.provider.apply(operation, lease),
          ),
          isScopeCurrent: () => true,
        );
        expect(report.items.map((result) => result.outcome), [
          MailBulkFlagOutcome.failed,
          MailBulkFlagOutcome.confirmed,
          MailBulkFlagOutcome.uncertain,
          MailBulkFlagOutcome.unattempted,
        ]);
        expect(report.items.first.problem?.code, MailProblemCode.conflict);
        expect(report.items.first.problem?.mutationMayHaveOccurred, isFalse);
        expect(report.items[2].problem?.code, MailProblemCode.conflict);
        expect(report.items[2].problem?.mutationMayHaveOccurred, isTrue);
        expect(calls, 3);
        expect(h.transport.mailRequests, hasLength(3));
        expect(report.requiresRefresh, isTrue);
      },
    );

    for (final possible in [false, true]) {
      test(
        '${service.name} transport failure preserves mutation evidence $possible',
        () async {
          final h = _Harness(service);
          h.transport.handler = (_) => throw MailCloudException(
            const MailProblem(MailProblemCode.unavailable),
            requestMayHaveReachedServer: possible,
          );
          final result = await h.provider.apply(
            MailSetFlagged(
              id: 'failed-dispatch',
              message: h.identity(),
              flagged: true,
            ),
            h.lease,
          );
          final problem = (result as MailFailure<MailUnit>).problem;
          expect(problem.mutationMayHaveOccurred, possible);
          expect(
            problem.code,
            possible ? MailProblemCode.conflict : MailProblemCode.unavailable,
          );
          expect(h.transport.mailRequests, hasLength(1));
        },
      );
    }
  }

  for (final service in MailCloudService.values) {
    group(service.name, () {
      test(
        'capabilities verifies mailbox and reports only implemented operations',
        () async {
          final h = _Harness(service);
          final capabilities = _value(await h.provider.capabilities(h.lease));
          expect(capabilities.supports(MailCapability.mail), isTrue);
          expect(capabilities.supports(MailCapability.send), isTrue);
          expect(capabilities.supports(MailCapability.delete), isTrue);
          expect(
            capabilities.supports(MailCapability.archive),
            service == MailCloudService.gmail,
          );
          expect(
            capabilities.supports(MailCapability.move),
            service == MailCloudService.microsoft365,
          );
          expect(
            capabilities.supports(MailCapability.labels),
            service == MailCloudService.gmail,
          );
          expect(h.transport.requests, hasLength(1));
        },
      );

      test(
        'wrong signed-in account is rejected before any mailbox operation',
        () async {
          final h = _Harness(service, address: 'different@example.test');
          _problem(
            await h.provider.listMailboxes(h.lease),
            MailProblemCode.permissionDenied,
          );
          expect(h.transport.mailRequests, isEmpty);
        },
      );

      test(
        'profile authentication refresh is bounded and verifies refreshed identity',
        () async {
          final h = _Harness(service);
          h.transport.profileHandler = (request) {
            if (request.headers['Authorization'] ==
                'Bearer initial-secret-token') {
              return _error(401);
            }
            return _json(
              service == MailCloudService.gmail
                  ? {'emailAddress': 'other@example.test'}
                  : {'id': 'other', 'mail': 'other@example.test'},
            );
          };
          _problem(
            await h.provider.capabilities(h.lease),
            MailProblemCode.permissionDenied,
          );
          expect(h.tokens.calls, [false, true]);
          expect(h.transport.mailRequests, isEmpty);
        },
      );

      test('repeated profile 401 stops after one refresh', () async {
        final h = _Harness(service);
        h.transport.profileHandler = (_) => _error(401);
        _problem(
          await h.provider.capabilities(h.lease),
          MailProblemCode.authenticationRequired,
        );
        expect(h.tokens.calls, [false, true]);
        expect(h.transport.requests, hasLength(2));
      });

      test(
        'token-source failure and stale tokens never reach transport',
        () async {
          final h = _Harness(service);
          h.tokens.handler = (_) async => const MailFailure(
            MailProblem(MailProblemCode.authenticationRequired),
          );
          _problem(
            await h.provider.capabilities(h.lease),
            MailProblemCode.authenticationRequired,
          );
          h.tokens.handler = (_) async => MailSuccess(
            MailCloudAccessToken(value: 'old', expiresAt: DateTime(2000)),
          );
          _problem(
            await h.provider.capabilities(h.lease),
            MailProblemCode.authenticationRequired,
          );
          expect(h.transport.requests, isEmpty);
        },
      );

      test(
        'unexpected host errors are normalized and logs contain no sensitive text',
        () async {
          final logs = <MailCloudLogEvent>[];
          final h = _Harness(service, log: logs.add);
          h.transport.profileHandler = (_) =>
              throw StateError('secret-token owner@example.test private body');
          _problem(
            await h.provider.capabilities(h.lease),
            MailProblemCode.providerFailure,
          );
          final text = jsonEncode(logs.map((event) => event.toJson()).toList());
          for (final secret in [
            'secret-token',
            'owner@example.test',
            'private body',
            'Authorization',
          ]) {
            expect(text, isNot(contains(secret)));
          }
          expect(logs.first.stage, MailCloudLogStage.started);
          expect(logs.last.problemCode, MailProblemCode.providerFailure);
        },
      );

      test('throwing logger cannot fail a successful operation', () async {
        final h = _Harness(
          service,
          log: (_) => throw StateError('logger failed'),
        );
        _value(await h.provider.capabilities(h.lease));
      });

      test(
        'account lease and cancellation are checked before acquiring credentials',
        () async {
          final h = _Harness(service);
          _problem(
            await h.provider.capabilities(MailAccountSession(_other).begin()),
            MailProblemCode.invalidInput,
          );
          final cancelled = h.lease;
          h.session.invalidate();
          _problem(
            await h.provider.capabilities(cancelled),
            MailProblemCode.staleOperation,
          );
          expect(h.tokens.calls, isEmpty);
        },
      );

      test(
        'invalid identity, mailbox and page bounds do not touch credentials',
        () async {
          final h = _Harness(service);
          _problem(await h.headers(limit: 0), MailProblemCode.invalidInput);
          _problem(await h.headers(limit: 101), MailProblemCode.invalidInput);
          _problem(
            await h.provider.fetchHeaders(
              MailMailboxId('INBOX', account: _other),
              limit: 1,
              lease: h.lease,
            ),
            MailProblemCode.invalidInput,
          );
          _problem(
            await h.provider.fetchMessage(
              MailOpaqueIdentity(
                account: _other,
                provider: MailProviderKind.gmail,
                value: 'a',
              ),
              budget: const MailReadBudget(),
              lease: h.lease,
            ),
            MailProblemCode.invalidInput,
          );
          expect(h.tokens.calls, isEmpty);
        },
      );

      test('bounded operation timeout prevents later mailbox work', () async {
        final h = _Harness(
          service,
          limits: const MailCloudLimits(
            operationTimeout: Duration(milliseconds: 30),
          ),
        );
        final gate = Completer<MailCloudHttpResponse>();
        h.transport.profileHandler = (_) => gate.future;
        _problem(
          await h.provider.listMailboxes(h.lease),
          MailProblemCode.unavailable,
        );
        gate.complete(
          _json(
            service == MailCloudService.gmail
                ? {'emailAddress': _address}
                : {'id': 'id', 'mail': _address},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 1));
        expect(h.transport.mailRequests, isEmpty);
      });

      test(
        'parallel operations fail safely and disposal closes only transport',
        () async {
          final h = _Harness(service);
          final gate = Completer<MailCloudHttpResponse>();
          h.transport.profileHandler = (_) => gate.future;
          final first = h.provider.capabilities(h.lease);
          _problem(
            await h.provider.capabilities(h.lease),
            MailProblemCode.unavailable,
          );
          h.provider.dispose();
          _problem(await first, MailProblemCode.staleOperation);
          gate.complete(_json({}));
          expect(h.transport.closed, isTrue);
          expect(h.tokens.disposed, isFalse);
          _problem(
            await h.provider.capabilities(h.lease),
            MailProblemCode.staleOperation,
          );
        },
      );

      test(
        'HTTP errors carry useful safe classifications and retry delay',
        () async {
          final h = _Harness(service);
          for (final pair in <(int, MailProblemCode)>[
            (403, MailProblemCode.permissionDenied),
            (429, MailProblemCode.quotaExceeded),
            (503, MailProblemCode.unavailable),
            (302, MailProblemCode.providerFailure),
          ]) {
            h.transport.profileHandler = (_) => _error(pair.$1, retry: '42');
            final problem = _problem(
              await h.provider.capabilities(h.lease),
              pair.$2,
            );
            if (pair.$1 == 429 || pair.$1 == 503) {
              expect(problem.retryAfter, const Duration(seconds: 42));
            }
          }
          expect(h.transport.requests, hasLength(4));
        },
      );

      test(
        'malformed and oversized success responses are never empty success',
        () async {
          final h = _Harness(
            service,
            limits: const MailCloudLimits(maxResponseBytes: 1024),
          );
          h.transport.profileHandler = (_) => MailCloudHttpResponse(
            statusCode: 200,
            body: utf8.encode('{broken'),
          );
          _problem(
            await h.provider.capabilities(h.lease),
            MailProblemCode.providerFailure,
          );
          h.transport.profileHandler = (_) => MailCloudHttpResponse(
            statusCode: 200,
            body: List.filled(1025, 32),
          );
          _problem(
            await h.provider.capabilities(h.lease),
            MailProblemCode.quotaExceeded,
          );
        },
      );

      test('request budget prevents unbounded service traversal', () async {
        final h = _Harness(
          service,
          limits: const MailCloudLimits(maxRequestsPerOperation: 1),
        );
        _problem(
          await h.provider.listMailboxes(h.lease),
          MailProblemCode.quotaExceeded,
        );
        expect(h.transport.requests, hasLength(1));
      });

      test(
        'raw MIME retrieval reuses bounded codec and stable scoped identity',
        () async {
          final h = _Harness(service);
          h.transport.handler = (_) => service == MailCloudService.gmail
              ? _json({
                  'id': 'message-1',
                  'raw': base64Url.encode(utf8.encode(_wireText)),
                })
              : MailCloudHttpResponse(
                  statusCode: 200,
                  body: utf8.encode(_wireText),
                );
          final result = _value(
            await h.provider.fetchMessage(
              h.identity(),
              budget: const MailReadBudget(),
              lease: h.lease,
            ),
          );
          expect(result.envelope.subject, 'Private subject');
          expect(result.body.plainText, contains('Private body'));
          expect(result.remoteIdentity, h.identity());
          expect(result.localId, cloudMessageId(h.identity()));
          _problem(
            await h.provider.fetchMessage(
              h.identity(),
              budget: const MailReadBudget(maxRawBytes: 10),
              lease: h.lease,
            ),
            MailProblemCode.quotaExceeded,
          );
          expect(
            h.transport.lastResponseLimit,
            service == MailCloudService.gmail
                ? const MailCloudLimits().maxHeaderBytes + 16
                : 10,
          );
        },
      );

      test(
        'successful API sends restore hidden recipients without modifying frozen wire',
        () async {
          final h = _Harness(service);
          final message = _prepared();
          final original = message.wireHash;
          h.transport.handler = (request) {
            final encoded = service == MailCloudService.gmail
                ? (jsonDecode(utf8.decode(request.body))
                          as Map<String, Object?>)['raw']
                      as String
                : ascii.decode(request.body);
            final sent = utf8.decode(base64.decode(encoded));
            expect(sent, startsWith('Bcc: hidden@example.test\r\n'));
            expect(sent, contains('To: visible@example.test\r\n'));
            return service == MailCloudService.gmail
                ? _json({'id': 'sent-id'})
                : MailCloudHttpResponse(statusCode: 202);
          };
          final result = await h.send(message: message);
          expect(result.outcome, MailSubmissionOutcome.accepted);
          expect(result.recipients, isEmpty);
          expect(message.wireHash, original);
          expect(
            utf8.decode(message.wire.bytes),
            isNot(contains('hidden@example.test')),
          );
          expect(h.transport.mailRequests, hasLength(1));
        },
      );

      test(
        'sender mismatch and unapproved visible recipient cannot send',
        () async {
          final h = _Harness(service);
          for (final message in [
            _prepared(sender: 'spoof@example.test'),
            _prepared(recipients: const ['hidden@example.test']),
            _prepared(wire: _wireText.replaceFirst('To:', 'Bcc:')),
            _prepared(account: _other),
          ]) {
            final result = await h.send(message: message);
            expect(result.outcome, MailSubmissionOutcome.rejected);
            expect(result.problem?.code, MailProblemCode.invalidInput);
          }
          expect(h.transport.requests, isEmpty);
        },
      );

      test(
        'potentially accepted send is uncertain and is attempted exactly once',
        () async {
          final h = _Harness(service);
          for (final response in [
            _error(500),
            MailCloudHttpResponse(
              statusCode: 200,
              body: utf8.encode('{malformed'),
            ),
            MailCloudHttpResponse(statusCode: 408),
          ]) {
            h.transport.requests.clear();
            h.transport.handler = (_) => response;
            expect((await h.send()).outcome, MailSubmissionOutcome.uncertain);
            expect(h.transport.mailRequests, hasLength(1));
          }
          h.transport.requests.clear();
          h.transport.handler = (_) =>
              throw StateError('socket vanished after write');
          expect((await h.send()).outcome, MailSubmissionOutcome.uncertain);
          expect(h.transport.mailRequests, hasLength(1));
        },
      );

      test(
        'definite send rejection is distinguished from a lost response',
        () async {
          final h = _Harness(service);
          h.transport.handler = (_) => _error(403);
          expect((await h.send()).outcome, MailSubmissionOutcome.rejected);
          h.transport.requests.clear();
          h.transport.handler = (_) => _error(429, retry: '90');
          final throttled = await h.send();
          expect(throttled.outcome, MailSubmissionOutcome.retryableFailure);
          expect(throttled.problem?.code, MailProblemCode.quotaExceeded);
          expect(throttled.problem?.retryAfter, const Duration(seconds: 90));
          expect(h.transport.mailRequests, hasLength(1));
          h.transport.handler = (_) => throw const MailCloudException(
            MailProblem(MailProblemCode.unavailable),
          );
          expect(
            (await h.send()).outcome,
            MailSubmissionOutcome.retryableFailure,
          );
          h.transport.handler = (_) => throw const MailCloudException(
            MailProblem(MailProblemCode.unavailable),
            requestMayHaveReachedServer: true,
          );
          expect((await h.send()).outcome, MailSubmissionOutcome.uncertain);
        },
      );

      test(
        'unfamiliar explicit send rejection retains submission policy',
        () async {
          final h = _Harness(service);
          h.transport.handler = (_) => _error(499);
          final result = await h.send();
          expect(result.outcome, MailSubmissionOutcome.retryableFailure);
          expect(result.problem?.code, MailProblemCode.providerFailure);
          expect(result.problem?.mutationMayHaveOccurred, isFalse);
          expect(h.transport.mailRequests, hasLength(1));
        },
      );

      for (final status in const [404, 409, 410, 412]) {
        test(
          'definite send $status is rejected without uncertainty or replay',
          () async {
            final h = _Harness(service);
            h.transport.handler = (_) => _error(status);
            final result = await h.send();
            expect(result.outcome, MailSubmissionOutcome.rejected);
            expect(result.problem?.code, MailProblemCode.invalidInput);
            expect(h.transport.mailRequests, hasLength(1));
          },
        );
      }

      test(
        'profile 404 before submission is a definite unsent failure',
        () async {
          final h = _Harness(service);
          h.transport.profileHandler = (_) => _error(404);
          final result = await h.send();
          expect(result.outcome, MailSubmissionOutcome.rejected);
          expect(result.problem?.code, MailProblemCode.invalidInput);
          expect(h.transport.mailRequests, isEmpty);
        },
      );

      test('cancellation after send starts is uncertain', () async {
        final h = _Harness(service);
        h.transport.handler = (_) {
          h.session.invalidate();
          return service == MailCloudService.gmail
              ? _json({'id': 'sent'})
              : MailCloudHttpResponse(statusCode: 202);
        };
        expect((await h.send()).outcome, MailSubmissionOutcome.uncertain);
      });

      test('unconfirmed mutation is conflict, never success', () async {
        final h = _Harness(service);
        h.transport.handler = (_) => _json(
          service == MailCloudService.gmail
              ? {
                  'id': 'message-1',
                  'labelIds': ['UNREAD'],
                }
              : {'id': 'message-1', 'isRead': false},
        );
        _problem(
          await h.provider.apply(
            MailSetRead(id: 'op', message: h.identity(), read: true),
            h.lease,
          ),
          MailProblemCode.conflict,
        );
        expect(h.transport.mailRequests, hasLength(1));
      });
    });
  }

  group('cloud boundary regressions', () {
    for (final service in MailCloudService.values) {
      test(
        '${service.name} rejects duplicate or resent delivery headers',
        () async {
          final h = _Harness(service);
          for (final header in [
            'To: attacker@example.test\r\n',
            'From: attacker@example.test\r\n',
            'Bcc: \r\n',
            'Resent-To: attacker@example.test\r\n',
            'Sender: attacker@example.test\r\n',
          ]) {
            final result = await h.send(
              message: _prepared(wire: '$header$_wireText'),
            );
            expect(result.outcome, MailSubmissionOutcome.rejected);
            expect(result.problem?.code, MailProblemCode.invalidInput);
          }
          expect(h.transport.requests, isEmpty);
        },
      );

      test(
        '${service.name} pending send timeout remains uncertain after late response',
        () async {
          final h = _Harness(
            service,
            limits: const MailCloudLimits(
              operationTimeout: Duration(seconds: 1),
            ),
          );
          final gate = Completer<MailCloudHttpResponse>();
          h.transport.handler = (_) => gate.future;
          final result = await h.send();
          expect(
            h.transport.mailRequests,
            hasLength(1),
            reason: 'This case requires the deadline to expire after dispatch.',
          );
          expect(result.outcome, MailSubmissionOutcome.uncertain);
          gate.complete(
            service == MailCloudService.gmail
                ? _json({'id': 'sent'})
                : MailCloudHttpResponse(statusCode: 202),
          );
          await Future<void>.delayed(const Duration(milliseconds: 1));
          expect(h.transport.mailRequests, hasLength(1));
        },
      );

      test(
        '${service.name} corrupt cursor is rejected before account lookup',
        () async {
          final h = _Harness(service);
          for (final value in ['{broken', '{}', '[]', 'x' * 16001]) {
            _problem(
              await h.headers(
                cursor: MailCursor(mailbox: _mailbox, value: value),
              ),
              MailProblemCode.invalidInput,
            );
          }
          expect(h.transport.requests, isEmpty);
        },
      );

      test(
        '${service.name} successful verbose logs expose only structured counters',
        () async {
          final events = <MailCloudLogEvent>[];
          final h = _Harness(service, log: events.add);
          h.transport.handler = (_) => service == MailCloudService.gmail
              ? _json({
                  'id': 'message-1',
                  'raw': base64Url.encode(utf8.encode(_wireText)),
                })
              : MailCloudHttpResponse(
                  statusCode: 200,
                  body: utf8.encode(_wireText),
                );
          _value(
            await h.provider.fetchMessage(
              h.identity(),
              budget: const MailReadBudget(),
              lease: h.lease,
            ),
          );
          final text = jsonEncode(
            events.map((event) => event.toJson()).toList(),
          );
          for (final value in [
            'Private subject',
            'Private body',
            'example.test',
            'secret-token',
            'message-1',
            'https://',
          ]) {
            expect(text, isNot(contains(value)));
          }
          expect(
            events.where((event) => event.stage == MailCloudLogStage.completed),
            hasLength(1),
          );
          expect(
            events.where((event) => event.stage == MailCloudLogStage.response),
            hasLength(2),
          );
        },
      );
    }

    test(
      'Gmail metadata requests only projection headers and accepts legal folding',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (request) {
          if (request.uri.path.endsWith('/messages')) {
            return _json({
              'messages': [
                {'id': 'folded'},
              ],
            });
          }
          expect(
            request.uri.queryParametersAll['metadataHeaders'],
            containsAll(['Subject', 'From', 'References']),
          );
          expect(
            request.uri.queryParametersAll['metadataHeaders'],
            isNot(contains('Received')),
          );
          return _json(_gmailItem('folded', subject: 'Folded\r\n\tsubject'));
        };
        expect(
          _value(await h.headers()).messages.single.envelope.subject,
          'Folded subject',
        );
      },
    );

    test(
      'Gmail no-label messages produce membership tombstones after removal',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (request) {
          if (request.uri.path.endsWith('/messages')) return _json({});
          if (request.uri.path.endsWith('/history')) {
            return _json({
              'historyId': '101',
              'history': [
                {
                  'id': '101',
                  'labelsRemoved': [
                    {
                      'message': {'id': 'a'},
                      'labelIds': ['INBOX'],
                    },
                  ],
                },
              ],
            });
          }
          final item = _gmailItem('a')..remove('labelIds');
          return _json(item);
        };
        final initial = _value(await h.changes());
        final changes = _value(await h.changes(cursor: initial.next));
        expect(changes.tombstones, [h.identity('a')]);
        expect(changes.upserts, isEmpty);
      },
    );

    test(
      'Gmail history pagination retains start checkpoint until final page',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (request) {
          if (request.uri.path.endsWith('/messages')) return _json({});
          expect(request.uri.queryParameters['startHistoryId'], '100');
          return _json(
            request.uri.queryParameters['pageToken'] == null
                ? {'historyId': '250', 'nextPageToken': 'h2'}
                : {'historyId': '300'},
          );
        };
        final initial = _value(await h.changes());
        final first = _value(await h.changes(cursor: initial.next));
        expect(first.hasMore, isTrue);
        final second = _value(await h.changes(cursor: first.next));
        expect(second.hasMore, isFalse);
        final data =
            (jsonDecode(second.next.value) as Map<String, Object?>)['data']
                as Map<String, Object?>;
        expect(data['start'], '300');
      },
    );

    test(
      'Gmail repeated browse token is rejected without claiming completion',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (_) => _json({'nextPageToken': 'same'});
        final first = _value(await h.headers());
        _problem(
          await h.headers(cursor: first.next),
          MailProblemCode.providerFailure,
        );
      },
    );

    test(
      'Gmail history overlarge pending cursor fails without committing a partial page',
      () async {
        final h = _Harness(
          MailCloudService.gmail,
          limits: const MailCloudLimits(maxCursorBytes: 512),
        );
        h.transport.handler = (request) =>
            request.uri.path.endsWith('/messages')
            ? _json({})
            : _json({
                'historyId': '200',
                'history': [
                  {
                    'id': '101',
                    'messages': [
                      for (var i = 0; i < 40; i++)
                        {'id': 'message-$i-with-a-long-id'},
                    ],
                  },
                ],
              });
        final initial = _value(await h.changes(limit: 1));
        _problem(
          await h.changes(cursor: initial.next, limit: 1),
          MailProblemCode.quotaExceeded,
        );
        expect(
          h.transport.mailRequests.where(
            (r) => r.uri.path.contains('/messages/'),
          ),
          isEmpty,
        );
      },
    );

    test(
      'Graph canonical user links are bound to verified profile identity',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        for (final actor in ['users/remote-user-1', "users('remote-user-1')"]) {
          final next =
              'https://graph.microsoft.com/v1.0/$actor/mailFolders/INBOX/messages?%24skiptoken=2';
          h.transport.handler = (request) => _json({
            'value': <Object?>[],
            if (!request.uri.queryParameters.containsKey(r'$skiptoken'))
              '@odata.nextLink': next,
          });
          final first = _value(await h.headers());
          _value(await h.headers(cursor: first.next));
          expect(h.transport.mailRequests.last.uri.toString(), next);
        }
        h.transport.handler = (_) => _json({
          'value': <Object?>[],
          '@odata.nextLink':
              'https://graph.microsoft.com/v1.0/users/other-user/mailFolders/INBOX/messages?%24skiptoken=2',
        });
        _problem(await h.headers(), MailProblemCode.invalidInput);
        expect(
          h.transport.requests.any(
            (request) => request.uri.path.contains('other-user'),
          ),
          isFalse,
        );
      },
    );

    test(
      'Graph delta page preference stays bounded across continuations',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        h.transport.handler = (request) {
          expect(
            request.headers['Prefer'],
            'IdType="ImmutableId", odata.maxpagesize=2',
          );
          return _json({
            'value': <Object?>[],
            '@odata.deltaLink': _next(delta: true),
          });
        };
        final first = _value(await h.changes(limit: 2));
        _value(await h.changes(cursor: first.next, limit: 2));
      },
    );

    test(
      'Graph detects recursive folder cycles with no truncated success',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        h.transport.handler = (_) => _json({
          'value': [
            {'id': 'cycle', 'displayName': 'Cycle', 'childFolderCount': 1},
          ],
        });
        _problem(
          await h.provider.listMailboxes(h.lease),
          MailProblemCode.providerFailure,
        );
        expect(h.transport.mailRequests, hasLength(2));
      },
    );
  });

  group('Gmail semantics', () {
    test(
      'labels retain provider IDs and reject duplicates or oversize collections',
      () async {
        final h = _Harness(
          MailCloudService.gmail,
          limits: const MailCloudLimits(maxMailboxes: 1),
        );
        h.transport.handler = (_) => _json({
          'labels': [
            {'id': 'INBOX', 'name': 'Inbox'},
          ],
        });
        final result = _value(await h.provider.listMailboxes(h.lease));
        expect(result.single.isLabel, isTrue);
        expect(result.single.id, _mailbox);
        h.transport.handler = (_) => _json({
          'labels': [
            {'id': 'INBOX', 'name': 'Inbox'},
            {'id': 'work', 'name': 'Work'},
          ],
        });
        _problem(
          await h.provider.listMailboxes(h.lease),
          MailProblemCode.quotaExceeded,
        );
        h.transport.handler = (_) => _json({
          'labels': [
            {'id': 'INBOX', 'name': 'Inbox'},
            {'id': 'INBOX', 'name': 'Inbox'},
          ],
        });
        _problem(
          await h.provider.listMailboxes(h.lease),
          MailProblemCode.providerFailure,
        );
      },
    );

    test(
      'headers page metadata, observe flags and reject foreign cursors',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (request) =>
            request.uri.path.endsWith('/messages')
            ? _json({
                'messages': [
                  {'id': 'a'},
                ],
                'nextPageToken': 'next',
              })
            : _json(_gmailItem('a', labels: ['INBOX', 'STARRED']));
        final page = _value(await h.headers());
        expect(page.messages.single.envelope.subject, 'Subject');
        expect(page.messages.single.flags?.isRead, isTrue);
        expect(page.messages.single.flags?.isFlagged, isTrue);
        final other = MailMailboxId('OTHER', account: _account);
        _problem(
          await h.provider.fetchHeaders(
            other,
            cursor: page.next,
            limit: 10,
            lease: h.lease,
          ),
          MailProblemCode.invalidInput,
        );
        _problem(
          await h.changes(cursor: page.next),
          MailProblemCode.invalidInput,
        );
        final renamed = _Harness(
          MailCloudService.gmail,
          address: 'renamed@example.test',
        );
        _problem(
          await renamed.headers(cursor: page.next),
          MailProblemCode.invalidInput,
        );
        expect(renamed.transport.requests, isEmpty);
      },
    );

    test(
      'forged metadata header injection and mismatched message IDs fail closed',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (request) =>
            request.uri.path.endsWith('/messages')
            ? _json({
                'messages': [
                  {'id': 'a'},
                ],
              })
            : _json(
                _gmailItem('a', subject: 'hello\r\nBcc: attacker@example.test'),
              );
        _problem(await h.headers(), MailProblemCode.providerFailure);
        h.transport.handler = (request) =>
            request.uri.path.endsWith('/messages')
            ? _json({
                'messages': [
                  {'id': 'a'},
                ],
              })
            : _json(_gmailItem('b'));
        _problem(await h.headers(), MailProblemCode.providerFailure);
      },
    );

    test('a disappeared listed message is not a fabricated header', () async {
      final h = _Harness(MailCloudService.gmail);
      h.transport.handler = (request) => request.uri.path.endsWith('/messages')
          ? _json({
              'messages': [
                {'id': 'a'},
              ],
            })
          : _error(404);
      expect(_value(await h.headers()).messages, isEmpty);
    });

    test('move is explicitly unsupported and makes no request', () async {
      final h = _Harness(MailCloudService.gmail);
      _problem(
        await h.provider.apply(
          MailMove(id: 'move', message: h.identity(), destination: _mailbox),
          h.lease,
        ),
        MailProblemCode.unsupported,
      );
      expect(h.transport.requests, isEmpty);
    });

    test(
      'read, star and trash use exact targeted changes and require confirmation',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (request) {
          expect(request.method, 'POST');
          if (request.uri.path.endsWith('/trash')) {
            return _json({
              'id': 'message-1',
              'labelIds': ['TRASH'],
            });
          }
          final Object? body = jsonDecode(utf8.decode(request.body));
          if ((body as Map<String, Object?>).containsKey('removeLabelIds')) {
            expect(body, {
              'removeLabelIds': ['UNREAD'],
            });
            return _json({
              'id': 'message-1',
              'labelIds': ['INBOX'],
            });
          }
          expect(body, {
            'addLabelIds': ['STARRED'],
          });
          return _json({
            'id': 'message-1',
            'labelIds': ['INBOX', 'STARRED'],
          });
        };
        _value(
          await h.provider.apply(
            MailSetRead(id: 'r', message: h.identity(), read: true),
            h.lease,
          ),
        );
        _value(
          await h.provider.apply(
            MailSetFlagged(id: 'f', message: h.identity(), flagged: true),
            h.lease,
          ),
        );
        _value(
          await h.provider.apply(
            MailDelete(id: 'd', message: h.identity()),
            h.lease,
          ),
        );
        expect(
          h.transport.mailRequests.any((r) => r.method == 'DELETE'),
          isFalse,
        );
      },
    );

    test(
      'snapshot checkpoint starts before listing and catches concurrent changes',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (request) {
          if (request.uri.path.endsWith('/messages')) {
            return _json({
              'messages': [
                {'id': 'a'},
              ],
            });
          }
          if (request.uri.path.endsWith('/history')) {
            expect(request.uri.queryParameters['startHistoryId'], '100');
            expect(request.uri.queryParameters.containsKey('labelId'), isFalse);
            return _json({
              'historyId': '200',
              'history': [
                {
                  'id': '101',
                  'labelsRemoved': [
                    {
                      'message': {'id': 'a'},
                      'labelIds': ['INBOX'],
                    },
                  ],
                },
              ],
            });
          }
          return _json(
            _gmailItem(
              'a',
              labels:
                  h.transport.requests
                      .where((r) => r.uri.path.endsWith('/history'))
                      .isEmpty
                  ? ['INBOX']
                  : ['OTHER'],
            ),
          );
        };
        final first = _value(await h.changes());
        expect(first.resetRequired, isTrue);
        expect(first.hasMore, isTrue);
        expect(first.upserts, hasLength(1));
        final second = _value(await h.changes(cursor: first.next));
        expect(second.resetRequired, isFalse);
        expect(second.hasMore, isFalse);
        expect(second.tombstones, [h.identity('a')]);
        expect(second.upserts, isEmpty);
      },
    );

    test('snapshot paging only resets membership on first page', () async {
      final h = _Harness(MailCloudService.gmail);
      h.transport.handler = (request) {
        if (request.uri.path.endsWith('/messages')) {
          return _json(
            request.uri.queryParameters['pageToken'] == null
                ? {
                    'messages': [
                      {'id': 'a'},
                    ],
                    'nextPageToken': 'p2',
                  }
                : {
                    'messages': [
                      {'id': 'b'},
                    ],
                  },
          );
        }
        return _json(_gmailItem(request.uri.pathSegments.last));
      };
      final first = _value(await h.changes(limit: 1));
      final second = _value(await h.changes(cursor: first.next, limit: 1));
      expect(first.resetRequired, isTrue);
      expect(second.resetRequired, isFalse);
      expect(second.upserts.single.remote, h.identity('b'));
    });

    test(
      'history changes deduplicate IDs and persist bounded pending detail work',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (request) {
          if (request.uri.path.endsWith('/messages')) return _json({});
          if (request.uri.path.endsWith('/history')) {
            return _json({
              'historyId': '200',
              'history': [
                {
                  'id': '101',
                  'messages': [
                    {'id': 'a'},
                    {'id': 'b'},
                    {'id': 'a'},
                  ],
                },
              ],
            });
          }
          return request.uri.pathSegments.last == 'a'
              ? _json(_gmailItem('a'))
              : _error(404);
        };
        final first = _value(await h.changes(limit: 1));
        final changes = _value(await h.changes(cursor: first.next, limit: 1));
        expect(changes.upserts.single.remote, h.identity('a'));
        expect(changes.hasMore, isTrue);
        final pending = _value(await h.changes(cursor: changes.next, limit: 1));
        expect(pending.tombstones, [h.identity('b')]);
        expect(pending.hasMore, isFalse);
        expect(
          h.transport.requests.where((r) => r.uri.path.endsWith('/history')),
          hasLength(1),
        );
      },
    );

    test(
      'expired history resets from a new profile baseline and revision advances',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (request) =>
            request.uri.path.endsWith('/history') ? _error(404) : _json({});
        final first = _value(await h.changes());
        h.transport.profileHandler = (_) =>
            _json({'emailAddress': _address, 'historyId': '300'});
        final reset = _value(await h.changes(cursor: first.next));
        expect(reset.resetRequired, isTrue);
        expect(reset.next.value, isNot(first.next.value));
        expect(
          ((jsonDecode(reset.next.value) as Map<String, Object?>)['data']
              as Map<String, Object?>)['start'],
          '300',
        );
      },
    );

    test(
      'empty history advances local revision without inventing deletions',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.handler = (request) => request.uri.path.endsWith('/history')
            ? _json({'historyId': '100'})
            : _json({});
        final first = _value(await h.changes());
        final second = _value(await h.changes(cursor: first.next));
        final third = _value(await h.changes(cursor: second.next));
        expect(second.hasMore, isFalse);
        expect(third.next.value, isNot(second.next.value));
        expect(third.tombstones, isEmpty);
      },
    );

    test(
      '403 quota reason maps to retryable quota without exposing provider text',
      () async {
        final h = _Harness(MailCloudService.gmail);
        h.transport.profileHandler = (_) =>
            _error(403, code: 'userRateLimitExceeded', retry: '17');
        final problem = _problem(
          await h.provider.capabilities(h.lease),
          MailProblemCode.quotaExceeded,
        );
        expect(problem.retryAfter, const Duration(seconds: 17));
      },
    );
  });

  group('Graph semantics', () {
    test(
      'nested folder traversal follows pages and retains immutable ID preference',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        h.transport.handler = (request) {
          if (request.uri.path.endsWith('/childFolders')) {
            return _json({
              'value': [
                {'id': 'child', 'displayName': 'Child', 'childFolderCount': 0},
              ],
            });
          }
          return _json({
            'value': [
              {'id': 'INBOX', 'displayName': 'Inbox', 'childFolderCount': 1},
            ],
          });
        };
        final folders = _value(await h.provider.listMailboxes(h.lease));
        expect(folders.map((f) => f.id.value), ['INBOX', 'child']);
        for (final request in h.transport.requests) {
          expect(request.headers['Prefer'], 'IdType="ImmutableId"');
        }
      },
    );

    test('headers and cursor preserve ID case and page URLs', () async {
      final h = _Harness(MailCloudService.microsoft365);
      h.transport.handler = (request) => _json({
        'value': [_graphItem('AaBb')],
        if (!request.uri.queryParameters.containsKey(r'$skiptoken'))
          '@odata.nextLink': _next(),
      });
      final first = _value(await h.headers());
      expect(first.messages.single.remote, h.identity('AaBb'));
      final second = _value(await h.headers(cursor: first.next));
      expect(second.next, isNull);
      expect(h.transport.mailRequests.last.uri.toString(), _next());
    });

    test(
      'foreign-host, foreign-folder and fragment continuation URLs are refused',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        for (final url in [
          _next(host: 'attacker.example'),
          _next(folder: 'Other'),
          '${_next()}#secret',
          'http://graph.microsoft.com/v1.0/me/mailFolders/INBOX/messages',
          'https://graph.microsoft.com/v1.0/users/other/messages',
          'https://attacker@graph.microsoft.com/v1.0/me/mailFolders/INBOX/messages',
        ]) {
          h.transport.handler = (_) =>
              _json({'value': <Object?>[], '@odata.nextLink': url});
          _problem(await h.headers(), MailProblemCode.invalidInput);
        }
        expect(
          h.transport.requests.any((r) => r.uri.host != 'graph.microsoft.com'),
          isFalse,
        );
      },
    );

    test('OData parenthesized same-folder continuations are accepted', () async {
      final h = _Harness(MailCloudService.microsoft365);
      const next =
          "https://graph.microsoft.com/v1.0/me/mailfolders('INBOX')/messages?%24skiptoken=2";
      h.transport.handler = (request) => _json({
        'value': <Object?>[],
        if (!request.uri.queryParameters.containsKey(r'$skiptoken'))
          '@odata.nextLink': next,
      });
      final first = _value(await h.headers());
      _value(await h.headers(cursor: first.next));
      expect(h.transport.mailRequests.last.uri.toString(), next);
    });

    test(
      'read, flag, move and recoverable delete require observed confirmation',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        h.transport.handler = (request) {
          if (request.uri.path.endsWith('/deleteditems')) {
            return _json({'id': 'trash-id'});
          }
          final data =
              jsonDecode(utf8.decode(request.body)) as Map<String, Object?>;
          if (request.uri.path.endsWith('/move')) {
            return _json({
              'id': 'message-1',
              'parentFolderId': data['destinationId'],
            }, status: 201);
          }
          return _json({'id': 'message-1', ...data});
        };
        _value(
          await h.provider.apply(
            MailSetRead(id: 'r', message: h.identity(), read: true),
            h.lease,
          ),
        );
        _value(
          await h.provider.apply(
            MailSetFlagged(id: 'f', message: h.identity(), flagged: true),
            h.lease,
          ),
        );
        _value(
          await h.provider.apply(
            MailMove(id: 'm', message: h.identity(), destination: _mailbox),
            h.lease,
          ),
        );
        _value(
          await h.provider.apply(
            MailDelete(id: 'd', message: h.identity()),
            h.lease,
          ),
        );
        expect(
          h.transport.mailRequests.any((r) => r.method == 'DELETE'),
          isFalse,
        );
      },
    );

    test(
      'delta applies updates and membership tombstones across complete pages',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        h.transport.handler = (request) => _json(
          request.uri.queryParameters.containsKey(r'$skiptoken')
              ? {
                  'value': [
                    {
                      'id': 'deleted',
                      '@removed': {'reason': 'deleted'},
                    },
                    _graphItem('moved', parent: 'Other'),
                  ],
                  '@odata.deltaLink': _next(delta: true, token: 'done'),
                }
              : {
                  'value': [_graphItem('initial')],
                  '@odata.nextLink': _next(delta: true),
                },
        );
        final first = _value(await h.changes());
        expect(first.resetRequired, isTrue);
        expect(first.hasMore, isTrue);
        final second = _value(await h.changes(cursor: first.next));
        expect(second.resetRequired, isFalse);
        expect(second.hasMore, isFalse);
        expect(second.tombstones, [h.identity('deleted'), h.identity('moved')]);
      },
    );

    test(
      'partial delta update retrieves full selected metadata before upsert',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        h.transport.handler = (request) => request.uri.path.endsWith('/delta')
            ? _json({
                'value': [
                  {'id': 'a', 'isRead': true},
                ],
                '@odata.deltaLink': _next(delta: true),
              })
            : _json(_graphItem('a', read: true));
        final page = _value(await h.changes());
        expect(page.upserts.single.envelope.subject, 'Subject');
        expect(page.upserts.single.flags?.isRead, isTrue);
        expect(h.transport.mailRequests, hasLength(2));
      },
    );

    test(
      'explicit expired delta state resets, unrelated failures do not',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        h.transport.handler = (_) => _json({
          'value': <Object?>[],
          '@odata.deltaLink': _next(delta: true),
        });
        final first = _value(await h.changes());
        h.transport.handler = (request) =>
            request.uri.queryParameters.containsKey(r'$skiptoken')
            ? _error(410, code: 'SyncStateNotFound')
            : _json({
                'value': <Object?>[],
                '@odata.deltaLink': _next(delta: true, token: 'new'),
              });
        final reset = _value(await h.changes(cursor: first.next));
        expect(reset.resetRequired, isTrue);
        h.transport.handler = (_) => _error(404);
        _problem(await h.changes(cursor: reset.next), MailProblemCode.conflict);
      },
    );

    test('delta requires exactly one terminal or continuation link', () async {
      final h = _Harness(MailCloudService.microsoft365);
      for (final links in [
        <String, Object?>{},
        {
          '@odata.nextLink': _next(delta: true),
          '@odata.deltaLink': _next(delta: true),
        },
      ]) {
        h.transport.handler = (_) => _json({'value': <Object?>[], ...links});
        _problem(await h.changes(), MailProblemCode.providerFailure);
      }
    });

    test(
      'unchanged delta state still advances the local CAS revision',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        h.transport.handler = (_) => _json({
          'value': <Object?>[],
          '@odata.deltaLink': _next(delta: true),
        });
        final first = _value(await h.changes());
        final second = _value(await h.changes(cursor: first.next));
        expect(first.next.value, isNot(second.next.value));
      },
    );

    test(
      'wrong message ID in confirmed move remains uncertain conflict',
      () async {
        final h = _Harness(MailCloudService.microsoft365);
        h.transport.handler = (_) =>
            _json({'id': 'changed-id', 'parentFolderId': 'INBOX'}, status: 201);
        _problem(
          await h.provider.apply(
            MailMove(id: 'm', message: h.identity(), destination: _mailbox),
            h.lease,
          ),
          MailProblemCode.conflict,
        );
      },
    );
  });
}
