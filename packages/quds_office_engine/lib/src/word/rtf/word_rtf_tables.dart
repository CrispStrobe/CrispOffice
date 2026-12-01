part of 'word_rtf.dart';

final class _UnsupportedRtfTable implements Exception {
  const _UnsupportedRtfTable();
}

final class _RtfTableRow {
  _RtfTableDefinition? definition;
  final cells = <List<WmlBlock>>[];
  List<WmlBlock> paragraphs = [];
  bool lastRow = false;
}

final class _RtfTableDefinition {
  static const maxColumns = 64;
  int leftTwips = 0;
  bool header = false;
  final cells = <_RtfCellDefinition>[];
  _RtfCellDefinition nextCell = _RtfCellDefinition();
}

final class _RtfCellDefinition {
  int rightTwips = 0;
  String? fill;
  WmlCellVerticalAlignment? verticalAlignment;
  final borders = <WmlCellEdge, _RtfCellBorder>{};
  _RtfCellBorder? activeBorder;
}

final class _RtfCellBorder {
  String style = 'none';
  String? color;
  double? width;
}

extension _RtfTableImport on _WordRtf {
  bool _readTableControl(String word, int? value) {
    switch (word) {
      case 'intbl':
        _state.inTable = value != 0;
      case 'trowd':
        _startTableRow().definition = _RtfTableDefinition();
      case 'cell':
        _openInheritedTableRow();
        final row = _tableRow;
        if (row == null || row.cells.length >= _RtfTableDefinition.maxColumns) {
          throw const _UnsupportedRtfTable();
        }
        if (_text.isNotEmpty || _paragraph.inlines.isNotEmpty) {
          _finishParagraph();
        }
        _reserveNode();
        row.cells.add(row.paragraphs);
        row.paragraphs = [];
      case 'row':
        _finishTableRow();
      case 'lastrow':
        _startTableRow().lastRow = true;
      case 'nestcell' ||
          'nestrow' ||
          'clmgf' ||
          'clmrg' ||
          'clvmgf' ||
          'clvmrg':
        throw const _UnsupportedRtfTable();
      case 'itap' when value != null && value > 1:
        throw const _UnsupportedRtfTable();
      default:
        final definition = _tableRow?.definition;
        if (definition == null) return false;
        return _readTableDefinition(definition, word, value);
    }
    return true;
  }

  bool _readTableDefinition(
    _RtfTableDefinition definition,
    String word,
    int? value,
  ) {
    switch (word) {
      case 'trleft' when value != null:
        definition.leftTwips = value;
      case 'trhdr':
        definition.header = value != 0;
      case 'clcbpat':
        definition.nextCell.fill = _color(value);
      case 'clvertalt' || 'clvertalc' || 'clvertalb':
        definition.nextCell.verticalAlignment = switch (word) {
          'clvertalc' => WmlCellVerticalAlignment.center,
          'clvertalb' => WmlCellVerticalAlignment.bottom,
          _ => WmlCellVerticalAlignment.top,
        };
      case 'clbrdrt' || 'clbrdrl' || 'clbrdrb' || 'clbrdrr':
        final edge = switch (word) {
          'clbrdrt' => WmlCellEdge.top,
          'clbrdrl' => WmlCellEdge.left,
          'clbrdrb' => WmlCellEdge.bottom,
          _ => WmlCellEdge.right,
        };
        final cell = definition.nextCell;
        cell.activeBorder = cell.borders[edge] = _RtfCellBorder();
      case 'brdrnil' ||
          'brdrnone' ||
          'brdrs' ||
          'brdrdb' ||
          'brdrdot' ||
          'brdrdash':
        definition.nextCell.activeBorder?.style = switch (word) {
          'brdrs' => 'solid',
          'brdrdb' => 'double',
          'brdrdot' => 'dotted',
          'brdrdash' => 'dashed',
          _ => 'none',
        };
      case 'brdrw' when value != null:
        definition.nextCell.activeBorder?.width = value.clamp(1, 120) / 20;
      case 'brdrcf':
        definition.nextCell.activeBorder?.color = _color(value);
      case 'tcelld':
        definition.nextCell = _RtfCellDefinition();
      case 'cellx' when value != null:
        if (definition.cells.length >= _RtfTableDefinition.maxColumns) {
          throw const _UnsupportedRtfTable();
        }
        definition.cells.add(definition.nextCell..rightTwips = value);
        definition.nextCell = _RtfCellDefinition();
      default:
        return false;
    }
    return true;
  }

  void _openInheritedTableRow() {
    if (preserveTables && _state.inTable && _tableRow == null) {
      _startTableRow();
    }
  }

  _RtfTableRow _startTableRow() {
    final active = _tableRow;
    if (active != null) return active;
    if (_text.isNotEmpty || _paragraph.inlines.isNotEmpty) {
      _finishParagraph();
    }
    return _tableRow = _RtfTableRow();
  }

  void _detachTable() {
    _table = null;
    _previousRowDefinition = null;
  }

  void _finishTableRow() {
    final row = _tableRow;
    final definition = row?.definition ?? _previousRowDefinition;
    if (row == null ||
        definition == null ||
        row.cells.isEmpty ||
        definition.cells.length != row.cells.length ||
        row.paragraphs.isNotEmpty ||
        _paragraph.inlines.isNotEmpty ||
        _text.isNotEmpty) {
      throw const _UnsupportedRtfTable();
    }

    var left = definition.leftTwips;
    final cells = <WmlTableCell>[];
    for (var index = 0; index < row.cells.length; index++) {
      final column = definition.cells[index];
      // Check coordinates before subtracting them to avoid integer overflow.
      const maxCoordinate = 100000;
      if (left < -maxCoordinate ||
          left > maxCoordinate ||
          column.rightTwips < -maxCoordinate ||
          column.rightTwips > maxCoordinate ||
          column.rightTwips <= left) {
        throw const _UnsupportedRtfTable();
      }
      cells.add(
        WmlTableCell(
          blocks: row.cells[index],
          width: (column.rightTwips - left) / 20,
          fillColor: column.fill,
          verticalAlignment: column.verticalAlignment,
          borders: {
            for (final entry in column.borders.entries)
              entry.key: WmlCellBorder(
                style: entry.value.style,
                color: entry.value.color,
                width: entry.value.width,
              ),
          },
        ),
      );
      left = column.rightTwips;
    }
    _reserveNode();
    final table = _table ??= _newTable(cells);
    table.rows.add(WmlTableRow(cells: cells, repeatHeader: definition.header));
    _tableRow = null;
    if (row.lastRow) {
      _state.inTable = false;
      _detachTable();
    } else {
      _previousRowDefinition = definition;
    }
  }

  WmlTable _newTable(List<WmlTableCell> cells) {
    _reserveNode();
    final table = WmlTable(grid: [for (final cell in cells) cell.width!]);
    _blocks.add(table);
    return table;
  }
}
