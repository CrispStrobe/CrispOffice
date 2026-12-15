import 'package:quds_office_engine/quds_office_automation.dart';
import 'package:quds_office_engine/quds_office_engine.dart';

import 'contract.dart';
import 'files.dart';
import 'find.dart';
import 'kind.dart';
import 'limits.dart';
import 'read.dart';

/// The most issues `check` reports.
const docMaxIssues = 500;

/// `check IN`: problems an agent should fix before handing a document on,
/// each with a severity, a code, where it is and, when there is one, the
/// operation that fixes it.
Future<DocOutcome> docCheck(String path, {DocLimits? limits}) async {
  final limit = limits ?? DocLimits.defaults();
  final bytes = readInputFile(path, maxBytes: limit.maxBytes);
  return runLimited(() async {
    final detection = detectDocument(bytes, name: path);
    if (detection.encrypted) {
      throw const DocException(
        DocErrorCode.encrypted,
        'The document is encrypted.',
      );
    }
    final issues = <Map<String, Object?>>[];
    if (detection.kind.isSheet) {
      _checkSheet(readWorkbook(bytes, detection), issues);
    } else if (detection.kind.isText) {
      _checkWord(await wordDocumentOf(bytes, detection), issues);
    } else {
      throw DocException(
        DocErrorCode.unsupportedFormat,
        'check works on Word, ODT and spreadsheet files, not '
        '${detection.kind.name}.',
      );
    }
    final truncated = issues.length > docMaxIssues;
    return DocOutcome({
      'kind': detection.kind.name,
      'ok': !issues.any((i) => i['severity'] == 'error'),
      'counts': {
        for (final severity in const ['error', 'warning', 'info'])
          severity: issues.where((i) => i['severity'] == severity).length,
      },
      'issues': issues.take(docMaxIssues).toList(),
      'truncated': truncated,
    });
  }, timeout: limit.timeout);
}

Map<String, Object?> _issue(
  String severity,
  String code,
  String message, {
  Map<String, Object?>? where,
  Map<String, Object?>? fix,
}) => {
  'severity': severity,
  'code': code,
  'message': message,
  'where': ?where,
  'fix': ?fix,
};

final _referenceField = RegExp(
  r'^\s*(REF|PAGEREF|NOTEREF)\s+([^\s\\]+)',
  caseSensitive: false,
);

