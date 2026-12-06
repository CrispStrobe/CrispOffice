import CoreGraphics
import Foundation

/// Grid coordinates are in the OCR raster's top-left coordinate system.
struct PdfOcrTable {
  let columns: [Int]
  let rows: [Int]
  private var merged: [Int: Cell] = [:]

  init(columns: [Int], rows: [Int]) {
    self.columns = columns
    self.rows = rows
  }

  var bounds: CGRect {
    CGRect(x: columns.first!, y: rows.first!,
           width: columns.last! - columns.first!, height: rows.last! - rows.first!)
  }

  private struct Rule {
    let first: Int
    var last: Int
    let start: Int
    let end: Int
    var position: Int { (first + last) / 2 }
  }

  private struct Cell {
    let firstRow: Int
    let lastRow: Int
    let firstColumn: Int
    let lastColumn: Int
  }

  /// Requires an outer frame and internal rules attached to the grid. A
  /// missing separator can join adjacent slots into a rectangular cell.
  static func detect(pixels: UnsafePointer<UInt8>, width: Int, height: Int) -> [PdfOcrTable] {
    guard width >= 80, height >= 60 else { return [] }
    let maximumRules = 192
    let thicknessLimit = max(4, min(width, height) / 110)
    let tolerance = 3
    let maximumGap = min(16, max(10, min(width, height) / 100))
    let anchorLength = 6

    func isDark(_ offset: Int) -> Bool {
      Int(pixels[offset]) * 77 + Int(pixels[offset + 1]) * 150
        + Int(pixels[offset + 2]) * 29 < 175 * 256
    }

    func collectRules(horizontal: Bool, x: Range<Int>, y: Range<Int>,
                      minimumRun: Int) -> [Rule]? {
      let parallel = horizontal ? x : y
      let perpendicular = horizontal ? y : x
      guard parallel.count >= minimumRun else { return [] }
      var rules: [Rule] = []
      for position in perpendicular {
        var start: Int?
        var end = 0
        var ink = 0
        var streak = 0
        var repaired = false
        func finishRun() {
          defer { start = nil; ink = 0; streak = 0; repaired = false }
          guard let start, end - start >= minimumRun,
                ink * 10 >= (end - start + 1) * (repaired ? 8 : 9)
          else { return }
          if let index = rules.lastIndex(where: {
            $0.last == position - 1 && abs($0.start - start) <= tolerance &&
              abs($0.end - end) <= tolerance
          }) {
            rules[index].last = position
          } else {
            rules.append(.init(first: position, last: position, start: start, end: end))
          }
        }

        let step = horizontal ? 4 : width * 4
        let startOffset = horizontal ? position * width + x.lowerBound : y.lowerBound * width + position
        var offset = startOffset * 4
        for coordinate in parallel {
          if isDark(offset) {
            let distance = coordinate - end
            if start != nil && distance > 2 {
              // Only bridge interrupted rules with substantial collinear ink
              // immediately on both sides. Cell edges are checked separately.
              if streak >= anchorLength && distance - 1 <= maximumGap &&
                coordinate + anchorLength <= parallel.upperBound &&
                (1..<anchorLength).allSatisfy({ isDark(offset + $0 * step) }) {
                repaired = true
              } else {
                finishRun()
              }
            }
            if start == nil { start = coordinate }
            end = coordinate
            ink += 1
            streak = distance == 1 ? streak + 1 : 1
          } else if start != nil && coordinate - end > maximumGap {
            finishRun()
          }
          offset += step
        }
        finishRun()
        if rules.count > maximumRules { return nil }
      }
      return rules.filter { $0.last - $0.first < thicknessLimit }
    }

    guard let horizontal = collectRules(horizontal: true, x: 0..<width, y: 0..<height,
                                        minimumRun: max(56, width / 8)),
          let vertical = collectRules(horizontal: false, x: 0..<width, y: 0..<height,
                                      minimumRun: max(40, height / 30)),
          horizontal.count >= 2, vertical.count >= 2 else { return [] }

    var spans: [[Rule]] = []
    for rule in vertical {
      if let index = spans.firstIndex(where: {
        abs($0[0].start - rule.start) <= tolerance && abs($0[0].end - rule.end) <= tolerance
      }) {
        spans[index].append(rule)
      } else {
        spans.append([rule])
      }
    }
    var tables: [PdfOcrTable] = []
    var searchedFrames: [CGRect] = []
    var remainingArea = width * height * 3
    let connection = tolerance + 2
    for band in spans where band.count >= 2 {
      let first = band[0]
      for top in horizontal where abs(top.position - first.start) <= connection {
        guard let left = band.first(where: { abs($0.position - top.start) <= connection }),
              let right = band.last(where: { abs($0.position - top.end) <= connection }),
              let bottom = horizontal.first(where: {
                abs($0.position - first.end) <= connection &&
                  abs($0.start - left.position) <= connection && abs($0.end - right.position) <= connection
              }), right.position > left.position, bottom.position > top.position else { continue }

        let frame = CGRect(x: left.position, y: top.position,
                           width: right.position - left.position, height: bottom.position - top.position)
        if searchedFrames.contains(frame) || tables.contains(where: { $0.bounds.intersects(frame) }) { continue }
        let x = left.position..<(right.position + 1)
        let y = top.position..<(bottom.position + 1)
        // A noisy scan can yield many candidate outer frames. Limit repeat
        // raster sweeps while allowing several disjoint tables on one page.
        let area = x.count * y.count
        guard area <= remainingArea else { continue }
        remainingArea -= area
        searchedFrames.append(frame)
        guard let across = collectRules(horizontal: true, x: x, y: y, minimumRun: 10),
              let down = collectRules(horizontal: false, x: x, y: y, minimumRun: 8)
        else { continue }
        func joins(_ rule: Rule, _ other: Rule, end: Int) -> Bool {
          abs(other.position - end) <= connection &&
            rule.position >= other.start - connection && rule.position <= other.end + connection
        }
        func interior(_ rules: [Rule], _ range: Range<Int>) -> [Rule] {
          rules.filter {
            $0.position > range.lowerBound + connection && $0.position < range.upperBound - 1 - connection
          }
        }
        let frameAcross = [top.position, bottom.position].map {
          Rule(first: $0, last: $0, start: left.position, end: right.position)
        }
        let frameDown = [left.position, right.position].map {
          Rule(first: $0, last: $0, start: top.position, end: bottom.position)
        }
        var connectedAcross = frameAcross
        var connectedDown = frameDown
        // Text strokes can meet other text strokes inside a cell. Start at the
        // frame so internal rules must belong to the same connected grid.
        var unusedAcross = interior(across, y)
        var unusedDown = interior(down, x)
        func connect(_ candidates: inout [Rule], to other: [Rule]) -> [Rule] {
          var added: [Rule] = []
          candidates.removeAll { rule in
            let attached = other.contains {
              joins(rule, $0, end: rule.start) || joins(rule, $0, end: rule.end) ||
                joins($0, rule, end: $0.start) || joins($0, rule, end: $0.end)
            }
            if attached { added.append(rule) }
            return attached
          }
          return added
        }
        while true {
          let foundAcross = connect(&unusedAcross, to: connectedDown)
          connectedAcross.append(contentsOf: foundAcross)
          let foundDown = connect(&unusedDown, to: connectedAcross)
          connectedDown.append(contentsOf: foundDown)
          if foundAcross.isEmpty && foundDown.isEmpty { break }
        }
        func supported(_ rules: [Rule], by other: [Rule]) -> [Rule] {
          rules.filter { rule in
            let startsAtRule = other.contains { joins(rule, $0, end: rule.start) }
            let endsAtRule = other.contains { joins(rule, $0, end: rule.end) }
            if startsAtRule && endsAtRule { return true }
            guard startsAtRule || endsAtRule else { return false }
            // A longer surviving fragment can establish an axis when its
            // damaged end falls inside a cell. Dropping that axis would join
            // cell contents before the raw separator check can assess the gap.
            var firstCrossing: Int?
            for perpendicular in other where
              perpendicular.position >= rule.start && perpendicular.position <= rule.end &&
              rule.position >= perpendicular.start && rule.position <= perpendicular.end {
              if let firstCrossing {
                if abs(perpendicular.position - firstCrossing) > connection * 2 { return true }
              } else {
                firstCrossing = perpendicular.position
              }
            }
            return false
          }
        }
        while true {
          let keptAcross = frameAcross + supported(Array(connectedAcross.dropFirst(2)), by: connectedDown)
          let keptDown = frameDown + supported(Array(connectedDown.dropFirst(2)), by: keptAcross)
          if keptAcross.count == connectedAcross.count && keptDown.count == connectedDown.count { break }
          connectedAcross = keptAcross
          connectedDown = keptDown
        }
        func positions(_ rules: [Rule], _ range: Range<Int>) -> [Int] {
          var positions = [range.lowerBound]
          for position in rules.dropFirst(2).map(\.position).sorted() where position - positions.last! > tolerance {
            positions.append(position)
          }
          positions.append(range.upperBound - 1)
          return positions
        }
        let columns = positions(connectedDown, x)
        let rows = positions(connectedAcross, y)
        guard columns.count >= 3, columns.count <= 41, rows.count >= 3, rows.count <= 97,
              zip(columns, columns.dropFirst()).allSatisfy({ $1 - $0 >= 10 }),
              zip(rows, rows.dropFirst()).allSatisfy({ $1 - $0 >= 8 }) else { continue }
        var table = PdfOcrTable(columns: columns, rows: rows)
        guard table.readSeparators(width: width, height: height, maximumGap: maximumGap,
                                   isDark: isDark) else { continue }
        tables.append(table)
        if tables.count == 8 { return tables }
      }
    }
    return tables
  }

