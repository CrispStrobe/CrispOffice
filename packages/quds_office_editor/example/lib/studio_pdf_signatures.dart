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

typedef _Inspection = ({String name, _Result result, int laterRevisions});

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
      entries.add((
        name: input.fieldName,
        result: await _verify(input, file.originalBytes),
        laterRevisions: input.laterRevisions,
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
                subtitle: entry.laterRevisions == 0
                    ? Text(_label(entry.result))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_label(entry.result, earlier: true)),
                          Text(
                            t(
                              'Earlier revision only. Later revisions are outside this signature check.',
                              'Nur frühere Revision. Spätere Revisionen sind von dieser Signaturprüfung ausgenommen.',
                              'يشمل الفحص مراجعة سابقة فقط. المراجعات اللاحقة خارج نطاق هذا التحقق من التوقيع.',
                            ),
                          ),
                        ],
                      ),
              ),
          ],
        );
      },
    );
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
