import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../builders/image_fit.dart';
import '../../opc/content_types.dart';
import '../../opc/office_package_parts.dart';
import '../../opc/opc_archive.dart';
import '../../opc/relationships.dart';
import '../../opc/zip/zip_reader.dart';
import '../../sheet/legacy/ods_charts.dart';
import '../../sheet/serial/native_charts.dart';
import '../../visual/office_media.dart';
import '../../visual/office_visual.dart';
import '../../xml/namespaces.dart';
import '../../xml/xml_node.dart';
import '../../xml/xml_writer.dart';
import '../model/wml_document.dart';
import '../model/word_zotero_data.dart';
import 'odt_docx_styles.dart';
import 'odt_reader_shapes.dart';
import 'word_ai_origin_io.dart';
import 'word_deserializer.dart';
import 'word_drawing_io.dart';

part 'odt_docx_lists.dart';
part 'odt_docx_tables.dart';
part 'odt_docx_sections.dart';

const _xlink = 'http://www.w3.org/1999/xlink';
const _dc = 'http://purl.org/dc/elements/1.1/';
const _meta = 'urn:oasis:names:tc:opendocument:xmlns:meta:1.0';
const _document = '/word/document.xml';

const _names =
    'xmlns:w="${OfficeNamespaces.w}" xmlns:r="${OfficeNamespaces.r}" '
    'xmlns:wp="${OfficeNamespaces.wp}" xmlns:a="${OfficeNamespaces.a}" '
    'xmlns:pic="${OfficeNamespaces.pic}" xmlns:mc="${OfficeNamespaces.mc}" '
    'xmlns:wps="${OfficeNamespaces.wps}" xmlns:wpg="${OfficeNamespaces.wpg}" '
    'xmlns:c="${OfficeNamespaces.c}" xmlns:wp14="${OfficeNamespaces.wp14}"';

/// Opens any OpenDocument text by saying it in the words of a Word file, which
/// the reader for those then reads.
///
/// `OdtDocumentReader.readBytes` keeps what Zotero needs exactly, and refuses
/// a file for one thing that it does not know. This one takes all that Word has
/// words for, and leaves the rest out: see [WmlDocument.leftOut].
final class OdtToDocx {
  OdtToDocx._(this._zip, this._content, this._styleRoot, this._metadata)
    : _styles = OdtDocxStyles(
        _content,
        _styleRoot,
        physical: RegExp('LibreOffice|OpenOffice|NeoOffice').hasMatch(
          _metadata
                  ?.firstChild('meta', namespaceUri: odtOffice)
                  ?.firstChild('generator', namespaceUri: _meta)
                  ?.text ??
              '',
        ),
      );

  final ZipReader _zip;
  final XmlElement _content;
  final XmlElement? _styleRoot, _metadata;
  final OdtDocxStyles _styles;
  final _package = OpcPackage.create(OpcPackageKind.word);

  /// As in [WmlDocument.leftOut].
  final leftOut = <String>{};

  late final _lists = _Lists(_styles);
  late final _sections = _Sections(this);
  var _ids = 0;
  var _cells = 0;
  final _footnotes = <String>[], _endnotes = <String>[], _comments = <String>[];
  final _bookmarks = <String, String>{};
  final _openBookmarks = <String, int>{};
  final _marked = <String>{};
  final _openComments = <String, int>{};

  /// The changes by their names, and those that are open.
  final _changes = <String, _Change>{};
  final _inserted = <String>[];
  var _tracks = false;

  /// Whether the next paragraph begins a page.
  var _breaks = false;

  /// Reads the file [bytes], which has to be an OpenDocument text.
  static Future<WmlDocument> readBytes(Uint8List bytes) async {
    final zip = ZipReader.fromBytes(
      bytes,
      maxEntries: 20000,
      rejectDuplicateNames: true,
    );
    const manifest = 'META-INF/manifest.xml';
    if (zip.contains(manifest) &&
        utf8
            .decode(zip.read(manifest, maxBytes: 1 << 24), allowMalformed: true)
            .contains(':encryption-data')) {
      throw UnsupportedError('The ODT file is protected by a password.');
    }
    final parts = OfficePackageParts(
      (name) => zip.contains(name)
          ? utf8.decode(
              zip.read(name, maxBytes: 64 * 1024 * 1024),
              allowMalformed: true,
            )
          : null,
    );
    final content = (await parts.xml('content.xml'))?.root;
    if (content == null) throw const FormatException('Missing ODT content.');
    final metadata = (await parts.xml('meta.xml'))?.root;
    final document = OdtToDocx._(
      zip,
      content,
      (await parts.xml('styles.xml'))?.root,
      metadata,
    ).read();
    WordAiOriginIo.readOdt(document, metadata);
    return document..sourceByteLength = bytes.length;
  }

  static String? _of(XmlElement node, String name, [String space = odtText]) =>
      node.getAttribute(name, namespaceUri: space);

  static bool _is(XmlElement node, String space, String name) =>
      node.localName == name && node.namespaceUri == space;

  /// The document that Word would have.
  WmlDocument read() {
    final body = _content
        .firstChild('body', namespaceUri: odtOffice)
        ?.firstChild('text', namespaceUri: odtOffice);
    if (body == null) throw const FormatException('Missing ODT text.');
    _readChanges(body);
    final story = _Story(_document, inStyles: false, body: true);
    final blocks = _blocks(body.childElements, story);
    _placeOnPages(body, story, blocks);
    final written = _sections.write(blocks);
    final color = _sections.pageColor;
    final background = color == null
        ? ''
        : wordElement('background', {'color': color});
    _package
        .getPart(_document)!
        .writeText(
          '<w:document $_names>$background<w:body>$written</w:body></w:document>',
        );
    _part(
      'styles',
      'styles',
      OfficeContentTypes.wordStyles,
      RelationshipTypes.styles,
      _styles.write(_lists.ofStyle),
    );
    final numbering = _lists.write();
    if (numbering.isNotEmpty) {
      _part(
        'numbering',
        'numbering',
        OfficeContentTypes.wordNumbering,
        RelationshipTypes.numbering,
        numbering,
      );
    }
    for (final (name, notes, type, link) in [
      (
        'footnote',
        _footnotes,
        OfficeContentTypes.wordFootnotes,
        RelationshipTypes.footnotes,
      ),
      (
        'endnote',
        _endnotes,
        OfficeContentTypes.wordEndnotes,
        RelationshipTypes.endnotes,
      ),
    ]) {
      if (notes.isEmpty) continue;
      _part(
        '${name}s',
        '${name}s',
        type,
        link,
        [
          for (final (id, kind) in const [
            (-1, 'separator'),
            (0, 'continuationSeparator'),
          ])
            wordElement(name, {
              'type': kind,
              'id': id,
            }, '<w:p><w:r><w:$kind/></w:r></w:p>'),
          ...notes,
        ].join(),
      );
    }
    if (_comments.isNotEmpty) {
      _part(
        'comments',
        'comments',
        OfficeContentTypes.wordComments,
        RelationshipTypes.comments,
        _comments.join(),
      );
    }
    _part(
      'settings',
      'settings',
      OfficeContentTypes.wordSettings,
      RelationshipTypes.settings,
      _settings(),
    );
    final document = WordDeserializer().read(_package);
    _readMetadata(document);
    _readPreferences(document);
    document.leftOut.addAll(leftOut);
    return document;
  }