  private mutating func readSeparators(width: Int, height: Int, maximumGap: Int,
                                       isDark: (Int) -> Bool) -> Bool {
    let rowCount = rows.count - 1
    let columnCount = columns.count - 1
    func present(_ position: Int, _ start: Int, _ end: Int, horizontal: Bool) -> Bool? {
      // Remove perpendicular end caps before measuring the separator.
      let margin = min(4, (end - start) / 4)
      let length = end - start - 2 * margin
      let narrow = horizontal ? height : width
      let endZone = max(2, length / 10)
      var covered = 0
      var firstInk = 0
      var lastInk = 0
      var gap = 0
      var longestGap = 0
      for coordinate in (start + margin)..<(end - margin) {
        if (max(0, position - 2)...min(narrow - 1, position + 2)).contains(where: {
          let offset = horizontal ? $0 * width + coordinate : coordinate * width + $0
          return isDark(offset * 4)
        }) {
          covered += 1
          if coordinate < start + margin + endZone { firstInk += 1 }
          if coordinate >= end - margin - endZone { lastInk += 1 }
          gap = 0
        } else {
          gap += 1
          longestGap = max(longestGap, gap)
        }
      }
      if covered * 4 >= length * 3 { return true }
      if covered * 8 <= length || (firstInk + lastInk == 0 && covered * 3 <= length) {
        return false
      }
      // Check the original raster so a completely absent separator still
      // belongs to a merged cell even when axis discovery bridged across it.
      if covered * 5 >= length * 3 && firstInk >= 2 && lastInk >= 2 &&
        longestGap <= min(maximumGap, (end - start) / 3) { return true }
      return nil
    }
    var across = Array(repeating: false, count: rowCount * columnCount)
    var down = across
    for row in 0..<rowCount {
      for column in 0..<columnCount {
        let slot = row * columnCount + column
        if column + 1 < columnCount {
          guard let separated = present(columns[column + 1], rows[row], rows[row + 1], horizontal: false)
          else { return false }
          across[slot] = !separated
        }
        if row + 1 < rowCount {
          guard let separated = present(rows[row + 1], columns[column], columns[column + 1], horizontal: true)
          else { return false }
          down[slot] = !separated
        }
      }
    }

    // Connected slots must be rectangular and have no retained interior rule.
    var visited = Set<Int>()
    for start in across.indices where visited.insert(start).inserted {
      var component = [start]
      var cursor = 0
      while cursor < component.count {
        let index = component[cursor]
        cursor += 1
        let column = index % columnCount
        var neighbors: [Int] = []
        if across[index] { neighbors.append(index + 1) }
        if column > 0 && across[index - 1] { neighbors.append(index - 1) }
        if down[index] { neighbors.append(index + columnCount) }
        if index >= columnCount && down[index - columnCount] { neighbors.append(index - columnCount) }
        component.append(contentsOf: neighbors.filter { visited.insert($0).inserted })
      }
      if component.count < 2 { continue }
      let rowIndices = component.map { $0 / columnCount }
      let columnIndices = component.map { $0 % columnCount }
      let cell = Cell(firstRow: rowIndices.min()!, lastRow: rowIndices.max()!,
                      firstColumn: columnIndices.min()!, lastColumn: columnIndices.max()!)
      guard component.count == (cell.lastRow - cell.firstRow + 1) *
        (cell.lastColumn - cell.firstColumn + 1),
        component.allSatisfy({ index in
          (index % columnCount == cell.lastColumn || across[index]) &&
            (index / columnCount == cell.lastRow || down[index])
        }) else { return false }
      for index in component { merged[index] = cell }
    }
    return true
  }

