part of 'repository.dart';

typedef _AttachmentProjection = ({
  String names,
  String content,
  bool readLegacy,
});

class _CachedAttachmentProjection {
  static const maxInputBytes = 256 * 1024;
  static const maxNameUnits = 32768;
  static const maxTextUnits = 65536;
  static const maxLegacyProjections = 32;

  final names = StringBuffer();
  final text = StringBuffer();
  int remainingBytes = maxInputBytes;
  int _remainingPdfs = 4;
  static const indexPrefix = 'v2:';

  void addName(String name) => _append(names, name, maxNameUnits);
  Future<void> addContent(
    String type,
    String name,
    MailBytes bytes, {
    String? expectedHash,
  }) async {
    remainingBytes -= bytes.length;
    if (isMailPdfAttachment(type, name)) _remainingPdfs--;
    if (expectedHash != null && bytes.sha256 != expectedHash) return;
    final extracted = await extractMailAttachmentText(type, name, bytes.bytes);
    if (extracted != null) _append(text, extracted, maxTextUnits);
  }

  bool canRead(String type, String name, int bytes) =>
      bytes <= remainingBytes &&
      text.length < maxTextUnits &&
      (_remainingPdfs > 0 || !isMailPdfAttachment(type, name)) &&
      canExtractMailAttachmentText(type, name);

  _AttachmentProjection finish({bool readLegacy = false}) => (
    names: names.toString(),
    content: text.toString(),
    readLegacy: readLegacy,
  );

  static void _append(StringBuffer output, String value, int limit) {
    if (value.isEmpty || output.length >= limit) return;
    if (output.isNotEmpty) output.write('\n');
    output.write(archiveTextPrefix(value, limit - output.length));
  }
}

extension _CachedAttachmentSearch on SqliteMailRepository {
  Future<void> _indexCachedAttachments(
    MailAccountId account,
    MailMessageId id,
    MailMessage message,
  ) async {
    final projection = _CachedAttachmentProjection();
    for (final part in message.attachments) {
      projection.addName(part.displayName);
      final type = part.mediaType.split(';').first.trim().toLowerCase();
      if (projection.canRead(type, part.displayName, part.content.length)) {
        await projection.addContent(type, part.displayName, part.content);
      }
    }
    final result = projection.finish();
    await _db.customStatement(
      'INSERT INTO cached_attachment_search(account,message,raw_hash,names,content) '
      'VALUES(?,?,?,?,?) ON CONFLICT(account,message) DO UPDATE SET '
      'raw_hash=excluded.raw_hash,names=excluded.names,content=excluded.content',
      [
        account.value,
        id.value,
        '${_CachedAttachmentProjection.indexPrefix}${message.raw.sha256}',
        result.names,
        result.content,
      ],
    );
  }

  Future<_AttachmentProjection> _cachedAttachmentsForSearch(
    MailAccountId account,
    MailMessageId id, {
    required bool includeContent,
  }) async {
    final arguments = [account.value, id.value];
    final legacyMatch = includeContent ? '' : ' OR a.raw_hash=c.raw_hash';
    final contentColumn = includeContent
        ? "CASE WHEN typeof(a.content)='text' AND length(CAST(a.content AS BLOB))<=196608 "
              'THEN a.content END'
        : "CASE WHEN a.names IS NOT NULL THEN '' END";
    final rows = await _rows(
      'SELECT '
      "CASE WHEN typeof(c.raw_hash)='text' AND "
      'length(CAST(c.raw_hash AS BLOB))=64 THEN c.raw_hash END AS cached_hash, '
      "CASE WHEN typeof(a.names)='text' AND length(CAST(a.names AS BLOB))<=98304 "
      'THEN a.names END AS names, '
      '$contentColumn AS content '
      'FROM cached_messages c LEFT JOIN cached_attachment_search a '
      'ON a.account=c.account AND a.message=c.message '
      'AND (a.raw_hash=? || c.raw_hash$legacyMatch) '
      'WHERE c.account=? AND c.message=?',
      [_CachedAttachmentProjection.indexPrefix, ...arguments],
    );
    if (rows.isEmpty) return (names: '', content: '', readLegacy: false);
    final indexed = rows.single;
    final names = indexed.readNullable<String>('names');
    final content = indexed.readNullable<String>('content');
    if (names != null &&
        content != null &&
        names.length <= _CachedAttachmentProjection.maxNameUnits &&
        content.length <= _CachedAttachmentProjection.maxTextUnits) {
      return (
        names: names,
        content: includeContent ? content : '',
        readLegacy: false,
      );
    }

    final digest = indexed.readNullable<String>('cached_hash');
    final key = digest == null ? null : (account.value, id.value, digest);
    // Keep searches read-only and bound the lifetime of decrypted projections.
    // A profile mutation or close invalidates this cache with the search revision.
    final previous = _legacyAttachmentProjections.remove(key);
    if (key != null && previous != null) {
      _legacyAttachmentProjections[key] = previous;
      return (
        names: previous.names,
        content: includeContent ? previous.content : '',
        readLegacy: false,
      );
    }

    // Old caches remain searchable. Read only the bounded referenced text
    // parts, never the original EML or unrelated attachment blobs.
    final metadata = await _cachedMetadata(account, id);
    if (metadata == null) return (names: '', content: '', readLegacy: false);
    final references = MailStoreCodec.decodeAttachmentReferences(
      metadata.read<String>('data'),
      limits: limits,
    );
    final projection = _CachedAttachmentProjection();
    for (final part in references) {
      projection.addName(part.name);
      final type = part.mediaType.split(';').first.trim().toLowerCase();
      if (!includeContent || !projection.canRead(type, part.name, part.bytes)) {
        continue;
      }
      final rows = await _rows(
        'SELECT b.data FROM blobs b JOIN blob_refs r '
        'ON r.account=b.account AND r.hash=b.hash '
        "WHERE r.account=? AND r.owner_kind='cache' AND r.owner_id=? AND b.hash=? "
        'AND b.size=? AND length(b.data)=b.size',
        [...arguments, part.hash, part.bytes],
      );
      if (rows.length != 1) continue;
      final bytes = MailBytes(rows.single.read<Uint8List>('data'));
      await projection.addContent(
        type,
        part.name,
        bytes,
        expectedHash: part.hash,
      );
    }
    final result = projection.finish(readLegacy: true);
    if (includeContent && key != null && !_closed) {
      if (_legacyAttachmentProjections.length >=
          _CachedAttachmentProjection.maxLegacyProjections) {
        _legacyAttachmentProjections.remove(
          _legacyAttachmentProjections.keys.first,
        );
      }
      _legacyAttachmentProjections[key] = result;
    }
    return result;
  }
}
