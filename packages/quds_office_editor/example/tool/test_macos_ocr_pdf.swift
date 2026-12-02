// Run on macOS with:
// xcrun swiftc ../macos/Runner/MailOcrWorker.swift test_macos_ocr_pdf.swift -o <test-binary>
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
                     tesseract: false, visualRtl: false, genericLine: false, forceRaster: force)
    }
    precondition(page(0) == first)
    precondition(page(1) == nil)
    precondition(page(2, force: true) == third)
    precondition(page(3) == fourth)
    precondition(page(4) == nil)
    precondition(page(-1) == nil)
    print("Embedded text, scanned-page fallback, and editor and mail page scopes passed.")
  }
}