  void _part(
    String name,
    String element,
    String type,
    String link,
    String body, {
    String? id,
  }) {
    _package.createPart(
      '/word/$name.xml',
      type,
      utf8.encode('<w:$element $_names>$body</w:$element>'),
    );
    _package
        .relationshipsFor(_document)
        .add(type: link, target: '$name.xml', id: id);
  }

  String _settings() {
    final defaults = _styles.resolved('paragraph', null, 'paragraph');
    final tab = OdtDocxStyles.twips(defaults['tab-stop-distance']);
    return [
      if (_sections.pageColor != null) '<w:displayBackgroundShape/>',
      if (_tracks) '<w:trackRevisions/>',
      if (tab != null && tab > 0) wordElement('defaultTabStop', {'val': tab}),
      if (_sections.hasEvenPages) '<w:evenAndOddHeaders/>',
      '<w:compat><w:compatSetting w:name="compatibilityMode" '
          'w:uri="http://schemas.microsoft.com/office/word" w:val="15"/>'
          '</w:compat>',
    ].join();
  }

  void _readMetadata(WmlDocument document) {
    final owner = _metadata?.firstChild('meta', namespaceUri: odtOffice);
    if (owner == null) return;
    String? said(String space, String name) {
      final value = owner.firstChild(name, namespaceUri: space)?.text;
      return value == null || value.isEmpty ? null : value;
    }

    final properties = document.properties;
    properties
      ..title = said(_dc, 'title') ?? properties.title
      ..subject = said(_dc, 'subject') ?? properties.subject
      ..description = said(_dc, 'description') ?? properties.description
      ..lastModifiedBy = said(_dc, 'creator') ?? properties.lastModifiedBy
      ..modifiedIso = said(_dc, 'date') ?? properties.modifiedIso
      ..creator = said(_meta, 'initial-creator') ?? properties.creator
      ..createdIso = said(_meta, 'creation-date') ?? properties.createdIso;
    final words = [
      for (final word in owner.childrenNamed('keyword', namespaceUri: _meta))
        word.text.trim(),
    ];
    if (words.isNotEmpty) properties.keywords = words.join(', ');
  }

  /// The settings that Zotero keeps in parts with numbers.
  void _readPreferences(WmlDocument document) {
    final owner = _metadata?.firstChild('meta', namespaceUri: odtOffice);
    if (owner == null) return;
    final parts = <int, String>{};
    for (final node in owner.childrenNamed(
      'user-defined',
      namespaceUri: _meta,
    )) {
      final number = RegExp(
        r'^ZOTERO_PREF_(\d{1,4})$',
      ).firstMatch(_of(node, 'name', _meta) ?? '')?[1];
      if (number != null) parts[int.parse(number)] = node.text;
    }
    if (parts.isEmpty) return;
    final numbers = parts.keys.toList()..sort();
    try {
      document.zoteroDocumentData = WordZoteroDocumentData.fromOdt(
        [for (final number in numbers) parts[number]!].join(),
      );
    } on FormatException {
      leftOut.add('zotero');
    } on UnsupportedError {
      leftOut.add('zotero');
    }
  }

  // Blocks -------------------------------------------------------------------

  List<_Block> _blocks(
    Iterable<XmlElement> nodes,
    _Story story, [
    _ListPlace? list,
  ]) {
    final result = <_Block>[];
    for (final node in nodes) {
      switch ((node.namespaceUri, node.localName)) {
        case (odtText, 'p' || 'h'):
          result.addAll(_paragraph(node, story, list));
          list = list?.after();
        case (odtText, 'list'):
          result.addAll(_list(node, story, list));
        case (odtText, 'numbered-paragraph'):
          result.addAll(_blocks(node.childElements, story, list));
        case (odtTable, 'table'):
          result.add(_table(node, story));
        case (odtText, 'section'):
          result.addAll(_section(node, story));
        case (
          odtText,
          'table-of-content' ||
              'illustration-index' ||
              'table-index' ||
              'object-index' ||
              'user-index' ||
              'alphabetical-index' ||
              'bibliography',
        ):
          result.addAll(_index(node, story));
        case (odtText, 'change' || 'change-start' || 'change-end'):
          final line = _Line(story);
          _change(node, line, _plain);
          if (line.out.isNotEmpty) {
            result.add(_Paragraph({}, '${line.out}'));
          }
        case (
          odtText,
          'tracked-changes' ||
              'sequence-decls' ||
              'variable-decls' ||
              'user-field-decls' ||
              'dde-connection-decls' ||
              'soft-page-break' ||
              'alphabetical-index-auto-mark-file',
        ):
          break;
        case (odtOffice, 'forms'):
          if (node.childElements.isNotEmpty) leftOut.add('forms');
        case (odtDraw, _):
          // Those on a page are placed when the text is there.
          if (!story.body) {
            final line = _Line(story);
            _inline([node], line, _plain);
            result.add(_Paragraph({}, '${line.out}'));
          }
        default:
          // Whatever it is, its text is not lost.
          result.addAll(_blocks(node.childElements, story, list));
      }
    }
    return result;
  }

  static const _plain = OdtTextLook({}, {});

