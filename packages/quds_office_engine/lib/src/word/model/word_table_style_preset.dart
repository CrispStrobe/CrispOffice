import '../../xml/namespaces.dart';
import '../../xml/xml_node.dart';
import '../../xml/xml_writer.dart';

/// An existing named table style and its effective shading and band sizes.
typedef WordDocumentTableStyle = ({
  String id,
  String label,
  Map<String, String?> fills,
  int? rowBandSize,
  int? columnBandSize,
  int? cellSpacingTwips,
});

/// Built-in shading styles shared by the Writer gallery and DOCX export.
enum WordTableStylePreset {
  plain('CrispOfficePlain', 'Plain', null, null),
  slate('CrispOfficeSlate', 'Slate', 'CAD5E0', 'F1F4F7'),
  ocean('CrispOfficeOcean', 'Ocean', 'BCDDF1', 'ECF6FC'),
  meadow('CrispOfficeMeadow', 'Meadow', 'CAE3CC', 'EDF7EE'),
  sand('CrispOfficeSand', 'Sand', 'F0D8B2', 'FBF4E7');

  const WordTableStylePreset(this.id, this.label, this.heading, this.band);

  final String id;
  final String label;
  final String? heading;
  final String? band;

  Map<String, String?> get fills => Map.unmodifiable({
    if (heading != null) 'firstRow': heading,
    if (band != null) 'band1Horz': band,
    if (band != null) 'band1Vert': band,
  });

  /// A native table style definition with its own namespace binding.
  XmlElement definition() {
    final w = XmlWriter();
    w.writeStartElement('style', prefix: 'w');
    w.writeNamespace('w', OfficeNamespaces.w);
    w.writeAttribute('w:type', 'table');
    w.writeAttribute('w:customStyle', '1');
    w.writeAttribute('w:styleId', id);
    w.writeEmptyElement(
      'name',
      prefix: 'w',
      attributes: {'w:val': 'CrispOffice $label'},
    );
    for (final entry in fills.entries) {
      w.writeStartElement('tblStylePr', prefix: 'w');
      w.writeAttribute('w:type', entry.key);
      w.writeStartElement('tcPr', prefix: 'w');
      w.writeEmptyElement(
        'shd',
        prefix: 'w',
        attributes: {
          'w:val': 'clear',
          'w:color': 'auto',
          'w:fill': entry.value!,
        },
      );
      w.writeEndElement();
      w.writeEndElement();
    }
    w.writeEndElement();
    return XmlDocument.parse(w.toXml()).root!;
  }

  bool matches(XmlElement source) =>
      XmlDocument(root: source.copy()).toXmlString(declaration: false) ==
      XmlDocument(root: definition()).toXmlString(declaration: false);
}
