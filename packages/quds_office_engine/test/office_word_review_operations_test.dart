import 'dart:typed_data';

import 'package:quds_office_engine/quds_office_automation.dart';
import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:quds_office_engine/src/automation/office_operations.dart';
import 'package:test/test.dart';

Uint8List _docx() {
  final builder = DocxDocumentBuilder()
    ..heading('Report for {{client}}')
    ..paragraph('The cat sat. A category of cats.')
    ..paragraph('Bold words here.', bold: true)
    ..heading('Method', level: 2)
    ..paragraph('Old method text.')
    ..paragraph('More old text.')
    ..heading('Results', level: 2)
    ..paragraph('Signed {{name}} on {{ date }}.')
    ..table([
      ['A', 'B'],
      ['1', '2'],
    ])
    ..paragraph('End.');
  return builder.build();
}

Future<WmlDocument> _run(
  List<(String, Map<String, Object?>)> steps, [
  Uint8List? bytes,
]) async {
  final document = OfficeOperationDocument.open(
    bytes ?? _docx(),
    OfficeMacroFormat.docx,
  );
  for (final (tool, arguments) in steps) {
    document.apply('docx.$tool', arguments);
  }
  return WordDeserializer().readBytes(await document.save());
}

List<String> _texts(WmlDocument doc) => [
  for (final p in doc.paragraphs) p.text,
];

