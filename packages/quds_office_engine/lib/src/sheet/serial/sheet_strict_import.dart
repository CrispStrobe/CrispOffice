part of 'sheet_serial.dart';

const _strictBase = OfficeNamespaces.strictBase;
const _strictRelationships = '$_strictBase/officeDocument/relationships';
const _strictSpreadsheet = '$_strictBase/spreadsheetml/main';
const _sheetNamespaces = {
  _strictSpreadsheet: OfficeNamespaces.x,
  _strictRelationships: OfficeNamespaces.r,
  '$_strictBase/drawingml/main': OfficeNamespaces.a,
  '$_strictBase/drawingml/chart': OfficeNamespaces.c,
  '$_strictBase/drawingml/spreadsheetDrawing': OfficeNamespaces.xdr,
  '$_strictBase/officeDocument/extendedProperties':
      'http://schemas.openxmlformats.org/officeDocument/2006/extended-properties',
  '$_strictBase/officeDocument/customProperties':
      'http://schemas.openxmlformats.org/officeDocument/2006/custom-properties',
  '$_strictBase/officeDocument/docPropsVTypes':
      'http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes',
};

// The sheet writer emits Transitional Open XML. Convert the source package
// before import so preserved parts and newly written parts agree on namespaces
// and relationship types. Keep IDs, targets, extensions and payloads intact.
bool _convertStrictSpreadsheet(
  OpcPackage package,
  PackagePart workbook,
  String workbookXml,
) {
  if (!workbookXml.contains(_strictBase)) return false;
  final probe = XmlPullReader(workbookXml);
  while (probe.next()) {
    if (probe.eventType != XmlEventType.startElement) continue;
    if (probe.localName != 'workbook' ||
        probe.namespaceUri != _strictSpreadsheet) {
      return false;
    }
    break;
  }
  if (probe.eventType != XmlEventType.startElement) return false;

  void convertLinks(RelationshipCollection relationships) {
    for (final link in relationships.items) {
      if (!link.type.startsWith('$_strictRelationships/')) continue;
      relationships.removeById(link.id);
      relationships.add(
        id: link.id,
        type:
            OfficeNamespaces.r +
            link.type.substring(_strictRelationships.length),
        target: link.target,
        targetMode: link.targetMode,
      );
    }
  }

  convertLinks(package.packageRelationships);
  for (final part in package.parts) {
    convertLinks(package.relationshipsFor(part.uri));
    if (!part.contentType.endsWith('+xml') && !part.uri.endsWith('.xml')) {
      continue;
    }
    final loaded = package.getPart(part.uri)!;
    final xml = part == workbook ? workbookXml : loaded.readText();
    if (!xml.contains(_strictBase)) continue;
    final converted = _convertSheetNamespaces(xml);
    if (converted != xml) loaded.writeText(converted);
  }
  // Strict's dateCompatibility attribute is not in Transitional workbookPr.
  final document = XmlDocument.parse(workbook.readText());
  final properties = document.root?.firstChild(
    'workbookPr',
    namespaceUri: OfficeNamespaces.x,
  );
  if (properties?.getAttribute('dateCompatibility', namespaceUri: '') != null) {
    properties!.removeAttribute('dateCompatibility', namespaceUri: '');
    workbook.writeText(document.toXmlString());
  }
  return true;
}

String _convertSheetNamespaces(String xml) {
  final reader = XmlPullReader(xml);
  final rewritten = StringBuffer();
  var from = 0;
  while (reader.next()) {
    if (reader.eventType != XmlEventType.startElement) continue;
    for (var index = 0; index < reader.attributeCount; index++) {
      if (reader.attributeQualifiedName(index) != 'xmlns' &&
          reader.attributePrefix(index) != 'xmlns') {
        continue;
      }
      final replacement = _sheetNamespaces[reader.attributeValue(index)];
      if (replacement == null) continue;
      final range = reader.attributeValueRange(index);
      rewritten
        ..write(xml.substring(from, range.start))
        ..write(replacement);
      from = range.end;
    }
  }
  if (from == 0) return xml;
  rewritten.write(xml.substring(from));
  return rewritten.toString();
}

final _isoDate = RegExp(
  r'^(\d{4}-\d{2}-\d{2})(T\d{2}:\d{2}:\d{2}(?:\.\d+)?)?(Z|[+-]\d{2}:\d{2})?$',
);

double? _isoDateSerial(String value, bool uses1904Dates) {
  final fields = _isoDate.firstMatch(value.trim());
  if (fields == null) return null;
  final day = fields[1]!;
  final clock = fields[2] ?? 'T00:00:00';
  final zone = fields[3] ?? 'Z';
  final utc = DateTime.tryParse('$day$clock$zone');
  if (utc == null) return null;
  final epoch = uses1904Dates ? DateTime.utc(1904) : DateTime.utc(1899, 12, 31);
  final distance = utc.difference(epoch);
  final days = distance.inDays;
  final fraction =
      (distance.inMicroseconds % Duration.microsecondsPerDay) /
      Duration.microsecondsPerDay;
  final serial = distance.isNegative && fraction != 0
      ? days - 1 + fraction
      : days + fraction;
  return !uses1904Dates && serial >= 60 ? serial + 1 : serial;
}