  func cell(for line: CGRect, rightToLeft: Bool) -> (row: Int, column: Int)? {
    guard bounds.contains(CGPoint(x: line.midX, y: line.midY)),
          let row = rows.firstIndex(where: { CGFloat($0) > line.midY }).map({ $0 - 1 }),
          let column = columns.firstIndex(where: { CGFloat($0) > line.midX }).map({ $0 - 1 }),
          row >= 0, column >= 0 else { return nil }
    let cell = merged[row * (columns.count - 1) + column] ??
      Cell(firstRow: row, lastRow: row, firstColumn: column, lastColumn: column)
    let rect = CGRect(x: columns[cell.firstColumn], y: rows[cell.firstRow],
                      width: columns[cell.lastColumn + 1] - columns[cell.firstColumn],
                      height: rows[cell.lastRow + 1] - rows[cell.firstRow])
    let overlap = rect.intersection(line)
    guard !overlap.isNull, overlap.width >= line.width * 0.65,
          overlap.height >= line.height * 0.65 else { return nil }
    return (cell.firstRow, rightToLeft ? cell.lastColumn : cell.firstColumn)
  }

  func layout(rightToLeft: Bool) -> PdfOcrTableLayout {
    let columnCount = columns.count - 1
    let merges = merged.compactMap { slot, cell -> PdfOcrTableMerge? in
      guard slot == cell.firstRow * columnCount + cell.firstColumn else { return nil }
      return PdfOcrTableMerge(
        r1: cell.firstRow,
        c1: rightToLeft ? columnCount - 1 - cell.lastColumn : cell.firstColumn,
        r2: cell.lastRow,
        c2: rightToLeft ? columnCount - 1 - cell.firstColumn : cell.lastColumn
      )
    }.sorted { ($0.r1, $0.c1) < ($1.r1, $1.c1) }
    return PdfOcrTableLayout(merges: merges, rightToLeft: rightToLeft)
  }