  List<_Block> _paragraph(XmlElement node, _Story story, _ListPlace? list) {
    final name = _of(node, 'style-name');
    final look = _styles.paragraph(name, inStyles: story.inStyles);
    final properties = {...look.properties};
    final line = _Line(story)..rightToLeft = look.rightToLeft;
    final level = node.localName == 'h'
        ? int.tryParse(_of(node, 'outline-level') ?? '1') ?? 1
        : null;
    if (level != null &&
        level >= 1 &&
        level <= 9 &&
        _styles.outlineOf(name, inStyles: story.inStyles) != level) {
      properties['outlineLvl'] = wordElement('outlineLvl', {'val': level - 1});
    }
    if (list != null) {
      _lists.place(list, properties, ownIndent: look.ownIndent);
    } else if (level != null && _of(node, 'is-list-header') != 'true') {
      final numbering = _lists.ofOutline(level, name);
      if (numbering != null) properties['numPr'] = numbering;
    }
    if (_breaks) {
      properties['pageBreakBefore'] = '<w:pageBreakBefore/>';
      _breaks = false;
    }
    if (look.values['break-before'] == 'column') {
      line.out.write('<w:r><w:br w:type="column"/></w:r>');
    }
    if (look.values['break-after'] == 'page') _breaks = true;
    if (story.ground case final ground?) {
      properties['shd'] ??= ground;
    }
    final mark = OdtDocxStyles.runProperties(look.text.own);
    if (mark.isNotEmpty) properties['rPr'] = mark;
    _inline(node.children, line, look.text);
    return [
      _Paragraph(properties, '${line.out}')
        ..master = look.master
        ..firstPage = int.tryParse(look.values['page-number'] ?? ''),
      ...line.after,
    ];
  }

  List<_Block> _list(XmlElement node, _Story story, _ListPlace? around) {
    final place = _lists.enter(node, around, inStyles: story.inStyles);
    final result = <_Block>[];
    for (final item in node.childElements) {
      if (item.namespaceUri != odtText) continue;
      final header = item.localName == 'list-header';
      if (!header && item.localName != 'list-item') continue;
      result.addAll(
        _blocks(
          item.childElements.where((one) => !_is(one, odtText, 'number')),
          story,
          header
              ? place.after()
              : _lists.item(place, item, inStyles: story.inStyles),
        ),
      );
    }
    return result;
  }

  List<_Block> _section(XmlElement node, _Story story) {
    final name = _of(node, 'name') ?? '';
    final inner = _blocks(
      node.childElements.where(
        (one) =>
            one.localName != 'section-source' && one.localName != 'dde-source',
      ),
      story,
    );
    if (_zoteroCode(name) case final code? when code.startsWith('BIBL')) {
      _wrapField(inner, ' ADDIN ZOTERO_$code ');
      return inner;
    }
    final columns = story.body && !story.nested
        ? _sections.columnsOf(
            _styles
                .chain(
                  'section',
                  _of(node, 'style-name'),
                  inStyles: story.inStyles,
                )
                .lastOrNull
                ?.firstChild('section-properties', namespaceUri: odtStyle),
          )
        : null;
    return columns == null
        ? inner
        : [_Columns(columns), ...inner, _Columns(null)];
  }

  List<_Block> _index(XmlElement node, _Story story) {
    final body = node.firstChild('index-body', namespaceUri: odtText);
    if (body == null) {
      return _blocks(
        node.childElements.where((one) => !one.localName.endsWith('-source')),
        story,
      );
    }
    final title = <_Block>[], entries = <_Block>[];
    for (final part in body.childElements) {
      (_is(part, odtText, 'index-title') ? title : entries).addAll(
        _blocks([part], story),
      );
    }
    if (_is(node, odtText, 'table-of-content')) {
      final source = node.firstChild(
        'table-of-content-source',
        namespaceUri: odtText,
      );
      final levels = int.tryParse(
        source == null ? '' : _of(source, 'outline-level') ?? '',
      );
      _wrapField(
        entries,
        ' TOC \\o "1-${(levels ?? 9).clamp(1, 9)}" \\h \\z \\u ',
      );
    }
    return [...title, ...entries];
  }

  /// Makes [blocks] the result of a field with this [instruction].
  static void _wrapField(List<_Block> blocks, String instruction) {
    final paragraphs = blocks.whereType<_Paragraph>().toList();
    if (paragraphs.isEmpty) return;
    paragraphs.first.content =
        '${_fieldStart(instruction)}${paragraphs.first.content}';
    paragraphs.last.content = '${paragraphs.last.content}$_fieldEnd';
  }

  static String _fieldStart(String instruction) =>
      '<w:r><w:fldChar w:fldCharType="begin"/></w:r>'
      '<w:r>${wordText('instrText', instruction)}</w:r>'
      '<w:r><w:fldChar w:fldCharType="separate"/></w:r>';
  static const _fieldEnd = '<w:r><w:fldChar w:fldCharType="end"/></w:r>';

  /// Shapes of the body that stand on a page go into a paragraph there, as far
  /// as that is known: the page is only so if the file says where it begins.
  void _placeOnPages(XmlElement body, _Story story, List<_Block> blocks) {
    final pages = <List<XmlElement>>[];
    for (final node in body.childElements) {
      if (node.namespaceUri != odtDraw) continue;
      final page = int.tryParse(_of(node, 'anchor-page-number') ?? '1') ?? 1;
      while (pages.length < page.clamp(1, 1000)) {
        pages.add([]);
      }
      pages[page.clamp(1, 1000) - 1].add(node);
    }
    if (pages.isEmpty) return;
    final starts = <_Paragraph>[];
    for (final block in blocks.whereType<_Paragraph>()) {
      if (starts.isEmpty ||
          block.master != null ||
          block.properties.containsKey('pageBreakBefore')) {
        starts.add(block);
      }
    }
    if (starts.isEmpty) {
      starts.add(_Paragraph({}, ''));
      blocks.add(starts.single);
    }
    for (final (index, shapes) in pages.indexed) {
      if (shapes.isEmpty) continue;
      final line = _Line(story);
      _inline(shapes, line, _plain);
      final host = starts[math.min(index, starts.length - 1)];
      host.content = '${line.out}${host.content}';
      blocks.addAll(line.after);
    }
  }

  // Lines --------------------------------------------------------------------

  void _inline(Iterable<XmlNode> nodes, _Line line, OdtTextLook look) {
    for (final node in nodes) {
      if (node is XmlText) {
        _literal(node.text, line, look);
      } else if (node is XmlCdata) {
        _literal(node.text, line, look);
      } else if (node is XmlElement) {
        _element(node, line, look);
      }
    }
  }

