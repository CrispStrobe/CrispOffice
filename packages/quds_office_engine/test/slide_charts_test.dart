import 'package:quds_office_engine/quds_office_engine.dart';
import 'package:test/test.dart';

String _series(int index, String name, List<num> values) =>
    '<c:ser><c:idx val="$index"/><c:order val="$index"/>'
    '<c:tx><c:v>$name</c:v></c:tx>'
    '<c:cat><c:strLit><c:ptCount val="2"/><c:pt idx="0"><c:v>North</c:v></c:pt>'
    '<c:pt idx="1"><c:v>South</c:v></c:pt></c:strLit></c:cat>'
    '<c:val><c:numLit><c:ptCount val="${values.length}"/>'
    '${[for (final (i, value) in values.indexed) '<c:pt idx="$i"><c:v>$value</c:v></c:pt>'].join()}'
    '</c:numLit></c:val></c:ser>';

String _chart(String kind, List<String> series, {String more = ''}) =>
    '<c:chartSpace xmlns:c="${OfficeNamespaces.c}" '
    'xmlns:a="${OfficeNamespaces.a}"><c:chart>'
    '<c:autoTitleDeleted val="0"/><c:plotArea><c:$kind>$more'
    '${series.join()}<c:axId val="1"/><c:axId val="2"/></c:$kind>'
    '${kind == 'pieChart' ? '' : '<c:catAx><c:axId val="1"/></c:catAx><c:valAx><c:axId val="2"/></c:valAx>'}'
    '</c:plotArea><c:legend/></c:chart>'
    '<c:txPr><a:bodyPr/><a:p><a:pPr><a:defRPr sz="1800"/></a:pPr></a:p></c:txPr>'
    '</c:chartSpace>';

PmlShape _opened(String xml, {String background = 'E6F0FF'}) {
  final package = OpcPackage.openBytes(
    SlideSerializer().writeBytes(
      PmlPresentation(
        slides: [
          PmlSlide(
            id: 256,
            background: background,
            shapes: [
              PmlShape(
                id: 2,
                name: 'Chart',
                transform: const PmlTransform(cx: 3810000, cy: 2540000),
                visual: OfficeVisual(
                  kind: OfficeVisualKind.chartColumn,
                  points: [ChartPoint(label: 'A', value: 1)],
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
  final part = package.parts.firstWhere(
    (part) => part.uri.startsWith('/ppt/charts/'),
  );
  package.getPart(part.uri)!.writeText(xml);
  return SlideDeserializer()
      .readBytes(package.save())
      .slides
      .single
      .shapes
      .single;
}

void main() {
  test('charts of slides have all series and the letters of the chart', () {
    for (final kind in ['barChart', 'lineChart']) {
      final visual = _opened(
        _chart(kind, [
          _series(0, 'Old', [1, 2]),
          _series(1, 'New', [3, 4]),
        ], more: '<c:grouping val="standard"/>'),
      ).visual!;
      final chart = visual.importedBarChart!;
      expect(chart.series.map((series) => series.name), ['Old', 'New']);
      expect(chart.categories, ['North', 'South']);
      expect(chart.valueLabelSize, 18);
      expect(visual.chart.legendSize, 18);
      expect(visual.chart.legendPos, ChartLegendPos.right);
      expect(visual.chart.showTitle, isFalse, reason: kind);
      // Charts lie on the slide, without a frame.
      expect(visual.chart.ground, 'E6F0FF');
    }
  });

  test('a chart of one series has its name as the title', () {
    final visual = _opened(
      _chart('pieChart', [
        _series(0, 'Share', [1, 2]),
      ]),
    ).visual!;
    expect(visual.title, 'Share');
    expect(visual.chart.showTitle, isTrue);
    expect(visual.chart.titleSize, closeTo(21.6, .01));
  });

  test('charts on dark slides have a light ground, as their text is dark', () {
    final xml = _chart('barChart', [
      _series(0, 'Share', [1, 2]),
    ]);
    expect(_opened(xml, background: '102030').visual!.chart.ground, isNull);
  });

  test('a file that is saved again keeps its native chart', () {
    final xml = _chart('barChart', [
      _series(0, 'Old', [1, 2]),
      _series(1, 'New', [3, 4]),
    ]);
    final shape = _opened(xml);
    expect(shape.visual!.source!.xml, xml);
    expect(SlideSerializer.chartXml(shape.copy().visual!), (
      xml: xml,
      native: true,
    ));
  });
}