  /// Recurring alignment and a repeated numeric column provide independent
  /// evidence for a borderless table. Long prose or irregular rows fall back
  /// to the ordinary reading-order pass.
  static func infer(_ lines: [(text: String, bounds: CGRect)], excluding ruled: [PdfOcrTable],
                    includeTextTables: Bool)
    -> [PdfOcrTable] {
    let segments = lines.filter { line in
      line.bounds.width > 0 && line.bounds.height > 0 &&
        !ruled.contains(where: { $0.bounds.intersects(line.bounds) })
    }
    guard segments.count >= 6, ruled.count < 8 else { return [] }
    let heights = segments.map { $0.bounds.height }.sorted()
    let height = max(1, heights[heights.count / 2])
    let tolerance = max(3, height * 0.6)
    typealias Segment = (text: String, bounds: CGRect)
    var rows: [[Segment]] = []
    for segment in segments.sorted(by: { $0.bounds.midY < $1.bounds.midY }) {
      if let row = rows.last, let first = row.first,
         segment.bounds.midY - first.bounds.midY <= height * 0.55 {
        rows[rows.count - 1].append(segment)
      } else {
        rows.append([segment])
      }
    }
    rows = rows.map { $0.sorted { $0.bounds.minX < $1.bounds.minX } }

    func rowFits(_ row: [Segment], minimum: Int = 2) -> Bool {
      row.count >= minimum && row.count <= 12 && row.allSatisfy {
        $0.text.count <= 48 && $0.text.split(whereSeparator: \.isWhitespace).count <= 7
      } && zip(row, row.dropFirst()).allSatisfy {
        $1.bounds.minX - $0.bounds.maxX >= height * 0.35
      }
    }

    func adjacent(_ first: Int, _ second: Int) -> Bool {
      let distance = rows[second][0].bounds.midY - rows[first][0].bounds.midY
      return distance >= height * 0.7 && distance <= height * 3.6
    }

    var candidates: [(table: PdfOcrTable, score: Int)] = []
    for seed in rows.indices where rowFits(rows[seed]) &&
      (includeTextTables || rows[seed].contains(where: { isNumeric($0.text) })) {
      let template = rows[seed]
      // Repeated left edges identify labels, right edges identify amounts.
      func match(_ row: [Segment], minimum: Int = 2) -> [(index: Int, segment: Segment)]? {
        guard rowFits(row, minimum: minimum), row.count <= template.count else { return nil }
        var matches: [(index: Int, segment: Segment)] = []
        var next = 0
        for segment in row {
          let numeric = isNumeric(segment.text)
          func distance(_ index: Int) -> CGFloat {
            let reference = template[index]
            let target = reference.bounds
            let left = abs(segment.bounds.minX - target.minX)
            let right = abs(segment.bounds.maxX - target.maxX)
            return numeric && isNumeric(reference.text) ? min(left, right) : left
          }
          guard let column = (next..<template.count).min(by: { distance($0) < distance($1) }),
                distance(column) <= tolerance else { return nil }
          matches.append((column, segment))
          next = column + 1
        }
        return matches
      }

      var first = seed
      var last = seed
      while first > 0 && adjacent(first - 1, first) {
        if match(rows[first - 1]) != nil {
          first -= 1
        } else if first > 1 && adjacent(first - 2, first - 1) &&
                    match(rows[first - 1], minimum: 1) != nil && match(rows[first - 2]) != nil {
          first -= 2
        } else {
          break
        }
      }
      while last + 1 < rows.count && adjacent(last, last + 1) {
        if match(rows[last + 1]) != nil {
          last += 1
        } else if last + 2 < rows.count && adjacent(last + 1, last + 2) &&
                    match(rows[last + 1], minimum: 1) != nil && match(rows[last + 2]) != nil {
          last += 2
        } else {
          break
        }
      }
      guard last - first >= 2 else { continue }
      let matches = (first...last).compactMap { match(rows[$0], minimum: 1) }
      var columns = Array(repeating: [Segment](), count: template.count)
      for row in matches {
        for (index, segment) in row { columns[index].append(segment) }
      }
      guard columns.allSatisfy({ $0.count >= 2 }),
            includeTextTables || columns.contains(where: {
              $0.filter { isNumeric($0.text) }.count >= max(3, (matches.count + 1) / 2)
            })
      else { continue }
      let left = columns.map { $0.map { $0.bounds.minX }.min()! }
      let right = columns.map { $0.map { $0.bounds.maxX }.max()! }
      let gutters = zip(right, left.dropFirst()).map { ($0, $1) }
      guard gutters.allSatisfy({ $1 - $0 >= height * 0.35 }) else { continue }
      let cuts = gutters.map { ($0 + $1) / 2 }
      // Text headers can use a different alignment from the data column.
      if first > 0 && adjacent(first - 1, first) {
        let header = rows[first - 1]
        if rowFits(header) && header.count == template.count &&
              !header.contains(where: { isNumeric($0.text) }) &&
              header[0].bounds.minX >= left[0] - tolerance &&
              header.last!.bounds.maxX <= right.last! + height * 1.5 &&
              cuts.enumerated().allSatisfy({ index, cut in
                header[index].bounds.maxX <= cut && header[index + 1].bounds.minX >= cut
              }) {
          first -= 1
        }
      }
      let selected = rows[first...last]
      let outerLeft = selected.flatMap { $0 }.map { $0.bounds.minX }.min()!
      let outerRight = selected.flatMap { $0 }.map { $0.bounds.maxX }.max()!
      let bounds = selected.map { $0.dropFirst().reduce($0[0].bounds) { $0.union($1.bounds) } }
      let rowCuts = zip(bounds, bounds.dropFirst()).map { ($0.maxY + $1.minY) / 2 }
      let table = PdfOcrTable(
        columns: [Int(floor(outerLeft))] + cuts.map { Int($0.rounded()) } + [Int(ceil(outerRight))],
        rows: [Int(floor(bounds.first!.minY))] + rowCuts.map { Int($0.rounded()) } +
          [Int(ceil(bounds.last!.maxY))]
      )
      candidates.append((table, selected.count * template.count))
    }
    var tables: [PdfOcrTable] = []
    for candidate in candidates.sorted(by: { $0.score > $1.score }) {
      if !tables.contains(where: { $0.bounds.intersects(candidate.table.bounds) }) {
        tables.append(candidate.table)
      }
      if tables.count == 8 - ruled.count { break }
    }
    return tables
  }

