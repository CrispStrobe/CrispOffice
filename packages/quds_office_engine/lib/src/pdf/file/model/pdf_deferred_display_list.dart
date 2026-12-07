part of 'pdf_file.dart';

/// Page metadata and content that is interpreted on first access.
final class DeferredPdfDisplayList extends PdfDisplayList {
  DeferredPdfDisplayList._({
    required PdfFile file,
    required super.page,
    PdfDisplayList? resolved,
  }) : _file = file,
       _resolved = resolved,
       super(ops: const [], runs: const [], hotspots: const []);

  final PdfFile _file;
  PdfDisplayList? _resolved;

  /// Whether this page's content has been interpreted.
  bool get isResolved => _resolved != null;

  PdfDisplayList get _content => _resolved ??= _file.displayList(page.index);

  @override
  List<PdfPaintOp> get ops => _content.ops;

  @override
  List<PdfTextRun> get runs => _content.runs;

  @override
  List<PdfHotspot> get hotspots => _content.hotspots;

  @override
  Set<PdfPageRenderIssue> get issues => _content.issues;

  @override
  String? get error => _content.error;

  @override
  PdfDisplayList withPage(PdfPageInfo page) =>
      DeferredPdfDisplayList._(file: _file, page: page, resolved: _resolved);
}
