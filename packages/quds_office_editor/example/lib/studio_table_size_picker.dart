import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A ribbon picker for an empty document table.
class StudioTableSizePicker extends StatefulWidget {
  const StudioTableSizePicker({
    super.key,
    required this.prompt,
    required this.describe,
    required this.onPick,
  });

  final String prompt;
  final String Function(int rows, int columns) describe;
  final void Function(int rows, int columns) onPick;

  @override
  State<StudioTableSizePicker> createState() => _StudioTableSizePickerState();
}

class _StudioTableSizePickerState extends State<StudioTableSizePicker> {
  static const rows = 8;
  static const columns = 8;
  (int, int)? _size;
  late final List<FocusNode> _cells = List.generate(
    rows * columns,
    (_) => FocusNode(),
  );

  @override
  void dispose() {
    for (final cell in _cells) {
      cell.dispose();
    }
    super.dispose();
  }

  void _highlight(int row, int column) {
    if (_size != (row, column)) setState(() => _size = (row, column));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final size = _size;
    final label = size == null
        ? widget.prompt
        : widget.describe(size.$1, size.$2);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          for (var row = 1; row <= rows; row++)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var column = 1; column <= columns; column++)
                  CallbackShortcuts(
                    bindings: {
                      for (final (key, dr, dc) in [
                        (LogicalKeyboardKey.arrowLeft, 0, rtl ? 1 : -1),
                        (LogicalKeyboardKey.arrowRight, 0, rtl ? -1 : 1),
                        (LogicalKeyboardKey.arrowUp, -1, 0),
                        (LogicalKeyboardKey.arrowDown, 1, 0),
                      ])
                        SingleActivator(key): () {
                          final r = (row + dr).clamp(1, rows);
                          final c = (column + dc).clamp(1, columns);
                          _cells[(r - 1) * columns + c - 1].requestFocus();
                        },
                    },
                    child: Semantics(
                      label: widget.describe(row, column),
                      selected: _size == (row, column),
                      button: true,
                      child: InkWell(
                        key: ValueKey('word-table-size-$row-$column'),
                        autofocus: row == 1 && column == 1,
                        focusNode: _cells[(row - 1) * columns + column - 1],
                        onFocusChange: (focused) {
                          if (focused) _highlight(row, column);
                        },
                        onHover: (hovered) {
                          if (hovered) _highlight(row, column);
                        },
                        onTap: () => widget.onPick(row, column),
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color:
                                  row <= (_size?.$1 ?? 0) &&
                                      column <= (_size?.$2 ?? 0)
                                  ? colors.primaryContainer
                                  : colors.surfaceContainerHigh,
                              border: Border.all(color: colors.outlineVariant),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const SizedBox(width: 23, height: 21),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
