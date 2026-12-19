import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:quds_mail_core/quds_mail_core.dart';

import '../ews/configuration.dart';
import 'policy.dart';
import 'wbxml.dart';

typedef EasFolder = ({String id, String name, int type});
typedef EasChange = ({String id, EasElement? data});
typedef EasPage = ({String key, bool more, List<EasChange> changes});
typedef _EasEnrollment = ({String key, Duration? inactivityLock});

final class EasException implements Exception {
  const EasException(
    this.code, {
    this.httpStatus,
    this.protocolStatus,
    this.requiredDeviceInactivityLock,
  });
  final MailProblemCode code;
  final int? httpStatus;
  final int? protocolStatus;
  final Duration? requiredDeviceInactivityLock;
}

/// One verified HTTPS origin, with a separate non-spoofed ActiveSync device
/// identity. Requests do not follow redirects.
final class EasTransport {
  EasTransport(this.configuration, this.credentials, this.limits)
    : deviceId = sha256
          .convert(
            utf8.encode(
              jsonEncode([
                'CrispOffice ActiveSync',
                Platform.localHostname,
                Platform.environment['USERNAME'] ??
                    Platform.environment['USER'],
                configuration.endpoint.toString(),
                configuration.account.value,
              ]),
            ),
          )
          .toString()
          .substring(0, 32) {
    limits.validate();
    if (!configuration.usesActiveSync ||
        configuration.authentication != MailEwsAuthentication.basic ||
        configuration.domain.contains(':')) {
      throw ArgumentError(
        'ActiveSync requires an explicit HTTPS endpoint and password authentication.',
      );
    }
  }

  final MailEwsConfiguration configuration;
  final MailCredentialStore credentials;
  final MailEwsLimits limits;
  final String deviceId;
  static final _pending = <String, Future<void>>{};
  static final _policies = <String, _EasEnrollment>{};

  Future<T> run<T>(
    MailOperationLease lease,
    Future<T> Function(EasSession) read,
  ) async {
    if (lease.account != configuration.account) {
      throw const EasException(MailProblemCode.invalidInput);
    }
    lease.checkCurrent();
    final previous = _pending[deviceId];
    final finished = Completer<void>();
    _pending[deviceId] = finished.future;
    try {
      await previous;
      lease.checkCurrent();
      final result = await credentials.load(configuration.credential);
      lease.checkCurrent();
      if (result case MailFailure(:final problem)) {
        throw EasException(problem.code);
      }
      final record = (result as MailSuccess<MailCredentialRecord?>).value;
      if (record == null || record.reference != configuration.credential) {
        throw const EasException(MailProblemCode.authenticationRequired);
      }
      final bytes = record.opaqueData.bytes;
      if (bytes.isEmpty || bytes.length > limits.maxCredentialBytes) {
        throw const EasException(MailProblemCode.invalidInput);
      }
      final secret = utf8.decode(bytes);
      if (secret.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
        throw const EasException(MailProblemCode.invalidInput);
      }
      final client = HttpClient()
        ..findProxy = ((_) => 'DIRECT')
        ..connectionTimeout = limits.operationTimeout
        ..idleTimeout = limits.operationTimeout;
      final timer = Timer.periodic(limits.cancellationPollInterval, (_) {
        if (!lease.isCurrent) client.close(force: true);
      });
      final deadline = Timer(
        limits.operationTimeout,
        () => client.close(force: true),
      );
      try {
        final value = await read(
          EasSession(this, client, lease, secret),
        ).timeout(limits.operationTimeout);
        lease.checkCurrent();
        return value;
      } on IOException {
        lease.checkCurrent();
        throw const EasException(MailProblemCode.unavailable);
      } on TimeoutException {
        lease.checkCurrent();
        throw const EasException(MailProblemCode.unavailable);
      } finally {
        timer.cancel();
        deadline.cancel();
        client.close(force: true);
      }
    } finally {
      if (identical(_pending[deviceId], finished.future)) {
        _pending.remove(deviceId);
      }
      finished.complete();
    }
  }
}

