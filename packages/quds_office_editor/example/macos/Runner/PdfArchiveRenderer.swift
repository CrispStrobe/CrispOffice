import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Renders one visible PDF page without involving a window or view.
enum PdfArchiveRenderer {
  struct TextLine {
    let text: String
    let x: Double
    let y: Double
    let dx: Double
    let dy: Double
    let height: Double
    let words: [[String: Double]]?

    var channelValue: [String: Any] {
      var value: [String: Any] = [
        "text": text, "x": x, "y": y, "dx": dx, "dy": dy, "height": height
      ]
      if let words { value["words"] = words }
      return value
    }
  }

  private static let wordsPattern = try! NSRegularExpression(pattern: "\\S+")

  enum Failure: String, Error {
    case invalidRequest = "pdf_archive_invalid_request"
    case invalidDocument = "pdf_archive_invalid_document"
    case encrypted = "pdf_archive_encrypted"
    case invalidPage = "pdf_archive_invalid_page"
    case rendering = "pdf_archive_rendering_failed"
  }

  static func renderPage(at path: String, pageIndex: Int, dpi: Double = 150,
                         includeText: Bool = false)
    throws -> (png: Data, width: Double, height: Double, pageCount: Int,
              textLines: [TextLine]) {
    guard path.hasPrefix("/"), !path.contains("\0"), pageIndex >= 0,
          (72...600).contains(dpi) else { throw Failure.invalidRequest }
    guard let document = PDFDocument(url: URL(fileURLWithPath: path)) else {
      throw Failure.invalidDocument
    }
    guard !document.isEncrypted && !document.isLocked else { throw Failure.encrypted }
    let pageCount = document.pageCount
    guard pageIndex < pageCount, let page = document.page(at: pageIndex) else {
      throw Failure.invalidPage
    }

    // PDFKit draws relative to the selected box origin and applies page
    // rotation. Report the resulting page dimensions in points, independent
    // of rounding or reducing the image's sampling resolution.
    let bounds = page.bounds(for: .cropBox)
    let rotated = !page.rotation.isMultiple(of: 180)
    let boxWidth = rotated ? bounds.height : bounds.width
    let boxHeight = rotated ? bounds.width : bounds.height
    var userUnit: CGFloat = 1
    if let dictionary = page.pageRef?.dictionary {
      // PDFKit draws and reports bounds in source user space even when a
      // page specifies a different physical size for one user-space unit.
      var explicitUnit: CGFloat = 0
      if CGPDFDictionaryGetNumber(dictionary, "UserUnit", &explicitUnit) {
        guard explicitUnit.isFinite && explicitUnit > 0 else { throw Failure.invalidPage }
        userUnit = explicitUnit
      }
    }
    let width = boxWidth * userUnit
    let height = boxHeight * userUnit
    guard width.isFinite && height.isFinite && width > 0 && height > 0 else {
      throw Failure.invalidPage
    }
    let scale = min(dpi / 72, 4096 / max(width, height))
    let pixelWidth = max(1, Int((width * scale).rounded()))
    let pixelHeight = max(1, Int((height * scale).rounded()))
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
            data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8,
            bytesPerRow: pixelWidth * 4, space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue |
              CGBitmapInfo.byteOrder32Big.rawValue
          ) else { throw Failure.rendering }
    let textLines: [TextLine]
    if includeText {
      context.saveGState()
      page.transform(context, for: .cropBox)
      let transform = context.ctm
      context.restoreGState()
      textLines = selectableText(in: page, crop: bounds, transform: transform, unit: userUnit)
    } else {
      textLines = []
    }
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
    let xScale = CGFloat(pixelWidth) / boxWidth
    let yScale = CGFloat(pixelHeight) / boxHeight
    guard xScale.isFinite && yScale.isFinite else { throw Failure.invalidPage }
    context.scaleBy(x: xScale, y: yScale)
    page.displaysAnnotations = true
    page.draw(with: .cropBox, to: context)