  /// Blanks, tabs and ends of lines in a row are one blank in these files.
  void _literal(String raw, _Line line, OdtTextLook look) {
    var text = raw.replaceAll(RegExp('[ \t\r\n]+'), ' ');
    if (line.blank && text.startsWith(' ')) text = text.substring(1);
    if (text.isEmpty) return;
    line.blank = text.endsWith(' ');
    _text(text, line, look);
  }

  void _element(XmlElement node, _Line line, OdtTextLook look) {
    final name = node.localName;
    if (node.namespaceUri == odtDraw) {
      if (name == 'a') {
        _inline(node.childElements, line, look);
      } else {
        _drawing(node, line, look);
      }
      return;
    }
    if (node.namespaceUri == odtOffice) {
      if (name == 'annotation') _comment(node, line, look);
      if (name == 'annotation-end') {
        final id = _openComments.remove(_of(node, 'name', odtOffice));
        if (id != null) _endComment(id, line);
      }
      return;
    }
    if (node.namespaceUri != odtText) {
      if (name.startsWith('fieldmark')) {
        _formField(node, line, look);
        return;
      }
      // As content controls of LibreOffice are.
      _inline(node.children, line, look);
      return;
    }
    switch (name) {
      case 'span':
        _inline(
          node.children,
          line,
          _styles.text(
            _of(node, 'style-name'),
            look,
            inStyles: line.story.inStyles,
          ),
        );
      case 's':
        final count = int.tryParse(_of(node, 'c') ?? '1') ?? 1;
        line.blank = false;
        _text(' ' * count.clamp(0, 10000), line, look);
      case 'tab':
        line.blank = false;
        _run('<w:tab/>', line, look.own);
      case 'line-break':
        line.blank = false;
        _run('<w:br/>', line, look.own);
      case 'a':
        _link(node, line, look);
      case 'bookmark' ||
          'bookmark-start' ||
          'reference-mark-start' ||
          'reference-mark':
        final mark = _of(node, 'name') ?? '';
        if (_zoteroCode(mark) case final code?) {
          if (name == 'reference-mark-start' && _hasEnd(node, mark)) {
            line.out.write(_fieldStart(' ADDIN ZOTERO_$code '));
          } else {
            leftOut.add('zotero');
          }
          break;
        }
        final reference = name.startsWith('reference');
        final key = reference ? 'reference $mark' : mark;
        // A name is that of one place.
        if (!_marked.add(_bookmark(key))) break;
        final id = _ids++;
        line.out.write(
          wordElement('bookmarkStart', {'id': id, 'name': _bookmark(key)}),
        );
        if (name.endsWith('start')) {
          _openBookmarks[key] = id;
        } else {
          line.out.write(wordElement('bookmarkEnd', {'id': id}));
        }
      case 'bookmark-end' || 'reference-mark-end':
        final mark = _of(node, 'name') ?? '';
        if (_zoteroCode(mark) != null) {
          if (_hasStart(node, mark)) line.out.write(_fieldEnd);
          break;
        }
        final id = _openBookmarks.remove(
          name == 'bookmark-end' ? mark : 'reference $mark',
        );
        if (id != null) line.out.write(wordElement('bookmarkEnd', {'id': id}));
      case 'note':
        _note(node, line, look);
      case 'change' || 'change-start' || 'change-end':
        _change(node, line, look);
      case 'page-number':
        final shown = _of(node, 'select-page') ?? 'current';
        if (shown != 'current') {
          _inline(node.children, line, look);
          break;
        }
        final format = switch (_of(node, 'num-format', odtStyle)) {
          'i' => r' \* roman',
          'I' => r' \* ROMAN',
          'a' => r' \* alphabetic',
          'A' => r' \* ALPHABETIC',
          '1' => r' \* Arabic',
          _ => '',
        };
        _field(' PAGE$format ', node, line, look);
      case 'page-count':
        _field(' NUMPAGES ', node, line, look);
      case 'sequence':
        final kind = (_of(node, 'name') ?? '').replaceAll(
          RegExp(r'[^\p{L}\p{N}_]', unicode: true),
          '_',
        );
        final mark = _of(node, 'ref-name');
        final id = _ids++;
        final marks = mark != null && _marked.add(_bookmark('reference $mark'));
        if (marks) {
          line.out.write(
            wordElement('bookmarkStart', {
              'id': id,
              'name': _bookmark('reference $mark'),
            }),
          );
        }
        _field(' SEQ $kind \\* ARABIC ', node, line, look);
        if (marks) {
          line.out.write(wordElement('bookmarkEnd', {'id': id}));
        }
      case 'bookmark-ref' || 'reference-ref' || 'sequence-ref':
        final mark = _of(node, 'ref-name');
        if (mark == null) {
          _inline(node.children, line, look);
          break;
        }
        final target = _bookmark(
          name == 'bookmark-ref' ? mark : 'reference $mark',
        );
        final page = _of(node, 'reference-format') == 'page';
        _field(' ${page ? 'PAGEREF' : 'REF'} $target \\h ', node, line, look);
      case 'ruby':
        for (final part in node.childElements) {
          if (part.localName == 'ruby-base') {
            _inline(part.children, line, look);
          } else if (part.text.trim().isNotEmpty) {
            leftOut.add('ruby');
          }
        }
      case 'drop-down':
        _inline(node.children.whereType<XmlText>(), line, look);
      case 'soft-page-break' ||
          'hidden-text' ||
          'toc-mark' ||
          'toc-mark-start' ||
          'toc-mark-end' ||
          'user-index-mark' ||
          'user-index-mark-start' ||
          'user-index-mark-end' ||
          'alphabetical-index-mark' ||
          'alphabetical-index-mark-start' ||
          'alphabetical-index-mark-end' ||
          'script' ||
          'number':
        break;
      default:
        // Dates, names and other fields have what they showed last.
        _inline(node.children, line, look);
    }
  }

  void _field(
    String instruction,
    XmlElement node,
    _Line line,
    OdtTextLook look,
  ) {
    final inner = _Line(line.story)..rightToLeft = line.rightToLeft;
    _inline(node.children, inner, look);
    line
      ..blank = false
      ..out.write(
        wordElement('fldSimple', {'instr': instruction}, '${inner.out}'),
      );
  }