final class EasSession {
  EasSession(this.transport, this._client, this._lease, this._secret);

  final EasTransport transport;
  final HttpClient _client;
  final MailOperationLease _lease;
  final String _secret;
  Duration? _verifiedLock;
  MailEwsLimits get limits => transport.limits;

  static const policyType = 'MS-EAS-Provisioning-WBXML';

  Future<_EasEnrollment> _provision() async {
    final response = await _post(
      'Provision',
      EasElement(0xe05, [
        EasElement(0x1216, [
          EasElement(0x1208, [
            EasElement.value(0x1217, 'CrispOffice'),
            EasElement.value(0x121a, Platform.operatingSystem),
            EasElement.value(0x1220, 'CrispOffice ActiveSync'),
          ]),
        ]),
        EasElement(0xe06, [
          EasElement(0xe07, [EasElement.value(0xe08, policyType)]),
        ]),
      ]),
    );
    final policy = _readPolicy(response);
    if (policy.text(0xe0b) == '2') return (key: '0', inactivityLock: null);
    checkStatus(policy.text(0xe0b));
    final requirements = readEasPolicy(policy.child(0xe0a)?.child(0xe0d));
    if (requirements == null) {
      throw const EasException(
        MailProblemCode.permissionDenied,
        protocolStatus: 139,
      );
    }
    final temporaryKey = _validatedPolicyKey(policy.text(0xe09));
    await _verifyLock(requirements.inactivityLock);
    final accepted = _readPolicy(
      await _post(
        'Provision',
        EasElement(0xe05, [
          EasElement(0xe06, [
            EasElement(0xe07, [
              EasElement.value(0xe08, policyType),
              EasElement.value(0xe09, temporaryKey),
              EasElement.value(0xe0b, '1'),
            ]),
          ]),
        ]),
      ),
    );
    checkStatus(accepted.text(0xe0b));
    return (
      key: _validatedPolicyKey(accepted.text(0xe09)),
      inactivityLock: requirements.inactivityLock,
    );
  }

  Future<void> _verifyLock(Duration? timeout) async {
    if (timeout == null || timeout == _verifiedLock) return;
    final verify = transport.configuration.verifyActiveSyncInactivityLock;
    final compliant = verify != null && await verify(timeout);
    _lease.checkCurrent();
    if (!compliant) {
      throw EasException(
        MailProblemCode.permissionDenied,
        requiredDeviceInactivityLock: timeout,
      );
    }
    _verifiedLock = timeout;
  }

  static String _validatedPolicyKey(String? value) {
    final key = int.tryParse(value ?? '');
    if (key == null ||
        key <= 0 ||
        key > 0xffffffff ||
        key.toString() != value) {
      throw const EasException(MailProblemCode.providerFailure);
    }
    return key.toString();
  }

  static EasElement _readPolicy(EasElement? response) {
    if (response?.child(0xe0c) != null || response?.child(0xe3b) != null) {
      throw const EasException(MailProblemCode.permissionDenied);
    }
    if (response?.tag != 0xe05) {
      throw const EasException(MailProblemCode.providerFailure);
    }
    checkStatus(response?.text(0xe0b));
    final policy = response?.child(0xe06)?.child(0xe07);
    if (policy == null || policy.text(0xe08) != policyType) {
      throw const EasException(MailProblemCode.providerFailure);
    }
    return policy;
  }

  Future<EasElement?> command(String command, EasElement envelope) async {
    final deviceId = transport.deviceId;
    final policy = EasTransport._policies[deviceId];
    await _verifyLock(policy?.inactivityLock);
    try {
      return await _post(command, envelope, key: policy?.key ?? '0');
    } on EasException catch (error) {
      if (error.httpStatus != 449 &&
          !const {142, 143, 144}.contains(error.protocolStatus)) {
        rethrow;
      }
      EasTransport._policies.remove(deviceId);
      final next = await _provision();
      if (next.key != '0') EasTransport._policies[deviceId] = next;
      return _post(command, envelope, key: next.key);
    }
  }