void main() {
  test('every review operation is in the catalog', () {
    final fields = OfficeOperationCatalog.fields(OfficeMacroFormat.docx);
    for (final op in [
      'findReplace',
      'fillPlaceholders',
      'replaceUnderHeading',
      'pageBreak',
      'tableDelete',
      'revisionAccept',
      'revisionReject',
      'trackChanges',
      'watermark',
      'documentProperties',
      'citationInsert',
      'citationUpdate',
      'citationDelete',
      'citationUnlink',
      'bibliographyInsert',
      'bibliographyUpdate',
    ]) {
      expect(fields, contains(op));
    }
  });

  group('find', () {
    final doc = WordDeserializer().readBytes(_docx());

    test('literal, case and whole words', () {
      final all = WordFind.find(doc, WordFindQuery(find: 'cat'));
      expect(all.map((m) => m.text), ['cat', 'cat', 'cat']);
      final words = WordFind.find(
        doc,
        WordFindQuery(find: 'cat', wholeWord: true),
      );
      expect(words, hasLength(1));
      expect(words.single.paragraph, 1);
      expect(words.single.start, 4);
      expect(
        WordFind.find(doc, WordFindQuery(find: 'CAT', matchCase: true)),
        isEmpty,
      );
    });

    test('regex and formatting filters', () {
      final regex = WordFind.find(
        doc,
        WordFindQuery(find: r'\{\{\s*(\w+)\s*\}\}', regex: true),
      );
      expect(regex.map((m) => m.groups[1]), ['client', 'name', 'date']);
      final bold = WordFind.find(
        doc,
        WordFindQuery(find: 'words', match: {'bold': true}),
      );
      expect(bold, hasLength(1));
      expect(
        WordFind.find(
          doc,
          WordFindQuery(find: 'words', match: {'bold': false}),
        ),
        isEmpty,
      );
      final headings = WordFind.find(
        doc,
        WordFindQuery(find: 'e', match: {'heading': 2}),
      );
      expect(headings.map((m) => m.paragraph).toSet(), {3, 6});
      expect(
        () => WordFindQuery(find: 'x', match: {'shiny': true}),
        throwsArgumentError,
      );
      expect(() => WordFindQuery(find: '(', regex: true), throwsArgumentError);
    });
  });

  test('findReplace replaces and formats, with regex groups', () async {
    final doc = await _run([
      ('findReplace', {'find': 'cat', 'replace': 'dog', 'wholeWord': true}),
      (
        'findReplace',
        {
          'find': r'(\w+) method',
          'regex': true,
          'replace': r'New $1',
          'format': {'italic': true},
        },
      ),
      (
        'findReplace',
        {
          'find': 'words',
          'match': {'bold': true},
          'format': {'highlight': 'FFFF00'},
        },
      ),
    ]);
    final texts = _texts(doc);
    expect(texts[1], 'The dog sat. A category of cats.');
    expect(texts[4], 'New Old text.');
    final italic = doc.paragraphs.elementAt(4).inlines.whereType<WmlRun>();
    expect(italic.first.text, 'New Old');
    expect(italic.first.properties.italic, isTrue);
    final bold = doc.paragraphs.elementAt(2).inlines.whereType<WmlRun>();
    expect(
      bold.where((r) => r.text == 'words').single.properties.highlight,
      isNotNull,
    );
  });

  test('fillPlaceholders fills and refuses missing data', () async {
    final doc = await _run([
      (
        'fillPlaceholders',
        {
          'data': {'client': 'ACME', 'name': 'Ada', 'date': '1 May'},
        },
      ),
    ]);
    expect(_texts(doc).first, 'Report for ACME');
    expect(_texts(doc), contains('Signed Ada on 1 May.'));
    expect(
      () => _run([
        (
          'fillPlaceholders',
          {
            'data': {'client': 'ACME'},
          },
        ),
      ]),
      throwsA(anything),
    );
  });

  test('replaceUnderHeading swaps the section body', () async {
    final doc = await _run([
      (
        'replaceUnderHeading',
        {
          'heading': 'Method',
          'paragraphs': ['First new.', 'Second new.'],
        },
      ),
    ]);
    final texts = _texts(doc);
    final at = texts.indexOf('Method');
    expect(texts.sublist(at, at + 4), [
      'Method',
      'First new.',
      'Second new.',
      'Results',
    ]);
    expect(texts, isNot(contains('Old method text.')));
  });

  test('pageBreak, tableDelete and documentProperties', () async {
    final doc = await _run([
      ('pageBreak', {'paragraph': 1, 'offset': 13}),
      ('tableDelete', {'table': 0}),
      ('documentProperties', {'title': 'Quarterly', 'keywords': 'report, q1'}),
    ]);
    final texts = _texts(doc);
    expect(texts[1], 'The cat sat. ');
    expect(texts[2], 'A category of cats.');
    expect(doc.paragraphs.elementAt(2).properties.pageBreakBefore, isTrue);
    expect(doc.sections.expand((s) => s.blocks).whereType<WmlTable>(), isEmpty);
    expect(doc.properties.title, 'Quarterly');
    expect(doc.properties.keywords, 'report, q1');
  });

  test('Zotero citations and bibliography round trip', () async {
    const uri = 'http://zotero.org/users/12345/items/ABCD2345';
    final item = {
      'uris': [uri],
      'itemData': {
        'type': 'article-journal',
        'title': 'On cats',
        'author': [
          {'family': 'Smith', 'given': 'Ada'},
        ],
        'issued': {
          'date-parts': [
            [2020],
          ],
        },
      },
      'locator': '12',
    };
    final doc = await _run([
      (
        'citationInsert',
        {
          'paragraph': 1,
          'offset': 12,
          'items': [item],
          'text': '(Smith 2020, p. 12)',
        },
      ),
      (
        'bibliographyInsert',
        {'index': 0, 'text': 'Smith, A. (2020). On cats.'},
      ),
    ]);
    final fields = WordZotero.fields(doc);
    final citation = fields.singleWhere(
      (f) => f.kind == ZoteroFieldKind.citation,
    );
    expect(citation.cachedText, '(Smith 2020, p. 12)');
    expect(
      ((citation.citation!.toJson()['citationItems'] as List).single
          as Map)['uris'],
      [uri],
    );
    expect(
      fields.where((f) => f.kind == ZoteroFieldKind.bibliography),
      hasLength(1),
    );
    expect(doc.paragraphs.elementAt(2).text, contains('(Smith 2020, p. 12)'));

    final bytes = WordSerializer().writeBytes(doc);
    final updated = await _run([
      ('citationUpdate', {'citation': 0, 'text': '(Smith 2020)'}),
      (
        'bibliographyUpdate',
        {'bibliography': 0, 'text': 'Smith, Ada. 2020. On cats.'},
      ),
    ], bytes);
    final again = WordZotero.fields(updated);
    expect(
      again.singleWhere((f) => f.kind == ZoteroFieldKind.citation).cachedText,
      '(Smith 2020)',
    );
    final unlinked = await _run([
      ('citationUnlink', {'citation': 0}),
    ], bytes);
    expect(
      WordZotero.fields(
        unlinked,
      ).where((f) => f.kind == ZoteroFieldKind.citation),
      isEmpty,
    );
    expect(_texts(unlinked).join(), contains('(Smith 2020, p. 12)'));
    final deleted = await _run([
      ('citationDelete', {'citation': 0}),
    ], bytes);
    expect(_texts(deleted).join(), isNot(contains('Smith 2020')));
    final inspected = OfficeOperationCatalog.inspect(doc);
    expect(
      (inspected['citations']! as List).single,
      containsPair('text', '(Smith 2020, p. 12)'),
    );
  });

  test('revisions accept and reject', () async {
    Uint8List tracked() {
      final document = WmlDocument.empty(text: 'Hello world');
      WordRevisions.record(
        document,
        kind: WmlRevisionKind.insert,
        paragraphIndex: 0,
        start: 6,
        end: 11,
        text: 'world',
      );
      return WordSerializer().writeBytes(document);
    }

    final source = WordDeserializer().readBytes(tracked());
    expect(source.revisions, hasLength(1));
    final id = source.revisions.single.id;
    final inspected = OfficeOperationCatalog.inspect(source);
    expect((inspected['revisions']! as List).single, containsPair('id', id));

    final accepted = await _run([
      ('revisionAccept', {'id': id}),
    ], tracked());
    expect(accepted.revisions, isEmpty);
    expect(_texts(accepted).single, 'Hello world');
    final rejected = await _run([('revisionReject', {})], tracked());
    expect(rejected.revisions, isEmpty);
    expect(_texts(rejected).single, 'Hello ');
    expect(
      () => _run([
        ('revisionAccept', {'id': 99}),
      ], tracked()),
      throwsA(anything),
    );
    // Other edits would go untracked, so they need tracking turned off.
    expect(
      () => _run([
        ('replaceText', {'paragraph': 0, 'text': 'Bye'}),
      ], tracked()),
      throwsA(isA<UnsupportedError>()),
    );
    final edited = await _run([
      ('trackChanges', {'enabled': false}),
      ('replaceText', {'paragraph': 0, 'start': 0, 'end': 5, 'text': 'Bye'}),
    ], tracked());
    expect(edited.trackRevisions, isFalse);
    expect(_texts(edited).single, startsWith('Bye'));
  });
}