    let png = NSMutableData()
    guard let image = context.makeImage(),
          let encoder = CGImageDestinationCreateWithData(
            png, UTType.png.identifier as CFString, 1, nil
          ) else { throw Failure.rendering }
    CGImageDestinationAddImage(encoder, image, nil)
    guard CGImageDestinationFinalize(encoder) else { throw Failure.rendering }
    return (png as Data, width, height, pageCount, textLines)
  }

  private static func selectableText(in page: PDFPage, crop: CGRect,
                                     transform: CGAffineTransform, unit: CGFloat) -> [TextLine] {
    let redactions = page.annotations.compactMap { annotation -> CGRect? in
      let type = annotation.type?.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
      return type == "Redact" ? annotation.bounds : nil
    }
    let lines = page.selection(for: crop)?.selectionsByLine() ?? []
    return lines.compactMap { selection in
      guard let source = selection.string else { return nil }
      let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !text.isEmpty else { return nil }
      let box = selection.bounds(for: page).intersection(crop)
      guard !box.isEmpty, !box.isInfinite,
            !redactions.contains(where: { $0.intersects(box) }) else { return nil }
      // PDFKit supplies a text box. Use a typical descent to estimate the
      // baseline, then apply the same crop and rotation as the page image.
      let startPoint: CGPoint
      let endPoint: CGPoint
      let height: CGFloat
      let extent: (CGRect) -> (CGFloat, CGFloat)
      let wordBoxes = boundsOfWords(in: source, selection: selection, on: page, crop: crop)
      if box.height > box.width * 1.5,
         let vertical = verticalDirection(selection, on: page) {
        let baseline = vertical > 0
          ? box.maxX - box.width * 0.23
          : box.minX + box.width * 0.23
        startPoint = CGPoint(x: baseline, y: vertical > 0 ? box.minY : box.maxY)
        endPoint = CGPoint(x: baseline, y: vertical > 0 ? box.maxY : box.minY)
        height = box.width
        extent = { word in
          vertical > 0 ? (word.minY - box.minY, word.maxY - box.minY)
            : (box.maxY - word.maxY, box.maxY - word.minY)
        }
      } else {
        let reversed = (wordBoxes?.first?.midX ?? 0) > (wordBoxes?.last?.midX ?? 0)
        let baseline = reversed ? box.maxY - box.height * 0.23 : box.minY + box.height * 0.23
        startPoint = CGPoint(x: reversed ? box.maxX : box.minX, y: baseline)
        endPoint = CGPoint(x: reversed ? box.minX : box.maxX, y: baseline)
        height = box.height
        extent = { word in
          reversed ? (box.maxX - word.maxX, box.maxX - word.minX)
            : (word.minX - box.minX, word.maxX - box.minX)
        }
      }
      let start = startPoint.applying(transform)
      let end = endPoint.applying(transform)
      let advance = hypot(endPoint.x - startPoint.x, endPoint.y - startPoint.y)
      return TextLine(text: text, x: start.x * unit, y: start.y * unit,
                      dx: (end.x - start.x) * unit, dy: (end.y - start.y) * unit,
                      height: height * unit,
                      words: wordPositions(wordBoxes, advance: advance, extent: extent))
    }
  }

  private static func boundsOfWords(in source: String, selection: PDFSelection, on page: PDFPage,
                                    crop: CGRect) -> [CGRect]? {
    guard selection.numberOfTextRanges(on: page) == 1 else { return nil }
    let string = source as NSString
    let fullRange = NSRange(location: 0, length: string.length)
    let matches = wordsPattern.matches(in: source, range: fullRange)
    guard matches.count > 1 else { return nil }
    let range = selection.range(at: 0, on: page)
    let count = page.numberOfCharacters
    guard range.location >= 0, range.location <= count,
          string.length <= range.length, string.length <= count - range.location else { return nil }
    var boxes: [CGRect] = []
    for match in matches {
      let word = NSRange(location: range.location + match.range.location, length: match.range.length)
      guard let selected = page.selection(for: word),
            selected.string == string.substring(with: match.range) else { return nil }
      let box = selected.bounds(for: page).intersection(crop)
      guard !box.isEmpty, !box.isInfinite else { return nil }
      boxes.append(box)
    }
    return boxes
  }

  private static func wordPositions(_ boxes: [CGRect]?, advance: CGFloat,
                                    extent: (CGRect) -> (CGFloat, CGFloat)) -> [[String: Double]]? {
    guard let boxes, advance > 0 else { return nil }
    var words: [[String: Double]] = []
    var previous = -1.0
    for box in boxes {
      let (low, high) = extent(box)
      let start = max(0, low / advance)
      let end = min(1, high / advance)
      // Some selections interleave directions or overlap. Their full line is
      // still searchable even when word offsets cannot describe that order.
      guard start > previous, start < end else { return nil }
      words.append(["start": start, "end": end])
      previous = end
    }
    return words
  }

  private static func verticalDirection(_ line: PDFSelection, on page: PDFPage) -> CGFloat? {
    guard line.numberOfTextRanges(on: page) == 1 else { return nil }
    let range = line.range(at: 0, on: page)
    let count = page.numberOfCharacters
    guard range.location >= 0, range.location < count, range.length > 1 else { return nil }
    let lastIndex = range.location + min(range.length, count - range.location) - 1
    guard let first = page.selection(for: NSRange(location: range.location, length: 1))?.bounds(for: page),
          let last = page.selection(for: NSRange(location: lastIndex, length: 1))?.bounds(for: page),
          !first.isEmpty, !last.isEmpty else { return nil }
    let dy = last.midY - first.midY
    return abs(dy) > max(0.5, 2 * abs(last.midX - first.midX)) ? dy : nil
  }
}
