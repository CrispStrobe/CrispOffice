import 'package:quds_office_editor/quds_office_editor.dart';

typedef StudioPdfOutlineRow = ({PdfOutlineNode node, int depth});

/// View-only outline expansion and filtering. Edits can replace the outline
/// root without resetting the search or the expansion of surviving nodes.
class StudioPdfOutlinePresentation {
  Object? _document;
  PdfOutlineNode? _root;
  final _toggled = Set<PdfOutlineNode>.identity();
  bool? _allOpen;
  List<StudioPdfOutlineRow>? _rows;
  String _query = '';
  bool _searchOpen = false;

  bool get searchOpen => _searchOpen;
  String get query => _query;
  bool get filtering => _query.trim().isNotEmpty;

  void attach(Object? document, PdfOutlineNode? root) {
    if (!identical(_document, document)) {
      _document = document;
      _toggled.clear();
      _allOpen = null;
      _query = '';
      _searchOpen = false;
      _rows = null;
    }
    if (!identical(_root, root)) {
      _root = root;
      _rows = null;
      if (_toggled.isNotEmpty) {
        final surviving = Set<PdfOutlineNode>.identity();
        void retain(PdfOutlineNode node) {
          if (_toggled.contains(node)) surviving.add(node);
          for (final child in node.children) {
            retain(child);
          }
        }

        if (root != null) retain(root);
        _toggled.retainAll(surviving);
      }
    }
  }

  void setSearchOpen(bool value) {
    _searchOpen = value;
    if (!value) setQuery('');
  }

  void setQuery(String value) {
    if (_query == value) return;
    _query = value;
    _rows = null;
  }

  bool isOpen(PdfOutlineNode node) =>
      (_allOpen ?? node.isOpen) != _toggled.contains(node);

  void toggle(PdfOutlineNode node) {
    if (!_toggled.remove(node)) _toggled.add(node);
    _rows = null;
  }

  void setAllOpen(bool value) {
    _allOpen = value;
    _toggled.clear();
    _rows = null;
  }

  void reveal(PdfOutlineNode target) {
    bool visit(PdfOutlineNode node) {
      if (identical(node, target)) return true;
      if (!node.children.any(visit)) return false;
      if (!identical(node, _root) && !isOpen(node)) toggle(node);
      return true;
    }

    if (_root case final root?) visit(root);
  }

  List<StudioPdfOutlineRow> get rows {
    if (_rows case final cached?) return cached;
    final rows = <StudioPdfOutlineRow>[];
    final needle = _query.trim().toLowerCase();
    bool collect(PdfOutlineNode node, int depth) {
      rows.add((node: node, depth: depth));
      if (needle.isEmpty) {
        if (isOpen(node)) {
          for (final child in node.children) {
            collect(child, depth + 1);
          }
        }
        return true;
      }

      var show = node.title.toLowerCase().contains(needle);
      for (final child in node.children) {
        if (collect(child, depth + 1)) show = true;
      }
      if (!show) rows.removeLast();
      return show;
    }

    for (final child in _root?.children ?? const <PdfOutlineNode>[]) {
      collect(child, 0);
    }
    return _rows = rows;
  }
}
