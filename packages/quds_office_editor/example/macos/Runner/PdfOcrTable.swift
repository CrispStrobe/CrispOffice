import CoreGraphics
import Foundation

/// Grid coordinates are in the OCR raster's top-left coordinate system.
struct PdfOcrTable {
  let columns: [Int]
  let rows: [Int]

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

  /// Requires continuous horizontal and vertical rules that meet at the
  /// edges. Text alignment alone cannot distinguish a table from prose.
  static func detect(pixels: UnsafePointer<UInt8>, width: Int, height: Int) -> [PdfOcrTable] {
    guard width >= 80, height >= 60 else { return [] }
    let maximumRules = 192
    let thicknessLimit = max(4, min(width, height) / 110)
    let tolerance = 3

    func collectRules(horizontal: Bool) -> [Rule]? {
      let parallel = horizontal ? width : height
      let perpendicular = horizontal ? height : width
      let minimumRun = horizontal ? max(56, width / 8) : max(40, height / 30)
      guard parallel >= minimumRun else { return [] }
      var rules: [Rule] = []
      for position in 0..<perpendicular {
        var start: Int?
        var end = 0
        var ink = 0
        func finishRun() {
          defer { start = nil; ink = 0 }
          guard let start, end - start >= minimumRun, ink * 10 >= (end - start + 1) * 9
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
        var offset = horizontal ? position * width * 4 : position * 4
        for coordinate in 0..<parallel {
          let dark = Int(pixels[offset]) * 77 + Int(pixels[offset + 1]) * 150
                   + Int(pixels[offset + 2]) * 29 < 175 * 256
          if dark {
            if start == nil { start = coordinate }
            end = coordinate
            ink += 1
          } else if start != nil && coordinate - end > 2 {
            finishRun()
          }
          offset += step
        }
        finishRun()
        if rules.count > maximumRules { return nil }
      }
      return rules.filter { $0.last - $0.first < thicknessLimit }
    }

    guard let horizontal = collectRules(horizontal: true), horizontal.count >= 3,
          let vertical = collectRules(horizontal: false), vertical.count >= 3 else { return [] }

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
    for band in spans where band.count >= 3 {
      let columns = Array(Set(band.map(\.position))).sorted()
      guard columns.count >= 3, columns.count <= 41 else { continue }
      let first = band[0]
      let left = columns.first!
      let right = columns.last!
      // The left and right rules allow for the thickness of the end caps.
      let rows = Array(Set(horizontal.filter {
        abs($0.start - left) <= tolerance + 2 && abs($0.end - right) <= tolerance + 2 &&
          $0.position >= first.start - tolerance - 2 && $0.position <= first.end + tolerance + 2
      }.map(\.position))).sorted()
      guard rows.count >= 3, rows.count <= 97,
            abs(rows.first! - first.start) <= tolerance + 2,
            abs(rows.last! - first.end) <= tolerance + 2,
            zip(columns, columns.dropFirst()).allSatisfy({ $1 - $0 >= 10 }),
            zip(rows, rows.dropFirst()).allSatisfy({ $1 - $0 >= 8 }) else { continue }
      let table = PdfOcrTable(columns: columns, rows: rows)
      if !tables.contains(where: { $0.bounds.intersects(table.bounds) }) { tables.append(table) }
      if tables.count == 8 { break }
    }
    return tables
  }

  func cell(for line: CGRect) -> (row: Int, column: Int)? {
    guard bounds.contains(CGPoint(x: line.midX, y: line.midY)),
          let row = rows.firstIndex(where: { CGFloat($0) > line.midY }).map({ $0 - 1 }),
          let column = columns.firstIndex(where: { CGFloat($0) > line.midX }).map({ $0 - 1 }),
          row >= 0, column >= 0 else { return nil }
    let cell = CGRect(x: columns[column], y: rows[row],
                      width: columns[column + 1] - columns[column], height: rows[row + 1] - rows[row])
    let overlap = cell.intersection(line)
    guard !overlap.isNull, overlap.width >= line.width * 0.65,
          overlap.height >= line.height * 0.65 else { return nil }
    return (row, column)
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
  let tables: [String]

  static func arrange(_ lines: [(text: String, bounds: CGRect)], tables: [PdfOcrTable],
                      rightToLeft: Bool, includeTextTables: Bool = false,
                      pageOrder: ([CGRect], Bool) -> [Int]) -> PdfOcrLayout {
    struct Block {
      let bounds: CGRect
      let indices: [Int]
      let text: String
      let isTable: Bool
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
        if let cell = table.cell(for: line.bounds) {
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
                          text: rows.joined(separator: "\n"), isTable: true))
    }
    for (index, line) in lines.enumerated() where !placed.contains(index) {
      blocks.append(Block(bounds: line.bounds, indices: [index], text: line.text, isTable: false))
    }
    let sorted = pageOrder(blocks.map(\.bounds), rightToLeft).map { blocks[$0] }
    return PdfOcrLayout(order: sorted.flatMap(\.indices), text: sorted.map(\.text).joined(separator: "\n"),
                        tables: sorted.filter(\.isTable).map(\.text))
  }
}
