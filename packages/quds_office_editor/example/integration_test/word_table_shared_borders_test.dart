import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('native word canvas paints both partial strokes and the gap', (
    tester,
  ) async {
    WmlTableCell cell(String text, WmlCellEdge edge, WmlCellBorder border) {
      final visible = border.style != 'nil' && border.style != 'none';
      return WmlTableCell(
        blocks: [
          WmlParagraph(inlines: [WmlRun(text: text)]),
        ],
        fillColor: 'EEEEEE',
        borderTop: edge == WmlCellEdge.top ? visible : null,
        borderBottom: edge == WmlCellEdge.bottom ? visible : null,
        borders: {edge: border},
      );
    }

    final document = WmlDocument(
      sections: [
        WmlSection(
          blocks: [
            WmlTable(
              grid: [80, 80, 80],
              properties: WmlTableProps(borders: false),
              rows: [
                WmlTableRow(
                  cells: [
                    cell(
                      'Strong',
                      WmlCellEdge.bottom,
                      const WmlCellBorder(
                        style: 'single',
                        color: 'FF0000',
                        width: 2,
                      ),
                    ),
                    cell(
                      'Gap',
                      WmlCellEdge.bottom,
                      const WmlCellBorder(style: 'nil'),
                    ),
                    cell(
                      'Neutral',
                      WmlCellEdge.bottom,
                      const WmlCellBorder(style: 'none'),
                    ),
                  ],
                ),
                WmlTableRow(
                  cells: [
                    cell(
                      'Merged across the row',
                      WmlCellEdge.top,
                      const WmlCellBorder(
                        style: 'single',
                        color: '0000FF',
                        width: 2,
                      ),
                    )..gridSpan = 3,
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    );
    await _expectPaintedGap(tester, document);
  });

  testWidgets('native canvas paints conditional borders on an inset merge', (
    tester,
  ) async {
    const w = OfficeNamespaces.w;
    final package = OpcPackage.create(OpcPackageKind.word);
    String region(String name, String color) =>
        '<w:tblStylePr w:type="$name"><w:tcPr><w:tcBorders>'
        '<w:insideV w:val="single" w:sz="24" w:color="$color"/>'
        '</w:tcBorders></w:tcPr></w:tblStylePr>';
    package
        .createPart('/word/styles.xml', OfficeContentTypes.wordStyles)
        .writeText(
          '<w:styles xmlns:w="$w"><w:style w:type="table" w:styleId="Inset">'
          '<w:name w:val="Inset"/>'
          '${region('firstRow', 'FF0000')}${region('lastRow', '0000FF')}'
          '</w:style></w:styles>',
        );
    package
        .relationshipsFor('/word/document.xml')
        .add(type: RelationshipTypes.styles, target: 'styles.xml');
    package
        .getPart('/word/document.xml')!
        .writeText(
          '<w:document xmlns:w="$w"><w:body>'
          '<w:tbl><w:tblPr><w:tblStyle w:val="Inset"/>'
          '<w:tblLook w:val="0660"/></w:tblPr>'
          '<w:tblGrid>${List.filled(5, '<w:gridCol w:w="1100"/>').join()}</w:tblGrid>'
          '${[for (var row = 0; row < 3; row++) '<w:tr><w:trPr><w:gridBefore w:val="1"/><w:gridAfter w:val="1"/>'
                '<w:trHeight w:val="760" w:hRule="exact"/></w:trPr>'
                '<w:tc><w:tcPr><w:gridSpan w:val="2"/>'
                '<w:vMerge w:val="${row == 0 ? 'restart' : 'continue'}"/>'
                '</w:tcPr><w:p/></w:tc><w:tc><w:p/></w:tc></w:tr>'].join()}'
          '</w:tbl></w:body></w:document>',
        );
    await _expectPaintedGap(
      tester,
      WordDeserializer().read(package),
      vertical: true,
    );
  });

  testWidgets('native canvas paints separate strokes across one span', (
    tester,
  ) async {
    const w = OfficeNamespaces.w;
    final package = OpcPackage.create(OpcPackageKind.word);
    String region(String name, String color) =>
        '<w:tblStylePr w:type="$name"><w:tcPr><w:tcBorders>'
        '<w:insideH w:val="single" w:sz="24" w:color="$color"/>'
        '</w:tcBorders></w:tcPr></w:tblStylePr>';
    package
        .createPart('/word/styles.xml', OfficeContentTypes.wordStyles)
        .writeText(
          '<w:styles xmlns:w="$w"><w:style w:type="table" w:styleId="Span">'
          '<w:name w:val="Span"/>'
          '${region('firstCol', 'FF0000')}${region('lastCol', '0000FF')}'
          '</w:style></w:styles>',
        );
    package
        .relationshipsFor('/word/document.xml')
        .add(type: RelationshipTypes.styles, target: 'styles.xml');
    package
        .getPart('/word/document.xml')!
        .writeText(
          '<w:document xmlns:w="$w"><w:body>'
          '<w:tbl><w:tblPr><w:tblStyle w:val="Span"/>'
          '<w:tblCellSpacing w:w="100" w:type="dxa"/>'
          '<w:tblLook w:val="0780"/></w:tblPr>'
          '<w:tblGrid>${List.filled(3, '<w:gridCol w:w="1600"/>').join()}</w:tblGrid>'
          '<w:tr><w:tc><w:tcPr><w:gridSpan w:val="3"/></w:tcPr>'
          '<w:p><w:r><w:t>Wide header</w:t></w:r></w:p></w:tc></w:tr>'
          '<w:tr>${[
            for (final title in ['Left', 'Middle', 'Right']) '<w:tc><w:p><w:r><w:t>$title</w:t></w:r></w:p></w:tc>',
          ].join()}'
          '</w:tr></w:tbl></w:body></w:document>',
        );
    await _expectPaintedGap(
      tester,
      WordDeserializer().read(package),
      minimumBands: 2,
    );
  });

  testWidgets(
    'native canvas paints spaced split merge edges after ODT reopen',
    (tester) async {
      const red = WmlCellBorder(style: 'single', color: 'FF0000', width: 2.31);
      const blue = WmlCellBorder(style: 'single', color: '0000FF', width: 2.76);
      const sections = [
        (start: 0, end: 1, border: red),
        (start: 1, end: 2, border: WmlCellBorder(style: 'none')),
        (start: 2, end: 3, border: blue),
      ];
      final document = WmlDocument(
        sections: [
          WmlSection(
            blocks: [
              WmlTable(
                grid: [80, 80, 80],
                properties: WmlTableProps(
                  borders: false,
                  fixedLayout: true,
                  cellSpacingTwips: 100,
                ),
                rows: [
                  WmlTableRow(
                    height: 32,
                    cells: [
                      WmlTableCell(
                        gridSpan: 3,
                        vMerge: WmlVMerge.restart,
                        topBorderSections: sections,
                        blocks: [
                          WmlParagraph(
                            inlines: [WmlRun(text: 'Compound merge')],
                          ),
                        ],
                      ),
                    ],
                  ),
                  WmlTableRow(
                    cellSpacingTwips: 0,
                    height: 32,
                    cells: [
                      WmlTableCell(
                        gridSpan: 3,
                        vMerge: WmlVMerge.cont,
                        bottomBorderSections: sections,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      final bytes = OdtDocumentWriter.writeBytes(document);
      final reopened = (await tester.runAsync(
        () => OdtDocumentReader.readBytes(bytes),
      ))!;
      final table = reopened.sections.single.blocks
          .whereType<WmlTable>()
          .single;
      expect(table.properties.cellSpacingTwips, 100);
      expect(table.rows.last.cellSpacingTwips, 0);
      await _expectPaintedGap(
        tester,
        reopened,
        minimumBands: 2,
        roundTripDocx: false,
      );
    },
  );

  testWidgets('native canvas paints compound ODT continuation borders', (
    tester,
  ) async {
    WmlTableCell cell(
      String text, {
      WmlVMerge merge = WmlVMerge.none,
      WmlCellBorder? border,
    }) => WmlTableCell(
      gridSpan: merge == WmlVMerge.none ? 1 : 3,
      vMerge: merge,
      blocks: [
        WmlParagraph(inlines: [WmlRun(text: text)]),
      ],
      fillColor: 'EEEEEE',
      borderRight: border == null ? null : border.style != 'nil',
      borders: {if (border != null) WmlCellEdge.right: border},
    );
    final table = WmlTable(
      grid: [40, 35, 35, 110],
      properties: WmlTableProps(borders: false),
      rows: [
        WmlTableRow(
          cells: [
            cell(
              'Merged',
              merge: WmlVMerge.restart,
              border: const WmlCellBorder(
                style: 'single',
                color: 'FF0000',
                width: 3,
              ),
            ),
            cell('Top neighbor'),
          ],
        ),
        WmlTableRow(
          cells: [
            cell(
              '',
              merge: WmlVMerge.cont,
              border: const WmlCellBorder(style: 'nil'),
            ),
            cell('Middle neighbor'),
          ],
        ),
        WmlTableRow(
          cells: [
            cell(
              '',
              merge: WmlVMerge.cont,
              border: const WmlCellBorder(
                style: 'single',
                color: '0000FF',
                width: 3,
              ),
            ),
            cell('Bottom neighbor'),
          ],
        ),
      ],
    );
    final document = WmlDocument(
      sections: [
        WmlSection(blocks: [table]),
      ],
    );
    final odt = OdtDocumentWriter.writeBytes(document);
    final reopened = (await tester.runAsync(
      () => OdtDocumentReader.readBytes(odt),
    ))!;
    await _expectPaintedGap(tester, reopened, vertical: true);
  });

  testWidgets(
    'native canvas retains asymmetric double strokes after ODT reopen',
    (tester) async {
      final document = WmlDocument(
        sections: [
          WmlSection(
            blocks: [
              WmlTable(
                grid: [80, 80, 80],
                properties: WmlTableProps(borders: false),
                rows: [
                  WmlTableRow(
                    cells: [
                      for (final (label, color, width, pattern) in [
                        ('First', 'FF0000', 4.0, 'thinThickMediumGap'),
                        ('Middle', null, 0.0, 'none'),
                        ('Last', '0000FF', 10.0, 'single'),
                      ])
                        WmlTableCell(
                          blocks: [
                            WmlParagraph(inlines: [WmlRun(text: label)]),
                          ],
                          borderTop: color == null ? null : true,
                          borders: {
                            if (color != null)
                              WmlCellEdge.top: WmlCellBorder(
                                style: pattern,
                                color: color,
                                width: width,
                              ),
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      final bytes = OdtDocumentWriter.writeBytes(document);
      final reopened = (await tester.runAsync(
        () => OdtDocumentReader.readBytes(bytes),
      ))!;
      await _expectPaintedGap(tester, reopened, minimumBands: 2);
    },
  );
}

Future<void> _expectPaintedGap(
  WidgetTester tester,
  WmlDocument document, {
  bool vertical = false,
  int minimumBands = 1,
  bool roundTripDocx = true,
}) async {
  final controller = WordEditorController(
    document: roundTripDocx
        ? WordDeserializer().readBytes(WordSerializer().writeBytes(document))
        : document,
    config: const OfficeSurfaceConfig(showRulers: false),
  );
  addTearDown(controller.dispose);
  const surface = ValueKey('border-paint-test');
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: RepaintBoundary(
          key: surface,
          child: QudsWordEditor(
            controller: controller,
            enableLiveProofing: false,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(surface),
  );
  final paintedGap = await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final rgba = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final scanCount = vertical ? image.width : image.height;
      final scanLength = vertical ? image.height : image.width;
      var bands = 0;
      var lastMatch = -2;
      for (var across = 0; across < scanCount; across++) {
        var redCount = 0;
        var blueCount = 0;
        var lastRed = -1;
        var firstBlue = scanLength;
        for (var along = 0; along < scanLength; along++) {
          final x = vertical ? across : along;
          final y = vertical ? along : across;
          final offset = (y * image.width + x) * 4;
          final red = rgba.getUint8(offset);
          final green = rgba.getUint8(offset + 1);
          final blue = rgba.getUint8(offset + 2);
          if (red > 180 && green < 80 && blue < 80) {
            redCount++;
            lastRed = along;
          } else if (blue > 180 && red < 80 && green < 80) {
            blueCount++;
            if (firstBlue == scanLength) firstBlue = along;
          }
        }
        final minimumStroke = vertical ? 10 : 20;
        final minimumGap = vertical ? 8 : 30;
        if (redCount > minimumStroke &&
            blueCount > minimumStroke &&
            firstBlue - lastRed > minimumGap) {
          if (across > lastMatch + 1) bands++;
          if (bands >= minimumBands) return true;
          lastMatch = across;
        }
      }
      return false;
    } finally {
      image.dispose();
    }
  });
  expect(paintedGap, isTrue);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}
