// Run on macOS with:
// xcrun swiftc ../macos/Runner/MailOcr{Worker,Process}.swift test_macos_ocr_pdf.swift -o <test-binary>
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
    print("Embedded text, scanned-page fallback, and editor and mail page scopes passed.")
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
