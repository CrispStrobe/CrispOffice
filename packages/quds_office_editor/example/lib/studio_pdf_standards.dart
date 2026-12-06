import 'package:flutter/material.dart';
import 'package:quds_office_engine/pdf_file.dart';

/// File-level identification and checks shown separately from editable metadata.
class StudioPdfStandards extends StatelessWidget {
  const StudioPdfStandards({
    super.key,
    required this.report,
    required this.t,
    required this.copyAllowed,
  });

  final PdfConformanceInspection report;
  final String Function(String, String, String) t;
  final bool copyAllowed;

  @override
  Widget build(BuildContext context) {
    final unspecified = t('Unspecified', 'Nicht angegeben', 'غير محدد');
    String flag(bool? value) => switch (value) {
      true => t('Yes', 'Ja', 'نعم'),
      false => t('No', 'Nein', 'لا'),
      null => unspecified,
    };
    final absent = t('Undeclared', 'Nicht deklariert', 'غير معلن');
    String claim(PdfDeclaredProfile? profile, bool declared) {
      if (profile == null) {
        return declared
            ? t('Invalid identification', 'Ungültige Kennung', 'تعريف غير صالح')
            : absent;
      }
      final revision = profile.revision;
      return [
        profile.label,
        if (revision != null)
          t('revision $revision', 'Revision $revision', 'المراجعة $revision'),
        ?profile.amendment,
        ?profile.corrigendum,
      ].join(' · ');
    }

    final facts = [
      (
        t(
          'Declared accessibility profile',
          'Deklariertes Barrierefreiheitsprofil',
          'ملف إمكانية الوصول المعلن',
        ),
        claim(report.pdfUa, report.hasPdfUaIdentification),
      ),
      (
        t(
          'Declared archival profile',
          'Deklariertes Archivprofil',
          'ملف الأرشفة المعلن',
        ),
        claim(report.pdfA, report.hasPdfAIdentification),
      ),
      (
        t('PDF version', 'PDF-Version', 'إصدار PDF'),
        report.effectivePdfVersion,
      ),
      (
        t('Structure tree', 'Strukturbaum', 'شجرة البنية'),
        report.hasStructureTree
            ? t('Present', 'Vorhanden', 'موجودة')
            : t('Absent', 'Fehlt', 'غير موجودة'),
      ),
      (t('Marked flag', 'Marked-Flag', 'علامة Marked'), flag(report.marked)),
      (
        t('Suspects flag', 'Suspects-Flag', 'علامة Suspects'),
        flag(report.suspects),
      ),
      (
        t('XMP metadata', 'XMP-Metadaten', 'بيانات XMP الوصفية'),
        switch (report.metadataStatus) {
          PdfConformanceMetadataStatus.absent => t(
            'Absent',
            'Fehlt',
            'غير موجودة',
          ),
          PdfConformanceMetadataStatus.parsed => t(
            'Readable',
            'Lesbar',
            'قابلة للقراءة',
          ),
          PdfConformanceMetadataStatus.unreadable => t(
            'Unreadable',
            'Nicht lesbar',
            'غير قابلة للقراءة',
          ),
          PdfConformanceMetadataStatus.malformed => t(
            'Malformed',
            'Fehlerhaft',
            'تالفة',
          ),
        },
      ),
      (
        t('Document language', 'Dokumentsprache', 'لغة المستند'),
        report.documentLanguage.isEmpty ? unspecified : report.documentLanguage,
      ),
      (
        t('XMP title', 'XMP-Titel', 'عنوان XMP'),
        report.xmpTitle.isEmpty ? unspecified : report.xmpTitle,
      ),
    ];
    final theme = Theme.of(context);
    return ListView(
      key: const PageStorageKey('pdf-properties-scroll-standards'),
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          t(
            'Profile declarations and basic checks. Conformance requires separate validation.',
            'Profildeklarationen und grundlegende Prüfungen. Die Konformität erfordert eine separate Validierung.',
            'إعلانات الملفات وفحوص أساسية. يتطلب التوافق تحققًا مستقلًا.',
          ),
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        for (final (label, value) in facts) ...[
          Text(label, style: theme.textTheme.labelLarge),
          if (copyAllowed) SelectableText(value) else Text(value),
          const Divider(height: 16),
        ],
        if (report.issues.isNotEmpty) ...[
          Text(
            t('Findings', 'Befunde', 'النتائج'),
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final issue in report.issues)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, size: 16),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_message(issue))),
                ],
              ),
            ),
        ],
      ],
    );
  }

  String _message(PdfConformanceIssue issue) => switch (issue) {
    PdfConformanceIssue.metadataUnreadable => t(
      'The XMP packet could not be read.',
      'Das XMP-Paket konnte nicht gelesen werden.',
      'تعذّرت قراءة حزمة XMP.',
    ),
    PdfConformanceIssue.metadataMalformed => t(
      'The XMP packet is malformed.',
      'Das XMP-Paket ist fehlerhaft.',
      'حزمة XMP تالفة.',
    ),
    PdfConformanceIssue.pdfAIdentificationMalformed => t(
      'The PDF/A declaration is malformed or conflicting.',
      'Die PDF/A-Deklaration ist fehlerhaft oder widersprüchlich.',
      'إعلان PDF/A تالف أو متعارض.',
    ),
    PdfConformanceIssue.pdfUaIdentificationMalformed => t(
      'The PDF/UA declaration is malformed or conflicting.',
      'Die PDF/UA-Deklaration ist fehlerhaft oder widersprüchlich.',
      'إعلان PDF/UA تالف أو متعارض.',
    ),
    PdfConformanceIssue.pdfAUnsupportedEdition => t(
      'This PDF/A edition is outside the basic checks.',
      'Diese PDF/A-Ausgabe liegt außerhalb der Grundprüfung.',
      'إصدار PDF/A خارج نطاق الفحص الأساسي.',
    ),
    PdfConformanceIssue.pdfUaUnsupportedEdition => t(
      'This PDF/UA edition is outside the basic checks.',
      'Diese PDF/UA-Ausgabe liegt außerhalb der Grundprüfung.',
      'إصدار PDF/UA خارج نطاق الفحص الأساسي.',
    ),
    PdfConformanceIssue.pdfAVersionMismatch => t(
      'The PDF version conflicts with the declared PDF/A profile.',
      'Die PDF-Version widerspricht dem deklarierten PDF/A-Profil.',
      'إصدار PDF يتعارض مع ملف PDF/A المعلن.',
    ),
    PdfConformanceIssue.pdfUaVersionMismatch => t(
      'The PDF version conflicts with the declared PDF/UA profile.',
      'Die PDF-Version widerspricht dem deklarierten PDF/UA-Profil.',
      'إصدار PDF يتعارض مع ملف PDF/UA المعلن.',
    ),
    PdfConformanceIssue.pdfAEncrypted => t(
      'The file is encrypted despite its PDF/A declaration.',
      'Die Datei ist trotz ihrer PDF/A-Deklaration verschlüsselt.',
      'الملف مشفّر رغم إعلان PDF/A.',
    ),
    PdfConformanceIssue.structureTreeMissing => t(
      'The expected structure tree is missing.',
      'Der erwartete Strukturbaum fehlt.',
      'شجرة البنية المتوقعة مفقودة.',
    ),
    PdfConformanceIssue.structureTreeEmpty => t(
      'The structure tree is empty.',
      'Der Strukturbaum ist leer.',
      'شجرة البنية فارغة.',
    ),
    PdfConformanceIssue.structureTreeTruncated => t(
      'Only part of the structure tree could be read.',
      'Der Strukturbaum konnte nur teilweise gelesen werden.',
      'تعذّرت قراءة شجرة البنية بالكامل.',
    ),
    PdfConformanceIssue.markedFlagMissing => t(
      'The PDF/UA profile expects the Marked flag.',
      'Das PDF/UA-Profil erwartet das Marked-Flag.',
      'يتوقع ملف PDF/UA علامة Marked.',
    ),
    PdfConformanceIssue.suspectsFlagSet => t(
      'The file flags its tags as suspect.',
      'Die Datei kennzeichnet ihre Tags als fragwürdig.',
      'يشير الملف إلى أن وسومه موضع شك.',
    ),
    PdfConformanceIssue.xmpTitleMissing => t(
      'A document title is missing from XMP.',
      'In XMP fehlt ein Dokumenttitel.',
      'عنوان المستند مفقود من XMP.',
    ),
    PdfConformanceIssue.displayDocTitleDisabled => t(
      'The file does not request displaying the document title.',
      'Die Datei fordert keine Anzeige des Dokumenttitels an.',
      'الملف لا يطلب عرض عنوان المستند.',
    ),
    PdfConformanceIssue.documentLanguageMissing => t(
      'The document has no default language.',
      'Das Dokument hat keine Standardsprache.',
      'المستند بلا لغة افتراضية.',
    ),
  };
}
