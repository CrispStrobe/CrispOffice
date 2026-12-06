import 'package:flutter/material.dart';
import 'package:quds_office_editor/quds_office_editor.dart';

/// Lazily lays out previews at a uniform interval so jumping to page N stays
/// independent of the number and aspect ratios of pages preceding it.
class StudioPdfThumbnails extends StatefulWidget {
  const StudioPdfThumbnails({
    super.key,
    required this.lists,
    required this.currentPage,
    required this.accent,
    required this.textColor,
    required this.label,
    required this.annotations,
    required this.onGoTo,
    required this.onContextMenu,
  });

  final List<PdfDisplayList> lists;
  final int currentPage;
  final Color accent;
  final Color textColor;
  final String Function(int index, bool selected) label;
  final List<PdfAnnot> Function(int index) annotations;
  final ValueChanged<int> onGoTo;
  final void Function(BuildContext, Offset, int) onContextMenu;

  @override
  State<StudioPdfThumbnails> createState() => _StudioPdfThumbnailsState();
}

class _StudioPdfThumbnailsState extends State<StudioPdfThumbnails> {
  final _scroll = ScrollController();
  List<PdfDisplayList>? _syncedLists;
  int? _syncedPage;
  double? _syncedExtent;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _syncSelection(double extent) {
    final page = widget.currentPage;
    if (identical(_syncedLists, widget.lists) &&
        _syncedPage == page &&
        _syncedExtent == extent) {
      return;
    }
    _syncedLists = widget.lists;
    _syncedPage = page;
    _syncedExtent = extent;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _syncedPage != page ||
          _syncedExtent != extent ||
          !_scroll.hasClients ||
          page < 0 ||
          page >= widget.lists.length) {
        return;
      }
      final position = _scroll.position;
      if (!position.hasContentDimensions) return;
      const leadingPadding = 4;
      final start = leadingPadding + page * extent;
      final end = start + extent;
      if (start >= position.pixels &&
          end <= position.pixels + position.viewportDimension) {
        return;
      }
      final target = (start - leadingPadding).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((target - position.pixels).abs() > 3 * position.viewportDimension ||
          MediaQuery.disableAnimationsOf(context)) {
        position.jumpTo(target);
      } else {
        position.animateTo(
          target,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const horizontalPadding = 12.0;
      final contentWidth = (constraints.maxWidth - 2 * horizontalPadding).clamp(
        1.0,
        double.infinity,
      );
      final previewHeight = (contentWidth * .72).clamp(104.0, 170.0);
      final labelHeight = (MediaQuery.textScalerOf(context).scale(11) * 1.5)
          .clamp(16.0, double.infinity);
      final extent = previewHeight + 6 + labelHeight + 12;
      _syncSelection(extent);
      return ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(
          horizontalPadding,
          4,
          horizontalPadding,
          16,
        ),
        itemCount: widget.lists.length,
        itemExtent: extent,
        itemBuilder: (context, index) {
          final displayList = widget.lists[index];
          final page = displayList.page;
          final isSelected = index == widget.currentPage;
          final pageWidth = page.width <= 0 ? 595.0 : page.width;
          final pageHeight = page.height <= 0 ? 842.0 : page.height;
          final width = (previewHeight * pageWidth / pageHeight).clamp(
            1.0,
            contentWidth,
          );
          final label = widget.label(index, isSelected);
          return Padding(
            key: ValueKey<int>(index),
            padding: const EdgeInsets.only(bottom: 12),
            child: Tooltip(
              message: label,
              excludeFromSemantics: true,
              child: InkWell(
                onTap: () => widget.onGoTo(index),
                onSecondaryTapDown: (details) => widget.onContextMenu(
                  context,
                  details.globalPosition,
                  index,
                ),
                child: Column(
                  children: [
                    SizedBox(
                      height: previewHeight,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: SizedBox(
                          width: width,
                          child: PdfPageThumb(
                            list: displayList,
                            selected: isSelected,
                            annots: widget.annotations(index),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: labelHeight,
                      child: Center(
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: isSelected
                                ? widget.accent
                                : widget.textColor,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