  Future<EasElement?> _post(
    String command,
    EasElement envelope, {
    String key = '0',
  }) async {
    _lease.checkCurrent();
    final configuration = transport.configuration;
    final user =
        configuration.domain.isEmpty ||
            configuration.username.contains(r'\') ||
            configuration.username.contains('@')
        ? configuration.username
        : '${configuration.domain}\\${configuration.username}';
    final uri = configuration.endpoint.replace(
      queryParameters: {
        'Cmd': command,
        'User': user,
        'DeviceId': transport.deviceId,
        'DeviceType': 'CrispOffice',
      },
    );
    final body = encodeEas(envelope);
    if (body.length > limits.maxRequestBytes) {
      throw const EasException(MailProblemCode.quotaExceeded);
    }
    final request = await _client.postUrl(uri);
    _lease.checkCurrent();
    request
      ..followRedirects = false
      ..contentLength = body.length;
    request.headers
      ..set(
        HttpHeaders.authorizationHeader,
        'Basic ${base64Encode(utf8.encode('$user:$_secret'))}',
      )
      ..set(HttpHeaders.contentTypeHeader, 'application/vnd.ms-sync.wbxml')
      ..set(HttpHeaders.userAgentHeader, 'CrispOffice ActiveSync')
      ..set('MS-ASProtocolVersion', '16.1')
      ..set('X-MS-PolicyKey', key);
    request.add(body);
    final response = await request.close();
    _lease.checkCurrent();
    switch (response.statusCode) {
      case HttpStatus.ok:
        break;
      case HttpStatus.unauthorized:
        throw const EasException(MailProblemCode.authenticationRequired);
      case HttpStatus.forbidden:
      case 449:
        throw EasException(
          MailProblemCode.permissionDenied,
          httpStatus: response.statusCode,
        );
      case 429:
      case HttpStatus.serviceUnavailable:
        throw const EasException(MailProblemCode.unavailable);
      default:
        throw const EasException(MailProblemCode.providerFailure);
    }
    if (response.contentLength > limits.maxResponseBytes) {
      throw const EasException(MailProblemCode.quotaExceeded);
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      _lease.checkCurrent();
      if (bytes.length + chunk.length > limits.maxResponseBytes) {
        throw const EasException(MailProblemCode.quotaExceeded);
      }
      bytes.add(chunk);
    }
    if (bytes.isEmpty) return null;
    if (response.headers.contentType?.mimeType !=
        'application/vnd.ms-sync.wbxml') {
      throw const EasException(MailProblemCode.providerFailure);
    }
    final root = decodeEas(
      bytes.takeBytes(),
      maxDepth: limits.maxXmlDepth,
      maxNodes: limits.maxXmlNodes,
    );
    final statusTag = switch (command) {
      'FolderSync' => 0x70c,
      'Sync' => 0x0e,
      'ItemOperations' => 0x140d,
      _ => null,
    };
    if (statusTag != null) {
      final status = root.text(statusTag);
      if (const {'142', '143', '144'}.contains(status)) checkStatus(status);
    }
    return root;
  }

  static void checkStatus(String? status) {
    if (status == '1') return;
    throw EasException(switch (status) {
      '126' ||
      '127' ||
      '129' ||
      '130' ||
      '139' ||
      '140' ||
      '141' ||
      '142' ||
      '143' ||
      '144' => MailProblemCode.permissionDenied,
      _ => MailProblemCode.providerFailure,
    }, protocolStatus: int.tryParse(status ?? ''));
  }

  Future<List<EasFolder>> folders() async {
    final root = await command(
      'FolderSync',
      EasElement(0x716, [EasElement.value(0x712, '0')]),
    );
    checkStatus(root?.text(0x70c));
    final changes = root?.child(0x70e)?.children ?? const [];
    if (changes.length > limits.maxMailboxes + 1) {
      throw const EasException(MailProblemCode.quotaExceeded);
    }
    final ids = <String>{};
    return [
      for (final node in changes.where((node) => node.tag == 0x70f))
        (
          id: requiredValue(node.text(0x708), ids: ids),
          name: requiredValue(node.text(0x707)),
          type: int.tryParse(node.text(0x70a) ?? '') ?? 0,
        ),
    ];
  }

  Future<EasPage> sync(
    String folder,
    String? key,
    int limit, {
    bool headersOnly = false,
    int? filterType,
  }) async {
    Future<EasPage> request(String key, {required bool changes}) async {
      final root = await command(
        'Sync',
        EasElement(5, [
          EasElement(0x1c, [
            EasElement(0x0f, [
              EasElement.value(0x0b, key),
              EasElement.value(0x12, folder),
              if (changes) ...[
                const EasElement(0x13),
                EasElement.value(0x15, limit.toString()),
              ],
              if (filterType != null || (changes && headersOnly))
                EasElement(0x17, [
                  if (filterType != null)
                    EasElement.value(0x18, filterType.toString()),
                  if (changes && headersOnly)
                    EasElement(0x1105, [
                      EasElement.value(0x1106, '1'),
                      EasElement.value(0x1107, '0'),
                    ]),
                ]),
            ]),
          ]),
        ]),
      );
      if (root == null && changes) {
        return (key: key, more: false, changes: const <EasChange>[]);
      }
      final status = root?.text(0x0e);
      if (status != null) checkStatus(status);
      final collection = root?.child(0x1c)?.child(0x0f);
      final collectionStatus = collection?.text(0x0e);
      if (collectionStatus == '3') {
        throw const EasException(MailProblemCode.conflict);
      }
      checkStatus(collectionStatus);
      final returnedFolder = collection?.text(0x12);
      if (returnedFolder != null && returnedFolder != folder) {
        throw const EasException(MailProblemCode.providerFailure);
      }
      final next = requiredValue(collection?.text(0x0b));
      if (next == '0') {
        throw const EasException(MailProblemCode.providerFailure);
      }
      final commands = collection?.child(0x16)?.children ?? const [];
      if (commands.length > limit) {
        throw const EasException(MailProblemCode.quotaExceeded);
      }
      return (
        key: next,
        more: collection?.child(0x14) != null,
        changes: [
          for (final node in commands)
            if (const {7, 8, 9, 0x21}.contains(node.tag))
              (
                id: requiredValue(node.text(0x0d)),
                data: node.tag == 7 || node.tag == 8
                    ? node.child(0x1d) ??
                          (throw const EasException(
                            MailProblemCode.providerFailure,
                          ))
                    : null,
              ),
        ],
      );
    }

    final current = key ?? (await request('0', changes: false)).key;
    return request(current, changes: true);
  }

  Future<Map<String, EasElement>> snapshot(
    String folder, {
    int? filterType,
  }) async {
    final items = <String, EasElement>{};
    String? key;
    for (var index = 0; index < 20; index++) {
      final page = await sync(
        folder,
        key,
        limits.maxPageSize.clamp(1, 100),
        filterType: filterType,
      );
      for (final change in page.changes) {
        if (change.data case final data?) {
          items[change.id] = data;
        } else {
          items.remove(change.id);
        }
      }
      if (!page.more) return items;
      if (key == page.key) {
        throw const EasException(MailProblemCode.providerFailure);
      }
      key = page.key;
    }
    throw const EasException(MailProblemCode.quotaExceeded);
  }
}

String requiredValue(String? value, {Set<String>? ids}) {
  if (value == null ||
      value.isEmpty ||
      value.length > 1024 ||
      value.contains(RegExp(r'[\x00-\x1f\x7f]')) ||
      (!(ids?.add(value) ?? true))) {
    throw const EasException(MailProblemCode.providerFailure);
  }
  return value;
}