  private static func isNumeric(_ text: String) -> Bool {
    let scalars = text.unicodeScalars
    return scalars.contains(where: CharacterSet.decimalDigits.contains) && scalars.allSatisfy {
      CharacterSet.decimalDigits.contains($0) || CharacterSet.whitespaces.contains($0) ||
        $0.properties.generalCategory == .currencySymbol || ".,+-−()%‰'’٫٬٪".unicodeScalars.contains($0)
    }
  }
}

struct PdfOcrLayout {
  let order: [Int]
  let text: String
  let tableResults: [(text: String, layout: PdfOcrTableLayout)]
  var tables: [String] { tableResults.map(\.text) }

  static func arrange(_ lines: [(text: String, bounds: CGRect)], tables: [PdfOcrTable],
                      rightToLeft: Bool, includeTextTables: Bool = false,
                      pageOrder: ([CGRect], Bool) -> [Int]) -> PdfOcrLayout {
    struct Block {
      let bounds: CGRect
      let indices: [Int]
      let text: String
      let tableLayout: PdfOcrTableLayout?
    }
    var blocks: [Block] = []
    var placed = Set<Int>()
    let confirmed = tables + PdfOcrTable.infer(lines, excluding: tables, includeTextTables: includeTextTables)
    for table in confirmed {
      let rowCount = table.rows.count - 1
      let columnCount = table.columns.count - 1
      var cells = Array(repeating: [Int](), count: rowCount * columnCount)
      var usedRows = Set<Int>()
      var usedColumns = Set<Int>()
      var crossesGrid = false
      for (index, line) in lines.enumerated() where !placed.contains(index) {
        if let cell = table.cell(for: line.bounds, rightToLeft: rightToLeft) {
          cells[cell.row * columnCount + cell.column].append(index)
          usedRows.insert(cell.row)
          usedColumns.insert(cell.column)
        } else if table.bounds.contains(CGPoint(x: line.bounds.midX, y: line.bounds.midY)) {
          crossesGrid = true
        }
      }
      guard !crossesGrid, usedRows.count >= 2, usedColumns.count >= 2 else { continue }
      let columns = rightToLeft ? Array((0..<columnCount).reversed()) : Array(0..<columnCount)
      var indices: [Int] = []
      var rows: [String] = []
      for row in 0..<rowCount {
        let values = columns.map { column -> String in
          let parts = cells[row * columnCount + column]
          let ordered = pageOrder(parts.map { lines[$0].bounds }, rightToLeft).map { parts[$0] }
          indices.append(contentsOf: ordered)
          return ordered.map {
            lines[$0].text.split(whereSeparator: { $0 == "\t" || $0.isNewline }).joined(separator: " ")
          }.joined(separator: " ")
        }
        rows.append(values.joined(separator: "\t"))
      }
      placed.formUnion(indices)
      blocks.append(Block(bounds: table.bounds, indices: indices,
                          text: rows.joined(separator: "\n"), tableLayout: table.layout(rightToLeft: rightToLeft)))
    }
    for (index, line) in lines.enumerated() where !placed.contains(index) {
      blocks.append(Block(bounds: line.bounds, indices: [index], text: line.text, tableLayout: nil))
    }
    let sorted = pageOrder(blocks.map(\.bounds), rightToLeft).map { blocks[$0] }
    return PdfOcrLayout(order: sorted.flatMap(\.indices), text: sorted.map(\.text).joined(separator: "\n"),
                        tableResults: sorted.compactMap { block in
                          block.tableLayout.map { (block.text, $0) }
                        })
  }
}
