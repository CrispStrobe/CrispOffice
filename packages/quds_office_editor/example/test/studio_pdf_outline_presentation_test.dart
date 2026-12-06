import 'package:flutter_test/flutter_test.dart';
import 'package:quds_office_editor/quds_office_editor.dart';
import 'package:quds_office_studio/studio_pdf_outline_presentation.dart';

void main() {
  test(
    'search finds a descendant of a closed branch and retains its ancestry',
    () {
      final child = PdfOutlineNode(title: 'Invoice appendix');
      final group = PdfOutlineNode(
        title: 'Supporting material',
        isOpen: false,
        children: [child],
      );
      final other = PdfOutlineNode(title: 'Overview');
      final state = StudioPdfOutlinePresentation()
        ..attach(Object(), PdfOutlineNode(title: '', children: [group, other]));
      expect(state.rows.map((row) => row.node), [group, other]);
      final cached = state.rows;
      expect(state.rows, same(cached));

      state
        ..setSearchOpen(true)
        ..setQuery('  APPENDIX  ');
      expect(state.rows, [(node: group, depth: 0), (node: child, depth: 1)]);
      expect(state.isOpen(group), isFalse);

      state.setSearchOpen(false);
      expect(state.rows.map((row) => row.node), [group, other]);
    },
  );

  test(
    'outline replacement preserves edit-session expansion on surviving nodes',
    () {
      final child = PdfOutlineNode(title: 'Child');
      final group = PdfOutlineNode(
        title: 'Closed',
        isOpen: false,
        children: [child],
      );
      final doc = Object();
      final state = StudioPdfOutlinePresentation()
        ..attach(doc, PdfOutlineNode(title: '', children: [group]))
        ..reveal(child);
      expect(state.isOpen(group), isTrue);
      final addition = PdfOutlineNode(title: 'Addition');
      state.attach(doc, PdfOutlineNode(title: '', children: [group, addition]));
      expect(state.rows.map((row) => row.node), [group, child, addition]);
      state
        ..setSearchOpen(true)
        ..setQuery('addition')
        ..attach(Object(), PdfOutlineNode(title: '', children: [group]));
      expect(state.searchOpen, isFalse);
      expect(state.filtering, isFalse);
      expect(state.rows.map((row) => row.node), [group]);
    },
  );
}