  /// The boxes to check in a form. What is filled in elsewhere is its text.
  void _formField(XmlElement node, _Line line, OdtTextLook look) {
    final type = node.attributes
        .where((one) => one.localName == 'type')
        .firstOrNull
        ?.value;
    if (type == null || !type.endsWith('FORMCHECKBOX')) return;
    final checked = node.childElements.any((param) {
      String? said(String name) => param.attributes
          .where((one) => one.localName == name)
          .firstOrNull
          ?.value;
      return said('name') == 'Checkbox_Checked' && said('value') == 'true';
    });
    line.blank = false;
    for (final content in [
      '<w:fldChar w:fldCharType="begin"><w:ffData><w:enabled/>'
          '<w:calcOnExit w:val="0"/><w:checkBox><w:sizeAuto/>'
          '<w:default w:val="${checked ? 1 : 0}"/></w:checkBox></w:ffData>'
          '</w:fldChar>',
      wordText('instrText', ' FORMCHECKBOX '),
      '<w:fldChar w:fldCharType="separate"/>',
      '<w:fldChar w:fldCharType="end"/>',
    ]) {
      _run(content, line, look.own);
    }
  }

  /// One run with [content], as an insertion if it is one.
  void _run(String content, _Line line, WordProperties look) {
    final run = '<w:r>${OdtDocxStyles.runProperties(look)}$content</w:r>';
    final change = _inserted.isEmpty ? null : _changes[_inserted.last];
    line.out.write(
      change == null || line.story.still
          ? run
          : wordElement('ins', change.says(_ids++), run),
    );
  }

  /// Word has other letters, and other sizes, for writing from the right. So
  /// each script gets runs of its own.
  void _text(String text, _Line line, OdtTextLook look) {
    for (final (part, kind) in _scripts(text, line.rightToLeft)) {
      var own = look.own;
      if (kind != null) {
        own = {...own, kind: '<w:$kind/>'};
        final all = look.all;
        void same(String name, String complex, bool Function(String?) test) {
          final value = test(all[complex]);
          if (test(all[name]) != value) {
            own[name == 'font-weight' ? 'b' : 'i'] = wordElement(
              name == 'font-weight' ? 'b' : 'i',
              {if (!value) 'val': '0'},
            );
          }
        }

        same('font-weight', 'font-weight-complex', OdtDocxStyles.isBold);
        same('font-style', 'font-style-complex', OdtDocxStyles.isItalic);
        final size = all['font-size-complex'];
        if (size != null && size != all['font-size']) {
          final points = OdtDocxStyles.points(size);
          if (points != null && points > 0) {
            own['sz'] = wordElement('sz', {'val': (points * 2).round()});
          }
        }
      }
      _run(wordText('t', part), line, own);
    }
  }

  static final _rightToLeft = RegExp(
    r'[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]|'
    r'[\u{10800}-\u{10FFF}]|[\u{1E800}-\u{1EFFF}]',
    unicode: true,
  );
  static final _complex = RegExp(
    r'[\u0900-\u109F\u1780-\u17FF\u1A20-\u1AAF\uA8E0-\uA8FF\uAA60-\uAADF]',
  );
  static final _letter = RegExp(r'[\p{L}\p{M}]', unicode: true);

  /// The parts of [text], with `rtl` or `cs` for those of such scripts.
  static List<(String, String?)> _scripts(String text, bool rightToLeft) {
    if (!rightToLeft &&
        !_rightToLeft.hasMatch(text) &&
        !_complex.hasMatch(text)) {
      return [(text, null)];
    }
    final result = <(String, String?)>[];
    final part = StringBuffer(), neutral = StringBuffer();
    String? kind = rightToLeft ? 'rtl' : null;
    for (final rune in text.runes) {
      final letter = String.fromCharCode(rune);
      final own = _rightToLeft.hasMatch(letter)
          ? 'rtl'
          : _complex.hasMatch(letter)
          ? 'cs'
          : _letter.hasMatch(letter)
          ? ''
          : null;
      if (own == null) {
        neutral.write(letter);
        continue;
      }
      final next = own.isEmpty ? null : own;
      if (next != kind) {
        // What is between two scripts goes with the direction of the line.
        final before = (kind == 'rtl') == rightToLeft;
        if (before) part.write(neutral);
        if (part.isNotEmpty) result.add(('$part', kind));
        part.clear();
        if (!before) part.write(neutral);
        kind = next;
      } else {
        part.write(neutral);
      }
      neutral.clear();
      part.write(letter);
    }
    part.write(neutral);
    if (part.isNotEmpty) result.add(('$part', kind));
    return result;
  }

  void _link(XmlElement node, _Line line, OdtTextLook look) {
    final target = _of(node, 'href', _xlink)?.trim() ?? '';
    final style =
        _of(node, 'style-name') ??
        (_styles.find('text/Internet_20_link') == null
            ? null
            : 'Internet_20_link');
    final inner = _Line(line.story)
      ..rightToLeft = line.rightToLeft
      ..blank = line.blank;
    _inline(
      node.children,
      inner,
      _styles.text(style, look, inStyles: line.story.inStyles),
    );
    line
      ..blank = inner.blank
      ..after.addAll(inner.after);
    if (target.isEmpty || inner.out.isEmpty) {
      line.out.write(inner.out);
      return;
    }
    final Map<String, Object?> says;
    if (target.startsWith('#')) {
      var mark = target.substring(1);
      try {
        mark = Uri.decodeComponent(mark);
      } on ArgumentError {
        // It is a name as it stands.
      }
      final bar = mark.lastIndexOf('|');
      says = {'anchor': _bookmark(bar < 0 ? mark : mark.substring(0, bar))};
    } else {
      final link = _package
          .relationshipsFor(line.story.owner)
          .add(
            type: RelationshipTypes.hyperlink,
            target: target,
            targetMode: RelationshipTargetMode.external,
          );
      says = {'r:id': link.id};
    }
    line.out.write(wordElement('hyperlink', says, '${inner.out}'));
  }

  /// The name that Word can have for the bookmark [name].
  String _bookmark(String name) => _bookmarks.putIfAbsent(name, () {
    var result = name.replaceAll(RegExp(r'[^\p{L}\p{N}_]', unicode: true), '_');
    if (!RegExp(r'^[\p{L}_]', unicode: true).hasMatch(result)) {
      result = '_$result';
    }
    if (result.length > 36) result = result.substring(0, 36);
    final used = {for (final one in _bookmarks.values) one.toLowerCase()};
    var free = result;
    for (var n = 2; used.contains(free.toLowerCase()); n++) {
      free = '$result$n';
    }
    return free;
  });

