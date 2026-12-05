part of 'sheet_serial.dart';

const _sheetMetadataRelationship =
    'http://schemas.openxmlformats.org/'
    'officeDocument/2006/relationships/sheetMetadata';
const _sheetMetadataContentType =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheetMetadata+xml';
const _dynamicArrayNamespace =
    'http://schemas.microsoft.com/office/spreadsheetml/2017/dynamicarray';
const _dynamicArrayMetadata = 'XLDAPR';

PackagePart? _sheetMetadataPart(
  OpcPackage package,
  RelationshipCollection rels,
) {
  final rel = rels.firstByType(_sheetMetadataRelationship);
  if (rel == null || rel.targetMode != RelationshipTargetMode.internal) {
    return null;
  }
  final part = package.getPart(rels.resolve(rel));
  return part?.contentType == _sheetMetadataContentType ? part : null;
}

Set<int> _readDynamicMetadata(PackagePart part) {
  try {
    return _dynamicMetadataIndexes(
      XmlDocument.parse(part.readText()).root,
    ).toSet();
  } on FormatException {
    return const {};
  }
}

final _intrinsicDynamicFormula = RegExp(
  r'^=?\s*(?:\(\s*)*(?:_xlfn\.)?(?:_xlws\.)?'
  r'(?:FILTER|SEQUENCE|SORT|TEXTSPLIT|UNIQUE)\s*\(',
  caseSensitive: false,
);

SmlRange? _dynamicRange(SmlCell cell) {
  final formula = cell.formula;
  if (formula == null || formula.isEmpty) return null;
  if (cell.spillRange case final range?) return range;
  if (_intrinsicDynamicFormula.hasMatch(formula) ||
      (cell.type == SmlCellType.error && cell.value == '#SPILL!')) {
    return SmlRange(cell.ref, cell.ref);
  }
  return null;
}

Iterable<int> _dynamicMetadataIndexes(XmlElement? root) sync* {
  final types = root
      ?.firstChild('metadataTypes')
      ?.childrenNamed('metadataType');
  final futures = _dynamicMetadataRecords(root);
  final cells = root?.firstChild('cellMetadata')?.childrenNamed('bk');
  if (types == null || futures.isEmpty || cells == null) return;
  for (final (index, record) in cells.indexed) {
    for (final entry in record.childrenNamed('rc')) {
      final type = int.tryParse(entry.getAttribute('t') ?? '');
      final value = int.tryParse(entry.getAttribute('v') ?? '');
      if (type != null &&
          type > 0 &&
          type <= types.length &&
          types[type - 1].getAttribute('name') == _dynamicArrayMetadata &&
          value != null &&
          futures.contains(value)) {
        yield index + 1;
        break;
      }
    }
  }
}

Set<int> _dynamicMetadataRecords(XmlElement? root) => {
  for (final future in root?.childrenNamed('futureMetadata') ?? <XmlElement>[])
    if (future.getAttribute('name') == _dynamicArrayMetadata)
      for (final (index, record) in future.childrenNamed('bk').indexed)
        if (record
                .firstChild('extLst')
                ?.childrenNamed('ext')
                .any(
                  (element) => SheetDeserializer._readBoolean(
                    element
                        .firstChild(
                          'dynamicArrayProperties',
                          namespaceUri: _dynamicArrayNamespace,
                        )
                        ?.getAttribute('fDynamic'),
                  ),
                ) ==
            true)
          index,
};

