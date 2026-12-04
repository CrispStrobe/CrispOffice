part of 'repository.dart';

const _maxOcrPartsPerMessage = 4;
const _maxOcrTextUnits = 4096;
final _ocrDigest = RegExp(r'^[0-9a-f]{64}$');
const mailAttachmentOcrMaxBytes = 8 * 1024 * 1024;
const mailAttachmentOcrMaxParts = _maxOcrPartsPerMessage;

bool canRecognizeMailAttachment(String mediaType, String name, int bytes) {
  if (bytes < 1 || bytes > mailAttachmentOcrMaxBytes) return false;
  final type = mediaType.split(';').first.trim().toLowerCase();
  if (isMailPdfAttachment(type, name)) return true;
  const raster = {'png', 'jpg', 'jpeg', 'tif', 'tiff', 'webp', 'bmp', 'heic'};
  if (type == 'application/octet-stream') {
    final extension = name.lastIndexOf('.');
    return extension >= 0 &&
        raster.contains(name.substring(extension + 1).toLowerCase());
  }
  return type.startsWith('image/') && raster.contains(type.substring(6));
}

typedef MailCachedOcrMessage = ({MailMessageId id, String rawHash});
typedef MailCachedOcrPart = ({String hash, bool pdf, MailBytes bytes});

/// Local attachment OCR storage. The host owns worker execution and supplies
/// only recognized text and the digests of the cached input.
extension MailStoreAttachmentOcr on SqliteMailRepository {
  /// A bounded page of saved message identities. No body or MIME bytes are read.
  Future<MailResult<List<MailCachedOcrMessage>>> listCachedOcrMessages(
    MailAccountId account, {
    MailMessageId? after,
    required int limit,
  }) => _run(() async {
    await _account(account);
    if (after != null) _id(after.value);
    if (limit < 1 || limit > 32 || limit > limits.maxPageSize) {
      SqliteMailRepository._fail(MailProblemCode.invalidInput);
    }
    if (!await _attachmentOcrIsEnabled(account) ||
        (await _configuredCachePolicy(account))?.retainBodies == false) {
      return const [];
    }
    final rows = await _rows(
      'SELECT message, '
      "CASE WHEN typeof(raw_hash)='text' AND length(CAST(raw_hash AS BLOB))=64 "
      'THEN raw_hash END AS raw_hash FROM cached_messages '
      'WHERE account=? ${after == null ? '' : 'AND message>? '}'
      'ORDER BY message LIMIT ?',
      [account.value, if (after != null) after.value, limit],
    );
    return [
      for (final row in rows)
        if (row.readNullable<String>('raw_hash') case final String digest)
          (id: MailMessageId(row.read<String>('message')), rawHash: digest)
        else
          SqliteMailRepository._fail(MailProblemCode.storageFailure),
    ];
  });

  /// Loads one still-current attachment. Skipped digests stay local to the
  /// running scan, so an unavailable worker cannot mark an attachment finished.
  Future<MailResult<MailCachedOcrPart?>> loadNextCachedOcrPart(
    MailAccountId account,
    MailCachedOcrMessage message, {
    required int extractorVersion,
    required Set<String> attempted,
  }) => _run(
    () => _db.transaction(() async {
      final completed = switch (await cachedAttachmentOcrProgress(
        account,
        message.id,
        rawHash: message.rawHash,
        extractorVersion: extractorVersion,
      )) {
        MailSuccess(:final value) => value,
        MailFailure(:final problem) => SqliteMailRepository._fail(problem.code),
      };
      if (completed == null || completed.length >= mailAttachmentOcrMaxParts) {
        return null;
      }
      final metadata = await _cachedMetadata(account, message.id);
      if (metadata == null) return null;
      final unique = <String>{};
      final references =
          MailStoreCodec.decodeAttachmentReferences(
                metadata.read<String>('data'),
                limits: limits,
              )
              .where(
                (part) =>
                    canRecognizeMailAttachment(
                      part.mediaType,
                      part.name,
                      part.bytes,
                    ) &&
                    unique.add(part.hash),
              )
              .take(mailAttachmentOcrMaxParts);
      for (final part in references) {
        if (completed.contains(part.hash) || attempted.contains(part.hash)) {
          continue;
        }
        final rows = await _rows(
          'SELECT b.data FROM blobs b JOIN blob_refs r '
          'ON r.account=b.account AND r.hash=b.hash '
          "WHERE r.account=? AND r.owner_kind='cache' AND r.owner_id=? AND b.hash=? "
          'AND b.size=? AND length(b.data)=b.size',
          [account.value, message.id.value, part.hash, part.bytes],
        );
        if (rows.length != 1) continue;
        final bytes = MailBytes(rows.single.read<Uint8List>('data'));
        if (bytes.sha256 != part.hash) continue;
        final type = part.mediaType.split(';').first.trim().toLowerCase();
        return (
          hash: part.hash,
          pdf: isMailPdfAttachment(type, part.name),
          bytes: bytes,
        );
      }
      return null;
    }),
  );

  Future<MailResult<bool>> loadAttachmentOcrEnabled(MailAccountId account) =>
      _run(() async {
        await _account(account);
        return _attachmentOcrIsEnabled(account);
      });

  /// Completed digests for the current cached message and extractor. A null
  /// result means recognition is disabled or the cached input has changed.
  Future<MailResult<Set<String>?>> cachedAttachmentOcrProgress(
    MailAccountId account,
    MailMessageId message, {
    required String rawHash,
    required int extractorVersion,
  }) => _run(
    () => _db.transaction(() async {
      await _account(account);
      final policy = await _configuredCachePolicy(account);
      if (policy?.retainBodies == false ||
          !await _attachmentOcrIsEnabled(account)) {
        return null;
      }
      final rows = await _rows(
        'SELECT o.part_hash FROM cached_messages c LEFT JOIN cached_attachment_ocr o '
        'ON o.account=c.account AND o.message=c.message AND o.extractor_version>=? '
        'WHERE c.account=? AND c.message=? AND c.raw_hash=? LIMIT ?',
        [
          extractorVersion,
          account.value,
          message.value,
          rawHash,
          _maxOcrPartsPerMessage,
        ],
      );
      if (rows.isEmpty) return null;
      return {
        for (final row in rows)
          if (row.readNullable<String>('part_hash') case final String hash)
            hash,
      };
    }),
  );

  /// Turning OCR off removes its derived text in the same transaction.
  Future<MailResult<MailUnit>> setAttachmentOcrEnabled(
    MailAccountId account,
    bool enabled,
  ) => _write(() async {
    await _account(account);
    await _setAttachmentOcrEnabled(account, enabled);
    return MailUnit.value;
  });

  Future<void> _setAttachmentOcrEnabled(
    MailAccountId account,
    bool enabled,
  ) async {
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
  }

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
