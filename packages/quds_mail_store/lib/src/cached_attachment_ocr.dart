part of 'repository.dart';

const _maxOcrPartsPerMessage = 4;
const _maxOcrTextUnits = 4096;
final _ocrDigest = RegExp(r'^[0-9a-f]{64}$');

/// Local attachment OCR storage. The host owns worker execution and supplies
/// only recognized text and the digests of the cached input.
extension MailStoreAttachmentOcr on SqliteMailRepository {
  Future<MailResult<bool>> loadAttachmentOcrEnabled(MailAccountId account) =>
      _run(() async {
        await _account(account);
        return _attachmentOcrIsEnabled(account);
      });

  /// Turning OCR off removes its derived text in the same transaction.
  Future<MailResult<MailUnit>> setAttachmentOcrEnabled(
    MailAccountId account,
    bool enabled,
  ) => _write(() async {
    await _account(account);
    if (enabled) {
      await _db.customStatement(
        'INSERT OR IGNORE INTO account_attachment_ocr(account) VALUES(?)',
        [account.value],
      );
      await _quota(account);
    } else {
      await _db.customStatement(
        'DELETE FROM cached_attachment_ocr WHERE account=?',
        [account.value],
      );
      await _db.customStatement(
        'DELETE FROM account_attachment_ocr WHERE account=?',
        [account.value],
      );
    }
    return MailUnit.value;
  });

  /// Persists an OCR result only if its cached message and attachment still
  /// exist. Version numbers increase when the extractor changes.
  Future<MailResult<MailUnit>> saveCachedAttachmentOcr(
    MailAccountId account,
    MailMessageId message, {
    required String rawHash,
    required String attachmentHash,
    required int extractorVersion,
    required String text,
  }) => _write(() async {
    await _account(account);
    _id(message.value);
    if (!_ocrDigest.hasMatch(rawHash) ||
        !_ocrDigest.hasMatch(attachmentHash) ||
        extractorVersion < 1 ||
        extractorVersion > 0x7fffffff ||
        text.length > _maxOcrTextUnits ||
        text.contains('\u0000') ||
        text.trim().isEmpty) {
      SqliteMailRepository._fail(MailProblemCode.invalidInput);
    }
    final policy = await _configuredCachePolicy(account);
    if (policy?.retainBodies == false ||
        !await _attachmentOcrIsEnabled(account)) {
      SqliteMailRepository._fail(MailProblemCode.permissionDenied);
    }
    final messageKey = [account.value, message.value];
    final current = await _rows(
      'SELECT 1 AS current FROM cached_messages '
      'WHERE account=? AND message=? AND raw_hash=?',
      [...messageKey, rawHash],
    );
    if (current.isEmpty) {
      SqliteMailRepository._fail(MailProblemCode.conflict);
    }
    final metadata = await _cachedMetadata(account, message);
    if (metadata == null ||
        !MailStoreCodec.decodeAttachmentReferences(
          metadata.read<String>('data'),
          limits: limits,
        ).any((part) => part.hash == attachmentHash)) {
      SqliteMailRepository._fail(MailProblemCode.conflict);
    }
    final partKey = [...messageKey, attachmentHash];
    final existing = (await _rows(
      'SELECT extractor_version FROM cached_attachment_ocr '
      'WHERE account=? AND message=? AND part_hash=?',
      partKey,
    )).singleOrNull;
    if (existing == null) {
      final count = (await _rows(
        'SELECT count(*) AS n FROM cached_attachment_ocr '
        'WHERE account=? AND message=?',
        messageKey,
      )).single.read<int>('n');
      if (count >= _maxOcrPartsPerMessage) {
        SqliteMailRepository._fail(MailProblemCode.quotaExceeded);
      }
    } else if (existing.read<int>('extractor_version') > extractorVersion) {
      SqliteMailRepository._fail(MailProblemCode.conflict);
    }
    await _db.customStatement(
      'INSERT INTO cached_attachment_ocr '
      '(account,message,part_hash,extractor_version,content) VALUES(?,?,?,?,?) '
      'ON CONFLICT(account,message,part_hash) DO UPDATE SET '
      'extractor_version=excluded.extractor_version,content=excluded.content',
      [...partKey, extractorVersion, text],
    );
    if (policy != null &&
        (await _cacheUsage(account)).bytes > policy.maxBytes) {
      SqliteMailRepository._fail(MailProblemCode.quotaExceeded);
    }
    await _quota(account);
    return MailUnit.value;
  });

  Future<bool> _attachmentOcrIsEnabled(MailAccountId account) async =>
      (await _rows(
        'SELECT 1 AS enabled FROM account_attachment_ocr WHERE account=?',
        [account.value],
      )).isNotEmpty;

  Future<String> _cachedAttachmentOcrText(
    MailAccountId account,
    MailMessageId message,
  ) async {
    final rows = await _rows(
      'SELECT content FROM cached_attachment_ocr WHERE account=? AND message=? '
      "AND typeof(content)='text' AND length(CAST(content AS BLOB))<=? "
      'ORDER BY part_hash LIMIT ?',
      [
        account.value,
        message.value,
        _maxOcrTextUnits * 3,
        _maxOcrPartsPerMessage,
      ],
    );
    return [
      for (final row in rows)
        archiveTextPrefix(row.read<String>('content'), _maxOcrTextUnits),
    ].join('\n');
  }
}