  /// The code of a field of Zotero in the [name] of a mark, without `ZOTERO_`
  /// and the letters at its end that only tell it from others.
  static String? _zoteroCode(String name) {
    final match = RegExp(
      r'^ZOTERO_((?:ITEM|BIBL)\s.*?)(?:\s+RND[0-9A-Za-z]+)?\s*$',
      dotAll: true,
    ).firstMatch(name);
    return match?[1];
  }

  static bool _hasEnd(XmlElement node, String mark) =>
      _other(node, 'reference-mark-end', mark, 1);
  static bool _hasStart(XmlElement node, String mark) =>
      _other(node, 'reference-mark-start', mark, -1);

  /// Whether the other end of [mark] is in the same paragraph.
  static bool _other(XmlElement node, String name, String mark, int step) {
    XmlElement? owner = node.parent;
    while (owner != null && owner.localName != 'p' && owner.localName != 'h') {
      owner = owner.parent;
    }
    if (owner == null) return false;
    final marks = <XmlElement>[];
    void visit(XmlElement parent) {
      for (final child in parent.childElements) {
        if (child.localName.startsWith('reference-mark-')) marks.add(child);
        visit(child);
      }
    }

    visit(owner);
    final at = marks.indexWhere((one) => identical(one, node));
    final others = step > 0 ? marks.skip(at + 1) : marks.take(at);
    return others.any(
      (one) => one.localName == name && _of(one, 'name') == mark,
    );
  }

  void _note(XmlElement node, _Line line, OdtTextLook look) {
    final body = node.firstChild('note-body', namespaceUri: odtText);
    if (line.story.still) {
      leftOut.add('notes');
      return;
    }
    final end = _of(node, 'note-class') == 'endnote';
    final kind = end ? 'endnote' : 'footnote';
    final citation = node.firstChild('note-citation', namespaceUri: odtText);
    final label = citation == null ? null : _of(citation, 'label');
    final notes = end ? _endnotes : _footnotes;
    final id = notes.length + 1;
    notes.add('');
    final story = _Story(
      '/word/${kind}s.xml',
      inStyles: line.story.inStyles,
      still: true,
    );
    final blocks = _blocks(body?.childElements ?? const [], story);
    const raised = '<w:rPr><w:vertAlign w:val="superscript"/></w:rPr>';
    final mark = label == null
        ? '<w:r>$raised<w:${kind}Ref/></w:r>'
        : '<w:r>$raised${wordText('t', label)}</w:r>';
    final begin = '$mark<w:r><w:t xml:space="preserve"> </w:t></w:r>';
    if (blocks.firstOrNull case final _Paragraph first) {
      first.content = '$begin${first.content}';
    } else {
      blocks.insert(0, _Paragraph({}, begin));
    }
    notes[id - 1] = wordElement(kind, {'id': id}, _written(blocks));
    _run(
      '${wordElement('${kind}Reference', {if (label != null) 'customMarkFollows': 1, 'id': id})}${label == null ? '' : wordText('t', label)}',
      line,
      {...look.own, 'vertAlign': '<w:vertAlign w:val="superscript"/>'},
    );
    line.blank = false;
  }

  void _comment(XmlElement node, _Line line, OdtTextLook look) {
    if (line.story.still) {
      leftOut.add('comments');
      return;
    }
    final id = _comments.length;
    _comments.add('');
    final author = node.firstChild('creator', namespaceUri: _dc)?.text;
    final date = node.firstChild('date', namespaceUri: _dc)?.text;
    final initials = node.childElements
        .where((one) => one.localName.endsWith('initials'))
        .firstOrNull
        ?.text;
    final blocks = _blocks(
      node.childElements.where((one) => one.namespaceUri == odtText),
      _Story('/word/comments.xml', inStyles: line.story.inStyles, still: true),
    );
    _comments[id] = wordElement('comment', {
      'id': id,
      'author': author ?? '',
      'date': date == null ? null : _date(date),
      'initials': initials,
    }, _written(blocks));
    final name = _of(node, 'name', odtOffice);
    line.out.write(wordElement('commentRangeStart', {'id': id}));
    if (name != null && _commentEnds.contains(name)) {
      _openComments[name] = id;
    } else {
      _endComment(id, line);
    }
  }

  void _endComment(int id, _Line line) => line.out
    ..write(wordElement('commentRangeEnd', {'id': id}))
    ..write('<w:r>${wordElement('commentReference', {'id': id})}</w:r>');

  late final _commentEnds = () {
    final result = <String>{};
    void visit(XmlElement parent) {
      for (final child in parent.childElements) {
        if (_is(child, odtOffice, 'annotation-end')) {
          result.add(_of(child, 'name', odtOffice) ?? '');
        }
        visit(child);
      }
    }

    visit(_content);
    return result;
  }();

  // Changes ------------------------------------------------------------------

  void _readChanges(XmlElement body) {
    final tracked = body.firstChild('tracked-changes', namespaceUri: odtText);
    if (tracked == null) return;
    _tracks = _of(tracked, 'track-changes') != 'false';
    for (final region in tracked.childElements) {
      final id = _of(region, 'id');
      final change = region.childElements.firstOrNull;
      if (id == null || change == null) continue;
      final info = change.firstChild('change-info', namespaceUri: odtOffice);
      _changes[id] = _Change(
        change.localName,
        info?.firstChild('creator', namespaceUri: _dc)?.text ?? '',
        info?.firstChild('date', namespaceUri: _dc)?.text,
        change,
      );
    }
  }