int _ensureDynamicMetadata(OpcPackage package, RelationshipCollection rels) {
  final source = _sheetMetadataPart(package, rels);
  final doc = source == null
      ? XmlDocument.parse('<metadata xmlns="${OfficeNamespaces.x}"/>')
      : XmlDocument.parse(source.readText());
  final root = doc.root!;
  final existing = _dynamicMetadataIndexes(root).firstOrNull;
  if (existing != null) return existing;

  XmlElement element(String name, [Map<String, String> attributes = const {}]) {
    final node = XmlElement(
      localName: name,
      prefix: root.prefix,
      namespaceUri: OfficeNamespaces.x,
    );
    attributes.forEach(node.setAttribute);
    return node;
  }

  XmlElement block(String name, Set<String> following, {String? metadataName}) {
    final old = root
        .childrenNamed(name)
        .where(
          (node) =>
              metadataName == null || node.getAttribute('name') == metadataName,
        )
        .firstOrNull;
    if (old != null) return old;
    final node = element(name, {'name': ?metadataName});
    final before = root.children.indexWhere(
      (child) => child is XmlElement && following.contains(child.localName),
    );
    root.children.insert(before < 0 ? root.children.length : before, node);
    return node;
  }

  final types = block('metadataTypes', {
    'futureMetadata',
    'cellMetadata',
    'valueMetadata',
    'extLst',
  });
  var typeIndex = types
      .childrenNamed('metadataType')
      .indexWhere((node) => node.getAttribute('name') == _dynamicArrayMetadata);
  if (typeIndex < 0) {
    typeIndex = types.childrenNamed('metadataType').length;
    types.addChild(
      element('metadataType', {
        'name': _dynamicArrayMetadata,
        'minSupportedVersion': '120000',
        for (final attribute in [
          'copy',
          'pasteAll',
          'pasteValues',
          'merge',
          'splitFirst',
          'rowColShift',
          'clearFormats',
          'clearComments',
          'assign',
          'coerce',
          'cellMeta',
        ])
          attribute: '1',
      }),
    );
    types.setAttribute('count', '${typeIndex + 1}');
  }

  final future = block('futureMetadata', {
    'cellMetadata',
    'valueMetadata',
    'extLst',
  }, metadataName: _dynamicArrayMetadata);
  var futureIndex = _dynamicMetadataRecords(root).firstOrNull;
  if (futureIndex == null) {
    futureIndex = future.childrenNamed('bk').length;
    final extension = element('ext', {
      'uri': '{bdbb8cdc-fa1e-496e-a857-3c3f30c029c3}',
    });
    extension.addChild(
      XmlElement(localName: 'dynamicArrayProperties', prefix: 'xda')
        ..setAttribute('xmlns:xda', _dynamicArrayNamespace)
        ..setAttribute('fDynamic', '1')
        ..setAttribute('fCollapsed', '0'),
    );
    future.addChild(
      element('bk')..addChild(element('extLst')..addChild(extension)),
    );
    future.setAttribute('count', '${futureIndex + 1}');
  }

  final cells = block('cellMetadata', {'valueMetadata', 'extLst'});
  cells.addChild(
    element('bk')
      ..addChild(element('rc', {'t': '${typeIndex + 1}', 'v': '$futureIndex'})),
  );
  final index = cells.childrenNamed('bk').length;
  cells.setAttribute('count', '$index');
  final xml = doc.toXmlString();
  if (source == null) {
    var uri = '/xl/metadata.xml';
    for (var index = 2; package.getPart(uri) != null; index++) {
      uri = '/xl/metadata$index.xml';
    }
    package.createPart(uri, _sheetMetadataContentType, utf8.encode(xml));
    rels.add(
      type: _sheetMetadataRelationship,
      target: OpcUris.relativize('/xl/workbook.xml', uri),
    );
  } else {
    source.writeText(xml);
  }
  return index;
}

/// XLSX stores future function names and spill references with Excel prefixes.
String _storedFutureFormula(String formula) {
  const functions = {
    'FILTER': '_xlfn._xlws.',
    'SORT': '_xlfn._xlws.',
    'LET': '_xlfn.',
    'SEQUENCE': '_xlfn.',
    'TEXTAFTER': '_xlfn.',
    'TEXTBEFORE': '_xlfn.',
    'TEXTJOIN': '_xlfn.',
    'TEXTSPLIT': '_xlfn.',
    'UNIQUE': '_xlfn.',
    'XLOOKUP': '_xlfn.',
    'XMATCH': '_xlfn.',
  };
  final tokens = FormulaLexer(formula).tokenize();
  final result = StringBuffer();
  var start = formula.startsWith('=') ? 1 : 0;
  for (var i = 0; i < tokens.length - 1; i++) {
    final token = tokens[i];
    final next = tokens[i + 1];
    if (next.kind == FormulaTokenKind.lparen &&
        token.kind == FormulaTokenKind.name) {
      final prefix = functions[token.lexeme.toUpperCase()];
      if (prefix == null) continue;
      result.write(formula.substring(start, token.start));
      result.write(prefix);
      start = token.start;
    } else if (token.kind == FormulaTokenKind.cell &&
        next.kind == FormulaTokenKind.op &&
        next.lexeme == '#') {
      result.write(formula.substring(start, token.start));
      result.write(
        '_xlfn.ANCHORARRAY(${formula.substring(token.start, token.end)})',
      );
      start = next.end;
      i++;
    }
  }
  result.write(formula.substring(start));
  return result.toString();
}
