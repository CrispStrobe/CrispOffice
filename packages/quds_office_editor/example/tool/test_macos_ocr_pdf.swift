// Run on macOS with:
// xcrun swiftc ../macos/Runner/{MailOcrWorker,MailOcrProcess,PdfOcrTable}.swift test_macos_ocr_pdf.swift -o <test-binary>
import CoreGraphics
import CoreText
import Foundation

@main
struct MailOcrPdfTest {
  private static func pdf(pages: [String?]) -> Data {
    let output = NSMutableData()
    let consumer = CGDataConsumer(data: output)!
    var box = CGRect(x: 0, y: 0, width: 540, height: 300)
    let context = CGContext(consumer: consumer, mediaBox: &box, nil)!
    for page in pages {
      context.beginPDFPage(nil)
      if let page {
        let font = CTFontCreateWithName("Helvetica" as CFString, 16, nil)
        let text = NSAttributedString(string: page, attributes: [
          NSAttributedString.Key(kCTFontAttributeName as String): font,
        ])
        context.textPosition = CGPoint(x: 25, y: 170)
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
      } else {
        context.fill(CGRect(x: 100, y: 50, width: 100, height: 100))
      }
      context.endPDFPage()
    }
    context.closePDF()
    return output as Data
  }

  static func main() throws {
    // Embedded text must work even when no native engine or model is present.
    let worker = MailOcrWorker(frameworksPath: nil)
    let first = "Invoice Aurora reference for overdue payment 7421"
    let third = "Delivery confirmation to the customer in Berlin"
    let fourth = "Fourth page outside the mail attachment OCR limit"
    let document = pdf(pages: [first, nil, third, fourth])
    precondition(worker.text(from: document, pdf: true, modelPath: "/missing") ==
                 first + "\n" + third)
    precondition(worker.text(from: pdf(pages: [nil, "2"]), pdf: true, modelPath: "/missing") == nil)
    precondition(worker.text(from: Data([1, 2, 3]), pdf: true, modelPath: "/missing") == nil)
    let staging = FileManager.default.temporaryDirectory
      .appendingPathComponent("ocr-pdf-test-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: staging) }
    let path = staging.appendingPathComponent("fixture.pdf")
    try document.write(to: path)
    func page(_ index: Int, force: Bool = false) -> String? {
      worker.pdfPage(at: path.path, index: index, modelPath: "/missing", detectorPath: nil,
                     tesseract: false, visualRtl: false, forceRaster: force)?.text
    }
    precondition(page(0) == first)
    precondition(page(1) == nil)
    precondition(page(2, force: true) == third)
    precondition(page(3) == fourth)
    precondition(page(4) == nil)
    precondition(page(-1) == nil)
    testWordRanges()
    testSkewedBaseline()
    testReadingOrder()
    testTableLayout()
    testBorderlessTables()
    try testMergedCells()
    testShortMergedSeparator()
    print("Embedded text, scanned-page fallback, and editor and mail page scopes passed.")
  }

  private static func testMergedCells() throws {
    let width = 300
    let height = 220
    let columns = [20, 120, 205, 280]
    let rows = [40, 78, 115, 153, 191]
    var bitmap = [UInt8](repeating: 255, count: width * height * 4)
    func ink(_ x: Int, _ y: Int) {
      let offset = (y * width + x) * 4
      bitmap[offset] = 0
      bitmap[offset + 1] = 0
      bitmap[offset + 2] = 0
    }
    for (row, y) in rows.enumerated() {
      for x in columns[row == 2 ? 1 : 0]...columns.last! { ink(x, y) }
    }
    for (column, x) in columns.enumerated() {
      let start = column == 0 || column == columns.count - 1 ? rows[0] : rows[1]
      for y in start...rows.last! { ink(x, y) }
    }
    // Ink from the spanning header crosses a missing rule without touching its ends.
    for y in 55..<64 { ink(120, y) }
    // Closed letter-like strokes within a cell are disconnected from the frame.
    for x in 54...72 {
      ink(x, 87)
      ink(x, 101)
    }
    for y in 87...101 {
      ink(54, y)
      ink(72, y)
    }
    func detect() -> [PdfOcrTable] {
      bitmap.withUnsafeBufferPointer {
        PdfOcrTable.detect(pixels: $0.baseAddress!, width: width, height: height)
      }
    }
    let tables = detect()
    precondition(tables.count == 1 && tables[0].columns == columns && tables[0].rows == rows)
    let lines: [(text: String, bounds: CGRect)] = [
      ("Quarterly performance", CGRect(x: 50, y: 48, width: 184, height: 17)),
      ("Europe", CGRect(x: 38, y: 122, width: 54, height: 15)),
      ("Berlin", CGRect(x: 130, y: 88, width: 42, height: 14)),
      ("42", CGRect(x: 220, y: 88, width: 18, height: 14)),
      ("Paris", CGRect(x: 130, y: 125, width: 36, height: 14)),
      ("19", CGRect(x: 220, y: 125, width: 18, height: 14)),
      ("Asia", CGRect(x: 38, y: 163, width: 40, height: 14)),
      ("Osaka", CGRect(x: 130, y: 163, width: 45, height: 14)),
      ("38", CGRect(x: 220, y: 163, width: 18, height: 14)),
    ]
    let layout = PdfOcrLayout.arrange(lines, tables: tables, rightToLeft: false,
                                      pageOrder: MailOcrWorker.readingOrder)
    precondition(layout.tables == ["Quarterly performance\t\t\nEurope\tBerlin\t42\n\tParis\t19\nAsia\tOsaka\t38"])
    precondition(layout.order == Array(lines.indices))
    let ltrLayout = PdfOcrTableLayout(merges: [
      PdfOcrTableMerge(r1: 0, c1: 0, r2: 0, c2: 2),
      PdfOcrTableMerge(r1: 1, c1: 0, r2: 2, c2: 0),
    ], rightToLeft: false)
    precondition(layout.tableResults.map(\.layout) == [ltrLayout])
    let rtl = PdfOcrLayout.arrange(lines, tables: tables, rightToLeft: true,
                                   pageOrder: MailOcrWorker.readingOrder)
    precondition(rtl.tables == ["Quarterly performance\t\t\n42\tBerlin\tEurope\n19\tParis\t\n38\tOsaka\tAsia"])
    let rtlLayout = PdfOcrTableLayout(merges: [
      PdfOcrTableMerge(r1: 0, c1: 0, r2: 0, c2: 2),
      PdfOcrTableMerge(r1: 1, c1: 2, r2: 2, c2: 2),
    ], rightToLeft: true)
    precondition(rtl.tableResults.map(\.layout) == [rtlLayout])

    let response = PdfOcrPageResponse(text: rtl.text, lines: [], tables: rtl.tables,
                                      tableLayouts: [rtlLayout])
    let full = try response.encoded()
    let decoder = JSONDecoder()
    let decoded = try decoder.decode(PdfOcrPageResponse.self, from: full)
    precondition(decoded.tables == rtl.tables && decoded.tableLayouts == [rtlLayout])
    let limited = try response.encoded(maxBytes: full.count - 1)
    let fallback = try decoder.decode(PdfOcrPageResponse.self, from: limited)
    precondition(limited.count < full.count && fallback.text == rtl.text &&
                 fallback.tables == rtl.tables && fallback.tableLayouts == nil)

    let intact = bitmap
    func erase(_ x: Int, _ y: Int) {
      let offset = (y * width + x) * 4
      bitmap[offset..<(offset + 3)] = [255, 255, 255]
    }
    for (breakFrame, breakDivider) in [(true, false), (false, true), (true, true)] {
      bitmap = intact
      if breakFrame {
        for x in 145..<155 { erase(x, 40) }
        for y in 126..<136 { erase(20, y) }
      }
      if breakDivider {
        // The middle gap leaves less than 75% ink between the end caps.
        for y in 90..<100 { erase(205, y) }
      }
      let recovered = detect()
      precondition(recovered.count == 1 && recovered[0].columns == columns &&
                   recovered[0].rows == rows)
      let result = PdfOcrLayout.arrange(lines, tables: recovered, rightToLeft: false,
                                        pageOrder: MailOcrWorker.readingOrder)
      precondition(result.tables == layout.tables && result.order == layout.order &&
                   result.tableResults.map(\.layout) == [ltrLayout])
    }
    bitmap = intact
    for y in 88..<106 { erase(205, y) }
    precondition(detect().isEmpty)

    bitmap = intact
    for y in 42..<56 { ink(205, y) }
    precondition(detect().isEmpty)
  }

  private static func testShortMergedSeparator() {
    let width = 210
    let height = 150
    let columns = [25, 95, 170]
    let rows = [25, 63, 73, 125]
    var bitmap = [UInt8](repeating: 255, count: width * height * 4)
    func ink(_ x: Int, _ y: Int) {
      let offset = (y * width + x) * 4
      bitmap[offset..<(offset + 3)] = [0, 0, 0]
    }
    for y in rows {
      for x in columns.first!...columns.last! { ink(x, y) }
    }
    for x in columns {
      for y in rows.first!...rows.last! where x != 95 || !(64..<73).contains(y) {
        ink(x, y)
      }
    }
    let tables = bitmap.withUnsafeBufferPointer {
      PdfOcrTable.detect(pixels: $0.baseAddress!, width: width, height: height)
    }
    precondition(tables.count == 1 && tables[0].columns == columns && tables[0].rows == rows)
    precondition(tables[0].layout(rightToLeft: false).merges == [
      PdfOcrTableMerge(r1: 1, c1: 0, r2: 1, c2: 1),
    ])
  }

  private static func testBorderlessTables() {
    func cell(_ text: String, _ x: Int, _ y: Int, _ width: Int) -> (String, CGRect) {
      (text, CGRect(x: x, y: y, width: width, height: 15))
    }
    let lines = [
      cell("Travel expenses", 20, 8, 230),
      cell("City", 20, 42, 42), cell("Amount", 190, 42, 66),
      cell("Zürich", 20, 70, 53), cell("€ 125.40", 180, 71, 76),
      cell("Berlin", 20, 97, 49),
      cell("Paris", 20, 124, 44), cell("€ 9.00", 201, 125, 55),
      cell("Bremen", 20, 151, 60), cell("€ 100.00", 176, 152, 80),
      cell("End of expenses", 20, 191, 320),
    ]
    let layout = PdfOcrLayout.arrange(lines, tables: [], rightToLeft: false,
                                      pageOrder: MailOcrWorker.readingOrder)
    precondition(layout.tables == ["City\tAmount\nZürich\t€ 125.40\nBerlin\t\nParis\t€ 9.00\nBremen\t€ 100.00"])
    precondition(layout.text.hasPrefix("Travel expenses\nCity\tAmount"))
    precondition(layout.text.hasSuffix("€ 100.00\nEnd of expenses"))
    precondition(layout.order == Array(lines.indices))
    let prose = (0..<4).flatMap { row in
      [cell("Article on the left \(row)", 20, 30 + row * 22, 126),
       cell("Article on the right \(row)", 220, 30 + row * 22, 126)]
    }
    let columns = PdfOcrLayout.arrange(prose, tables: [], rightToLeft: false,
                                       pageOrder: MailOcrWorker.readingOrder)
    precondition(columns.tables.isEmpty && columns.order == [0, 2, 4, 6, 1, 3, 5, 7])
    let cities = [
      cell("City", 20, 42, 42), cell("Country", 190, 42, 66),
      cell("Zürich", 20, 70, 53), cell("Switzerland", 190, 71, 88),
      cell("Berlin", 20, 97, 49), cell("Germany", 190, 97, 73),
      cell("Paris", 20, 124, 44), cell("France", 190, 125, 55),
    ]
    let automatic = PdfOcrLayout.arrange(cities, tables: [], rightToLeft: false,
                                         pageOrder: MailOcrWorker.readingOrder)
    precondition(automatic.tables.isEmpty)
    let manual = PdfOcrLayout.arrange(cities, tables: [], rightToLeft: false, includeTextTables: true,
                                      pageOrder: MailOcrWorker.readingOrder)
    precondition(manual.tables == ["City\tCountry\nZürich\tSwitzerland\nBerlin\tGermany\nParis\tFrance"])
    let arabicNumbers = lines.map { text, box in
      let replacing = ["€ 125.40": "١٢٥٫٤٠", "€ 9.00": "٩٫٠٠", "€ 100.00": "١٠٠٫٠٠"]
      return (replacing[text] ?? text, box)
    }
    let rtl = PdfOcrLayout.arrange(arabicNumbers, tables: [], rightToLeft: true,
                                   pageOrder: MailOcrWorker.readingOrder)
    precondition(rtl.tables.first?.contains("١٢٥٫٤٠\tZürich") == true)
  }

  private static func testTableLayout() {
    let width = 300
    let height = 220
    let columns = [20, 120, 205, 280]
    let rows = [40, 78, 115, 153, 191]
    var bitmap = [UInt8](repeating: 255, count: width * height * 4)
    func ink(_ x: Int, _ y: Int) {
      let offset = (y * width + x) * 4
      bitmap[offset] = 0
      bitmap[offset + 1] = 0
      bitmap[offset + 2] = 0
    }
    for y in rows {
      for x in columns.first!...columns.last! { ink(x, y) }
    }
    // Horizontal rules alone are not sufficient evidence for a table.
    func detect() -> [PdfOcrTable] {
      bitmap.withUnsafeBufferPointer {
        PdfOcrTable.detect(pixels: $0.baseAddress!, width: width, height: height)
      }
    }
    precondition(detect().isEmpty)
    for x in columns {
      for y in rows.first!...rows.last! { ink(x, y) }
    }
    let tables = detect()
    precondition(tables.count == 1 && tables[0].columns == columns && tables[0].rows == rows)
    let lines: [(text: String, bounds: CGRect)] = [
      ("Heading", CGRect(x: 25, y: 4, width: 250, height: 20)),
      ("Item", CGRect(x: 25, y: 48, width: 28, height: 14)),
      ("Zürich", CGRect(x: 25, y: 87, width: 48, height: 14)),
      ("Paris", CGRect(x: 25, y: 124, width: 36, height: 14)),
      ("Count", CGRect(x: 130, y: 50, width: 36, height: 14)),
      ("42", CGRect(x: 130, y: 127, width: 24, height: 14)),
      ("Code", CGRect(x: 220, y: 52, width: 32, height: 14)),
      ("A7", CGRect(x: 220, y: 90, width: 20, height: 14)),
      ("Footer", CGRect(x: 24, y: 193, width: 245, height: 14)),
    ]
    let ltr = PdfOcrLayout.arrange(lines, tables: tables, rightToLeft: false,
                                   pageOrder: MailOcrWorker.readingOrder)
    precondition(ltr.order == [0, 1, 4, 6, 2, 7, 3, 5, 8])
    precondition(ltr.text == "Heading\nItem\tCount\tCode\nZürich\t\tA7\nParis\t42\t\n\t\t\nFooter")
    precondition(ltr.tables == ["Item\tCount\tCode\nZürich\t\tA7\nParis\t42\t\n\t\t"])
    let rtl = PdfOcrLayout.arrange(lines, tables: tables, rightToLeft: true,
                                   pageOrder: MailOcrWorker.readingOrder)
    precondition(rtl.order == [0, 6, 4, 1, 7, 2, 5, 3, 8])
    let merged = lines + [("Merged", CGRect(x: 57, y: 161, width: 165, height: 20))]
    precondition(PdfOcrLayout.arrange(merged, tables: tables, rightToLeft: false,
                                       pageOrder: MailOcrWorker.readingOrder).tables.isEmpty)
  }

  private static func testSkewedBaseline() {
    let width = 240
    let height = 50
    var pixels = [UInt8](repeating: 255, count: width * height * 3)
    for x in 10..<230 where x % 14 < 9 {
      let top = 27 - Int(Double(x) * 0.075)
      for y in top..<(top + 14) {
        let offset = (y * width + x) * 3
        pixels[offset] = 0
        pixels[offset + 1] = 0
        pixels[offset + 2] = 0
      }
    }
    let baseline = pixels.withUnsafeBufferPointer {
      MailOcrWorker.skewedBaseline(pixels: $0.baseAddress!, width: width,
                                   height: height, pad: 0)
    }
    precondition(baseline != nil && baseline!.left - baseline!.right > 0.25)
  }

  private static func testWordRanges() {
    let width = 100
    let height = 20
    var pixels = [UInt8](repeating: 255, count: width * height * 3)
    for y in 4..<16 {
      for x in Array(10..<42) + Array(65..<83) {
        let offset = (y * width + x) * 3
        pixels[offset] = 0
        pixels[offset + 1] = 0
        pixels[offset + 2] = 0
      }
    }
    func ranges(_ text: String) -> [PdfOcrWordRange]? {
      pixels.withUnsafeBufferPointer {
        MailOcrWorker.wordRanges(text: text, pixels: $0.baseAddress!, width: width,
                                 height: height, pad: 2)
      }
    }
    let words = ranges("invoice 7421")!
    precondition(words.count == 2 && words[0].end < 0.5 && words[1].start > 0.6)
    precondition(ranges("one two three") == nil)
    precondition(ranges("مرحبا بكم") == nil)
  }

  private static func testReadingOrder() {
    func line(_ x: Int, _ y: Int, _ width: Int = 125) -> CGRect {
      CGRect(x: x, y: y, width: width, height: 14)
    }
    let columns = [line(0, 0, 375),
                   line(0, 34), line(250, 34), line(0, 61), line(250, 61),
                   line(0, 86), line(250, 86), line(0, 120, 375)]
    precondition(MailOcrWorker.readingOrder(columns, rightToLeft: false) == [0, 1, 3, 5, 2, 4, 6, 7])
    precondition(MailOcrWorker.readingOrder(columns, rightToLeft: true) == [0, 2, 4, 6, 1, 3, 5, 7])
    precondition(MailOcrWorker.readingOrder(columns + [line(0, 48, 375)], rightToLeft: false)
                 == [0, 1, 2, 8, 3, 4, 5, 6, 7])
    let skewedFragments = [line(120, 21, 40), line(55, 27, 38), line(0, 32, 30)]
    precondition(MailOcrWorker.readingOrder(skewedFragments, rightToLeft: false) == [2, 1, 0])
  }
}