void _checkWord(WmlDocument doc, List<Map<String, Object?>> issues) {
  final bookmarks = {
    for (final range in WordBookmarks.ranges(doc)) range.name.toLowerCase(),
  };
  final body = doc.paragraphs.toList();
  for (final (index, paragraph) in body.indexed) {
    final instructions = {
      ?paragraph.properties.fieldInstruction,
      for (final run in paragraph.inlines.whereType<WmlRun>())
        ?run.fieldInstruction,
    };
    for (final instruction in instructions) {
      final reference = _referenceField.firstMatch(instruction);
      if (reference != null &&
          !bookmarks.contains(reference[2]!.toLowerCase())) {
        issues.add(
          _issue(
            'error',
            'broken_reference',
            'A ${reference[1]!.toUpperCase()} field points to the missing '
                'bookmark "${reference[2]}".',
            where: {'paragraph': index},
          ),
        );
      }
    }
    final level =
        paragraph.properties.headingLevel ?? WordToc.headingLevelOf(paragraph);
    if (level != null && level > 0 && paragraph.text.trim().isEmpty) {
      issues.add(
        _issue(
          'warning',
          'empty_heading',
          'A heading has no text.',
          where: {'paragraph': index},
          fix: {
            'tool': 'docx.paragraphDelete',
            'arguments': {'paragraph': index},
          },
        ),
      );
    }
  }
  final placeholders = WordFind.find(
    doc,
    WordFindQuery(
      find: r'\{\{\s*[\p{L}\p{N}_.\- ]{1,100}?\s*\}\}',
      regex: true,
      scope: WordFindScope.all,
    ),
    limit: 100,
  );
  if (placeholders.isNotEmpty) {
    final names = {
      for (final m in placeholders)
        m.text.substring(2, m.text.length - 2).trim(),
    };
    issues.add(
      _issue(
        'error',
        'unfilled_placeholder',
        'Placeholders are not filled: ${names.join(', ')}.',
        where: placeholders.first.toJson(),
        fix: {
          'tool': 'docx.fillPlaceholders',
          'arguments': {
            'data': {for (final name in names) name: '…'},
          },
        },
      ),
    );
  }
  try {
    for (final (index, field) in WordZotero.fields(doc).indexed) {
      if (!field.isValid) {
        issues.add(
          _issue(
            'error',
            'broken_citation',
            'A Zotero ${field.kind.name} field has unreadable data.',
            where: {'field': index, 'text': field.cachedText},
          ),
        );
      }
    }
  } on Object {
    issues.add(
      _issue(
        'warning',
        'citations_unreadable',
        'The Zotero fields could not all be read.',
      ),
    );
  }
  final hasHeadings = body.any(
    (p) => (p.properties.headingLevel ?? WordToc.headingLevelOf(p) ?? 0) > 0,
  );
  final tocs = OfficeOperationCatalog.inspect(doc)['tocs'];
  if (tocs is List && tocs.isNotEmpty && !hasHeadings) {
    issues.add(
      _issue(
        'warning',
        'empty_toc',
        'There is a table of contents but no headings.',
      ),
    );
  }
  for (final (index, visual) in doc.visuals.indexed) {
    if (visual.visual.isPicture && visual.visual.title.trim().isEmpty) {
      issues.add(
        _issue(
          'info',
          'image_without_alt_text',
          'An image has no alternative text.',
          where: {'image': index},
          fix: {
            'tool': 'docx.imageWrap',
            'arguments': {'image': index, 'altTitle': '…'},
          },
        ),
      );
    }
  }
  if (doc.revisions.isNotEmpty) {
    issues.add(
      _issue(
        'info',
        'tracked_changes',
        '${doc.revisions.length} tracked changes are not accepted or '
            'rejected.',
        fix: {'tool': 'docx.revisionAccept', 'arguments': <String, Object?>{}},
      ),
    );
  }
  if (doc.comments.isNotEmpty) {
    issues.add(
      _issue(
        'info',
        'comments',
        'The document has ${doc.comments.length} comments.',
      ),
    );
  }
  if (doc.properties.title.trim().isEmpty) {
    issues.add(
      _issue(
        'info',
        'no_title',
        'The document properties have no title.',
        fix: {
          'tool': 'docx.documentProperties',
          'arguments': {'title': '…'},
        },
      ),
    );
  }
}

const _errorValues = {
  '#REF!',
  '#DIV/0!',
  '#NAME?',
  '#VALUE!',
  '#N/A',
  '#NUM!',
  '#NULL!',
  '#SPILL!',
  '#CALC!',
};

void _checkSheet(SmlWorkbook workbook, List<Map<String, Object?>> issues) {
  try {
    FormulaEvaluator.recalculate(workbook);
  } on Object catch (error) {
    issues.add(
      _issue(
        'warning',
        'recalculation_failed',
        'The formulas could not all be recalculated: $error',
      ),
    );
  }
  for (final sheet in workbook.sheets) {
    final cells = sheet.allCells.toList()
      ..sort(
        (a, b) => a.ref.row == b.ref.row
            ? a.ref.col.compareTo(b.ref.col)
            : a.ref.row.compareTo(b.ref.row),
      );
    for (final cell in cells) {
      final value = cell.value?.toString();
      if (value != null && _errorValues.contains(value)) {
        issues.add(
          _issue(
            'error',
            'formula_error',
            '${sheet.name}!${cell.ref.a1} is $value.',
            where: {
              'sheet': sheet.name,
              'cell': cell.ref.a1,
              if (cell.formula != null) 'formula': '=${cell.formula}',
            },
          ),
        );
        if (issues.length > docMaxIssues) return;
      }
    }
  }
  for (final name in workbook.definedNames) {
    if (name.formula.contains('#REF!')) {
      issues.add(
        _issue(
          'error',
          'broken_name',
          'A defined name refers to a deleted range.',
          where: {'name': name.name},
        ),
      );
    }
  }
}