  void _change(XmlElement node, _Line line, OdtTextLook look) {
    final id = _of(node, 'change-id');
    final change = _changes[id];
    if (id == null || change == null) return;
    switch (node.localName) {
      case 'change-start' when change.kind == 'insertion':
        _inserted.add(id);
      case 'change-end':
        _inserted.remove(id);
      case 'change' when change.kind == 'deletion':
        if (line.story.still) return;
        // What was deleted is here. Ends of paragraphs are ends of lines, so
        // that the text stays whole if the deletion is accepted.
        final inner = _Line(
          _Story(line.story.owner, inStyles: false, still: true),
        );
        final paragraphs = <XmlElement>[];
        void visit(XmlElement parent) {
          for (final child in parent.childElements) {
            if (_is(child, odtText, 'p') || _is(child, odtText, 'h')) {
              paragraphs.add(child);
            } else if (child.localName != 'change-info') {
              visit(child);
            }
          }
        }

        visit(change.node);
        for (final (index, paragraph) in paragraphs.indexed) {
          if (index > 0) _run('<w:br/>', inner, const {});
          inner.blank = false;
          _inline(
            paragraph.children,
            inner,
            index == 0
                ? look
                : _styles.paragraph(_of(paragraph, 'style-name')).text,
          );
        }
        final text = '${inner.out}'
            .replaceAll('<w:t ', '<w:delText ')
            .replaceAll('</w:t>', '</w:delText>');
        // Only runs can be deleted in Word.
        final runs = RegExp(
          r'<w:r>.*?</w:r>',
          dotAll: true,
        ).allMatches(text).map((match) => match[0]!).join();
        if (runs.isNotEmpty) {
          line.out.write(wordElement('del', change.says(_ids++), runs));
        }
    }
  }

  static String? _date(String value) {
    final match = RegExp(
      r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}',
    ).firstMatch(value);
    return match == null ? null : '${match[0]}Z';
  }

  // Drawings -----------------------------------------------------------------

  final _drawers = <bool, OdtReaderShapes>{};

  OdtReaderShapes _shapesFor(_Story story) => _drawers.putIfAbsent(
    story.inStyles,
    () => OdtReaderShapes.of(
      _styles.drawingStyles(inStyles: story.inStyles),
      _styles.fonts,
      [?_styleRoot, _content],
      _zip,
      () => _package,
    ),
  )..owner = story.owner;

  void _drawing(XmlElement node, _Line line, OdtTextLook look) {
    final story = line.story;
    _measure(node, story);
    String? written;
    if (node.localName == 'frame') {
      final box = node.firstChild('text-box', namespaceUri: odtDraw);
      if (box == null) {
        written = _picture(node, story);
        if (written == null) {
          leftOut.add('objects');
          return;
        }
      } else if (story.boxed) {
        // Word has no boxes in boxes. The text comes after the paragraph.
        line.after.addAll(_blocks(box.childElements, story.inside()));
        return;
      }
    } else if (!OdtReaderShapes.isShape(node)) {
      if (node.localName == 'control') leftOut.add('forms');
      return;
    }
    if (written == null && story.boxed) {
      line.after.addAll(_blocks(_textsIn(node), story));
      return;
    }
    try {
      written ??= _shapesFor(story).drawing(
        node,
        id: ++_ids,
        textOf: (shape) {
          final box = shape.localName == 'frame'
              ? shape.firstChild('text-box', namespaceUri: odtDraw)
              : shape;
          final texts = [
            for (final child in box?.childElements ?? const <XmlElement>[])
              if (child.namespaceUri == odtText ||
                  child.namespaceUri == odtTable)
                child,
          ];
          if (texts.isEmpty) return null;
          final blocks = _blocks(texts, story.inside());
          return (w) => w.writeRaw(_written(blocks));
        },
      );
    } on UnsupportedError {
      written = null;
    } on FormatException {
      written = null;
    }
    if (written == null) {
      leftOut.add('shapes');
      line.after.addAll(_blocks(_textsIn(node), story));
      return;
    }
    line.blank = false;
    _run(written, line, const {});
  }

  static List<XmlElement> _textsIn(XmlElement node) => [
    for (final child in node.childElements)
      if (child.namespaceUri == odtText &&
          const {'p', 'h', 'list'}.contains(child.localName))
        child
      else if (child.namespaceUri == odtDraw)
        ..._textsIn(child),
  ];

  /// Gives a frame the size in points that it has only as a part, or at least.
  void _measure(XmlElement node, _Story story) {
    if (node.localName != 'frame') return;
    final box = node.firstChild('text-box', namespaceUri: odtDraw);
    void need(String name, double? Function() find) {
      final own = OdtDocxStyles.points(_of(node, name, odtSvg));
      if (own != null && own > 0) return;
      final size = find();
      node.setAttribute(name, '${size ?? 72}pt', prefix: 'svg');
      if (_of(node, name, odtSvg) == null) {
        node.attributes.add(
          XmlAttribute(
            localName: name,
            prefix: 'svg',
            namespaceUri: odtSvg,
            value: '${size ?? 72}pt',
          ),
        );
      }
    }

    double? least(String name) => box == null
        ? null
        : OdtDocxStyles.points(box.getAttribute('min-$name'));
    double? part(String name, double of) =>
        switch (OdtDocxStyles.percent(_of(node, 'rel-$name', odtStyle))) {
          final part? when part > 0 => part * of,
          _ => null,
        };
    need('width', () => part('width', story.width) ?? least('width'));
    need('height', () => least('height') ?? part('height', 600));
  }

  /// The picture, the chart or what an object looks like.
  String? _picture(XmlElement frame, _Story story) {
    final shapes = _shapesFor(story);
    OfficeVisual? visual;
    final object = frame.firstChild('object', namespaceUri: odtDraw);
    if (object != null) visual = _chart(object);
    if (visual == null) {
      for (final image in frame.childrenNamed('image', namespaceUri: odtDraw)) {
        final bytes = _imageOf(image);
        if (bytes == null || OfficeMedia.of(bytes) == null) continue;
        visual = OfficeVisual(
          kind: OfficeVisualKind.picture,
          imageBytes: bytes,
        );
        break;
      }
    }
    if (visual == null) return null;
    final box = OdtReaderShapes.boxOf(frame);
    final adjust = shapes.place(frame);
    final degrees = box.degrees;
    final fromLine = adjust.verticalReference == PictureVerticalReference.line;
    visual
      ..width = box.width
      ..height = box.height
      ..offsetX = box.x
      ..offsetY = fromLine ? -box.y : box.y
      ..title = _of(frame, 'name', odtDraw) ?? ''
      ..picture = adjust;
    String said(String name) =>
        frame.firstChild(name, namespaceUri: odtSvg)?.text.trim() ?? '';
    adjust
      ..altTitle = said('title')
      ..altDescription = said('desc')
      ..rotationDeg = degrees;
    final mirror = shapes.property(frame, 'mirror') ?? '';
    adjust
      ..flipH = mirror.contains('horizontal')
      ..flipV = mirror.contains('vertical');
    final opacity = OdtDocxStyles.percent(
      shapes.property(frame, 'image-opacity'),
    );
    if (opacity != null) adjust.transparency = (1 - opacity).clamp(0, 1);
    _crop(visual, shapes.property(frame, 'clip'));
    final ids = WordDrawingIo.syncVisuals(
      [visual],
      _package,
      partUri: story.owner,
    );
    final w = XmlWriter();
    WordDrawingIo.writeInlineDrawing(
      w,
      relationshipId: ids[visual]!,
      visual: visual,
      docPrId: ++_ids,
    );
    return w.toXml();
  }

  /// `rect(1cm, 0cm, 0cm, 2cm)`: what is cut off at the top, on the right, at
  /// the bottom and on the left, in the size that the picture has itself.
  static void _crop(OfficeVisual visual, String? clip) {
    final inner = RegExp(r'^rect\(([^()]*)\)$').firstMatch(clip ?? '')?[1];
    final bytes = visual.imageBytes;
    if (inner == null || bytes == null) return;
    final cuts = [
      for (final part in inner.trim().split(RegExp(r'[\s,]+')))
        OdtDocxStyles.points(part) ?? 0,
    ];
    final size = ImageFit.readSize(bytes);
    if (cuts.length != 4 || size == null) return;
    // LibreOffice has 96 pixels in an inch if the picture says nothing else.
    final width = size.widthPx * .75, height = size.heightPx * .75;
    if (width <= 0 || height <= 0) return;
    double part(double cut, double of) => (cut / of).clamp(0, .99).toDouble();
    visual.picture
      ..cropTop = part(cuts[0], height)
      ..cropRight = part(cuts[1], width)
      ..cropBottom = part(cuts[2], height)
      ..cropLeft = part(cuts[3], width);
  }

  OfficeVisual? _chart(XmlElement object) {
    final path = _path(_of(object, 'href', _xlink));
    final part = '$path/content.xml';
    if (path == null || !_zip.contains(part)) return null;
    final root = XmlDocument.parse(
      utf8.decode(
        _zip.read(part, maxBytes: 24 * 1024 * 1024),
        allowMalformed: true,
      ),
    ).root;
    if (root == null || !OdsCharts.isChart(root)) return null;
    final chart = OdsCharts.readAlone(root);
    if (chart == null) return null;
    final visual = NativeCharts.fromXml(
      chart.xml,
      name: chart.title,
      width: 100,
      height: 100,
    );
    if (!visual.isChart) return null;
    if (!chart.framed) visual.chart.ground = 'FFFFFF';
    return visual;
  }

  Uint8List? _imageOf(XmlElement image) {
    final inside = image.firstChild('binary-data', namespaceUri: odtOffice);
    if (inside != null) {
      try {
        return base64.decode(inside.text.replaceAll(RegExp(r'\s+'), ''));
      } on FormatException {
        return null;
      }
    }
    final path = _path(_of(image, 'href', _xlink));
    return path == null || !_zip.contains(path)
        ? null
        : _zip.read(path, maxBytes: 64 * 1024 * 1024);
  }

  static String? _path(String? href) {
    final path = (href ?? '').replaceFirst(RegExp(r'^\./'), '').trim();
    return path.isEmpty ||
            path.contains('..') ||
            path.contains('://') ||
            path.startsWith('/')
        ? null
        : path.replaceFirst(RegExp(r'/$'), '');
  }

  /// [blocks] as they stand in a cell, a note, a header or a shape, which end
  /// with a paragraph.
  static String _written(List<_Block> blocks) {
    final out = StringBuffer();
    _Block? last;
    for (final block in blocks) {
      if (block is _Columns) continue;
      if (block is _Table && last is _Table) out.write(_small());
      out.write(block.xml);
      last = block;
    }
    if (last is! _Paragraph) out.write(last == null ? '<w:p/>' : _small());
    return '$out';
  }

  /// A paragraph that Word needs after a table, as low as can be.
  static String _small([String section = '']) =>
      '<w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="20" '
      'w:lineRule="exact"/><w:rPr><w:sz w:val="2"/></w:rPr>$section</w:pPr>'
      '</w:p>';
}

