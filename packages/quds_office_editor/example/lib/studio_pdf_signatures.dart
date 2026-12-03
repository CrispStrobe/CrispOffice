import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quds_office_engine/pdf_file.dart';

enum _Result {
  invalid,
  unavailable,
  verifiedUntrusted,
  verifiedTrusted,
  malformed,
  earlierRevision,
}

typedef _Inspection = ({
  String name,
  _Result result,
  int laterRevisions,
  PdfSignatureModifications? modifications,
});

const _channel = MethodChannel('com.crispoffice/pdf_signatures');

bool get _canVerify => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

Future<_Result> _verify(PdfSignatureInput entry, Uint8List bytes) async {
  switch (entry.status) {
    case PdfSignatureInputStatus.unsupported:
      return _Result.unavailable;
    case PdfSignatureInputStatus.malformed:
      return _Result.malformed;
    case PdfSignatureInputStatus.earlierRevision:
      return _Result.earlierRevision;
    case PdfSignatureInputStatus.ready:
      break;
  }
  if (!_canVerify) {
    return _Result.unavailable;
  }
  final signed = Uint8List(entry.gapStart + entry.signedEnd - entry.gapEnd)
    ..setRange(0, entry.gapStart, bytes)
    ..setRange(
      entry.gapStart,
      entry.gapStart + entry.signedEnd - entry.gapEnd,
      bytes,
      entry.gapEnd,
    );
  try {
    final status = await _channel.invokeMethod<String>('verifyDetached', {
      'cms': entry.cms!,
      'signed': signed,
    });
    return switch (status) {
      'verifiedTrusted' => _Result.verifiedTrusted,
      'verifiedUntrusted' => _Result.verifiedUntrusted,
      'invalid' => _Result.invalid,
      _ => _Result.unavailable,
    };
  } on PlatformException {
    return _Result.unavailable;
  } on MissingPluginException {
    return _Result.unavailable;
  }
}

List<PdfSignatureInput> _readInputs(PdfFile file) => file.signatureInputs();

/// Inspect the saved PDF bytes and use the platform verifier where available.
class StudioPdfSignatures extends StatefulWidget {
  const StudioPdfSignatures({super.key, required this.file, required this.t});

  final PdfFile file;
  final String Function(String, String, String) t;

  @override
  State<StudioPdfSignatures> createState() => _StudioPdfSignaturesState();
}

class _StudioPdfSignaturesState extends State<StudioPdfSignatures> {
  late final _entries = _inspect();

