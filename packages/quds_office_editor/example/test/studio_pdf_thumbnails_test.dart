import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_pdf_thumbnails.dart';

void main() {
  testWidgets('a distant mixed-size PDF preview jumps directly into view', (
    tester,
  ) async {
    final lists = List.generate(400, (index) {
      final box = PdfBox(
        llx: 0,
        lly: 0,
        urx: index.isEven ? 300 : 900,
        ury: index.isEven ? 900 : 300,
      );
      return PdfDisplayList(
        page: PdfPageInfo(index: index, mediaBox: box, cropBox: box),
      );
    });
    final built = <int>{};
    int? opened;

    Widget previews(int currentPage) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 268,
          height: 420,
          child: StudioPdfThumbnails(
            lists: lists,
            currentPage: currentPage,
            accent: Colors.blue,
            textColor: Colors.black,
            label: (index, selected) {
              built.add(index);
              return 'Page ${index + 1}${selected ? " current" : ""}';
            },
            annotations: (_) => const [],
            onGoTo: (page) => opened = page,
            onContextMenu: (_, _, _) {},
          ),
        ),
      ),
    );

    await tester.pumpWidget(previews(0));
    await tester.pumpAndSettle();
    expect(find.text('Page 1 current'), findsOneWidget);
    expect(built.length, lessThan(10));

    built.clear();
    await tester.pumpWidget(previews(385));
    await tester.pumpAndSettle();
    final selected = find.text('Page 386 current');
    expect(selected.hitTestable(), findsOneWidget);
    expect(built.length, lessThan(20));
    await tester.tap(selected);
    expect(opened, 385);
  });
}