/// Where text is: the part of the Word file, and what can be there.
final class _Story {
  const _Story(
    this.owner, {
    required this.inStyles,
    this.body = false,
    this.still = false,
    this.boxed = false,
    this.nested = false,
    this.cell = false,
    this.ground,
    this.width = 468,
  });

  final String owner;

  /// Whether its styles are those of `styles.xml`.
  final bool inStyles;

  /// Whether it is the text of the document itself.
  final bool body;

  /// Whether there are no notes, comments and changes in it.
  final bool still;

  /// Whether it is in a shape, or in a table.
  final bool boxed, nested;

  /// Whether it is in a cell. Tables in there become paragraphs, which have
  /// the [ground] of their cells, as `w:shd`.
  final bool cell;
  final String? ground;

  /// How wide it is, in points, as far as known.
  final double width;

  _Story inside() => _Story(
    owner,
    inStyles: inStyles,
    still: true,
    boxed: true,
    nested: true,
    width: width,
  );

  _Story inTable(double width, {String? ground}) => _Story(
    owner,
    inStyles: inStyles,
    body: body,
    still: still,
    boxed: boxed,
    nested: true,
    cell: true,
    ground: cell ? ground ?? this.ground : null,
    width: width,
  );
}

/// The line that is being written.
final class _Line {
  _Line(this.story);

  final _Story story;
  final out = StringBuffer();
  final after = <_Block>[];
  var blank = true;
  var rightToLeft = false;
}

final class _Change {
  _Change(this.kind, this.author, this.date, this.node);

  final String kind, author;
  final String? date;
  final XmlElement node;

  Map<String, Object?> says(int id) => {
    'id': id,
    'author': author,
    'date': date == null ? null : OdtToDocx._date(date!),
  };
}

sealed class _Block {
  String? master;
  int? firstPage;
  String get xml;
}

final class _Paragraph extends _Block {
  _Paragraph(this.properties, this.content);

  final WordProperties properties;
  String content;

  @override
  String get xml =>
      '<w:p>${OdtDocxStyles.paragraphProperties(properties)}$content</w:p>';
}

final class _Table extends _Block {
  _Table(this.xml);

  @override
  final String xml;
}

/// From here on, the text has [columns], or those of the page again.
final class _Columns extends _Block {
  _Columns(this.columns);

  final String? columns;

  @override
  String get xml => '';
}