  Future<List<_Inspection>> _inspect() async {
    final file = widget.file;
    final inputs =
        file.encrypted ||
            file.originalBytes.length > PdfFile.maxSignatureSourceBytes
        ? _readInputs(file)
        : await compute(
            _readInputs,
            file,
            debugLabel: 'Inspect PDF signature ranges',
          );
    final entries = <_Inspection>[];
    for (final input in inputs) {
      if (!mounted) break;
      final result = await _verify(input, file.originalBytes);
      entries.add((
        name: input.fieldName,
        result: result,
        laterRevisions: input.laterRevisions,
        modifications:
            result == _Result.verifiedTrusted ||
                result == _Result.verifiedUntrusted
            ? input.modifications
            : null,
      ));
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    return FutureBuilder<List<_Inspection>>(
      future: _entries,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text(
              t(
                'Could not inspect signatures.',
                'Signaturen konnten nicht geprüft werden.',
                'تعذّر فحص التوقيعات.',
              ),
            ),
          );
        }
        final entries = snapshot.data;
        if (entries == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (entries.isEmpty) {
          return Center(
            child: Text(
              t(
                'This PDF has no signature fields.',
                'Diese PDF-Datei hat keine Signaturfelder.',
                'لا يحتوي ملف PDF هذا على حقول توقيع.',
              ),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              t(
                'Checks the PDF as opened. On macOS, certificate trust uses the current trust store and cached information.',
                'Geprüft wird die PDF-Datei in der geöffneten Fassung. Unter macOS nutzt die Zertifikatsprüfung den aktuellen Vertrauensspeicher und zwischengespeicherte Informationen.',
                'يُفحص ملف PDF كما كان عند فتحه. يستخدم التحقق على macOS مخزن الثقة الحالي والمعلومات المخزّنة مؤقتًا.',
              ),
            ),
            if (widget.file.form.fields
                .where((field) => field.type == 'Sig')
                .skip(PdfFile.maxSignatureInputs)
                .isNotEmpty)
              Text(
                t(
                  'Showing the first ${PdfFile.maxSignatureInputs} signature fields.',
                  'Die ersten ${PdfFile.maxSignatureInputs} Signaturfelder werden angezeigt.',
                  'تُعرض حقول التوقيع الـ ${PdfFile.maxSignatureInputs} الأولى.',
                ),
              ),
            for (final entry in entries)
              ListTile(
                title: Text(
                  entry.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _label(entry.result, earlier: entry.laterRevisions > 0),
                    ),
                    if (entry.laterRevisions > 0)
                      Text(
                        t(
                          'Earlier revision only. Later revisions are outside this signature check.',
                          'Nur frühere Revision. Spätere Revisionen sind von dieser Signaturprüfung ausgenommen.',
                          'يشمل الفحص مراجعة سابقة فقط. المراجعات اللاحقة خارج نطاق هذا التحقق من التوقيع.',
                        ),
                      ),
                    if (entry.modifications case final modifications?)
                      ..._modificationLabels(
                        modifications,
                        entry.laterRevisions > 0,
                      ).map((label) => Text(label)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Iterable<String> _modificationLabels(
    PdfSignatureModifications changes,
    bool earlier,
  ) sync* {
    final t = widget.t;
    switch (changes.certification) {
      case PdfCertificationPermission.noChanges:
        yield t(
          'Certification prohibits ordinary document changes.',
          'Die Zertifizierung verbietet gewöhnliche Dokumentänderungen.',
          'يحظر التصديق التغييرات العادية في المستند.',
        );
      case PdfCertificationPermission.formsAndSignatures:
        yield t(
          'Certification permits form filling, signing, and page templates.',
          'Die Zertifizierung erlaubt das Ausfüllen, Signieren und Einfügen von Seitenvorlagen.',
          'يسمح التصديق بتعبئة النماذج والتوقيع وإنشاء صفحات من القوالب.',
        );
      case PdfCertificationPermission.annotations:
        yield t(
          'Certification permits form filling, signing, page templates, and annotation changes.',
          'Die Zertifizierung erlaubt das Ausfüllen, Signieren, Einfügen von Seitenvorlagen und Ändern von Anmerkungen.',
          'يسمح التصديق بتعبئة النماذج والتوقيع وإنشاء صفحات من القوالب وتعديل التعليقات التوضيحية.',
        );
      case null:
        break;
    }
    final fields = changes.fieldNames.take(8).join(', ');
    final names = changes.fieldNames.length > 8 ? '$fields …' : fields;
    switch (changes.fieldScope) {
      case PdfSignedFieldScope.all:
        yield t(
          'The signature locks all fields.',
          'Die Signatur sperrt alle Felder.',
          'يقفل التوقيع جميع الحقول.',
        );
      case PdfSignedFieldScope.include:
        yield t(
          'Fields locked by this signature: $names',
          'Durch diese Signatur gesperrte Felder: $names',
          'الحقول التي يقفلها التوقيع: $names',
        );
      case PdfSignedFieldScope.exclude:
        yield t(
          'Fields exempt from this signature’s lock: $names',
          'Von dieser Signatursperre ausgenommene Felder: $names',
          'الحقول المستثناة من القفل: $names',
        );
      case null:
        break;
    }
    if (changes.changedFields.isNotEmpty) {
      final fields = changes.changedFields.take(8).join(', ');
      final names = changes.changedFields.length > 8 ? '$fields …' : fields;
      yield t(
        'Restricted fields changed or removed: $names',
        'Geschützte Felder geändert oder entfernt: $names',
        'تم تغيير حقول مقيدة أو إزالتها: $names',
      );
    }
    if (changes.changedPages.isNotEmpty) {
      final pages = changes.changedPages.join(', ');
      yield t(
        'Content streams differ on certified pages: $pages',
        'Inhaltsdaten zertifizierter Seiten unterscheiden sich: $pages',
        'تختلف بيانات المحتوى في الصفحات المصدّقة: $pages',
      );
    }
    if (earlier || changes.limited) {
      yield t(
        'Review of modification permissions is partial.',
        'Die Prüfung der Änderungsberechtigungen ist unvollständig.',
        'مراجعة أذونات التعديل جزئية.',
      );
    }
  }

  String _label(_Result result, {bool earlier = false}) {
    final t = widget.t;
    return switch (result) {
      _Result.verifiedTrusted when earlier => t(
        'Earlier revision signature verified. Certificate trusted on this Mac.',
        'Signatur der früheren Revision geprüft. Zertifikat auf diesem Mac vertrauenswürdig.',
        'تم التحقق من توقيع المراجعة السابقة. الشهادة موثوقة على هذا الجهاز.',
      ),
      _Result.verifiedUntrusted when earlier => t(
        'Earlier revision signature verified. Certificate trust could not be established.',
        'Signatur der früheren Revision geprüft. Zertifikatsvertrauen konnte nicht bestätigt werden.',
        'تم التحقق من توقيع المراجعة السابقة. تعذّر إثبات الثقة بالشهادة.',
      ),
      _Result.verifiedTrusted => t(
        'Signature verified. Certificate trusted on this Mac.',
        'Signatur geprüft. Zertifikat auf diesem Mac vertrauenswürdig.',
        'تم التحقق من التوقيع. الشهادة موثوقة على هذا الجهاز.',
      ),
      _Result.verifiedUntrusted => t(
        'Signature verified. Certificate trust could not be established.',
        'Signatur geprüft. Zertifikatsvertrauen konnte nicht bestätigt werden.',
        'تم التحقق من التوقيع. تعذّر إثبات الثقة بالشهادة.',
      ),
      _Result.invalid => t(
        'Signature verification failed.',
        'Signaturprüfung fehlgeschlagen.',
        'فشل التحقق من التوقيع.',
      ),
      _Result.malformed => t(
        'Invalid signature byte range.',
        'Ungültiger Signatur-Bytebereich.',
        'نطاق بايتات التوقيع غير صالح.',
      ),
      _Result.earlierRevision => t(
        'Could not identify the earlier signed revision.',
        'Die frühere signierte Revision konnte nicht identifiziert werden.',
        'تعذّر تحديد المراجعة السابقة الموقّعة.',
      ),
      _Result.unavailable => t(
        'Verification unavailable for this signature.',
        'Diese Signatur kann hier nicht geprüft werden.',
        'التحقق غير متاح لهذا التوقيع.',
      ),
    };
  }
}
