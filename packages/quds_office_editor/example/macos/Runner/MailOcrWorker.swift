import CoreGraphics
import Foundation
import ImageIO
import PDFKit

private final class RasterOcrLines {
  struct Line {
    let text: String
    let points: [CGPoint]
    let words: [PdfOcrWordRange]?

    var bounds: CGRect {
      let xs = points.map(\.x)
      let ys = points.map(\.y)
      return CGRect(x: xs.min()!, y: ys.min()!,
                    width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }
  }

  var entries: [Line] = []
}

#if MAIL_OCR_HELPER
private typealias OcrLineSink = @convention(c) (
  UnsafeMutableRawPointer?, UnsafePointer<CChar>, Int32, UnsafePointer<Float>,
  UnsafePointer<UInt8>, Int32, Int32, Int32
) -> Void

private let collectOcrLine: OcrLineSink = { target, bytes, count, points, pixels, width, height, pad in
  guard let target else { return }
  let collector = Unmanaged<RasterOcrLines>.fromOpaque(target).takeUnretainedValue()
  let buffer = UnsafeRawBufferPointer(start: bytes, count: Int(count))
  let text = String(decoding: buffer, as: UTF8.self)
  let quad = (0..<4).map { CGPoint(x: Double(points[$0 * 2]), y: Double(points[$0 * 2 + 1])) }
  guard quad.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return }
  let words = MailOcrWorker.wordRanges(text: text, pixels: pixels, width: Int(width),
                                       height: Int(height), pad: Int(pad))
  collector.entries.append(.init(text: text, points: quad, words: words))
}

@_silgen_name("crispoffice_line_ocr_init")
private func lineOcrInit(_ detector: UnsafePointer<CChar>, _ recognizer: UnsafePointer<CChar>,
                         _ tesseract: Int32) -> OpaquePointer?
@_silgen_name("crispoffice_line_ocr_free")
private func lineOcrFree(_ context: OpaquePointer)
@_silgen_name("crispoffice_line_ocr_recognize")
private func lineOcrRecognize(_ context: OpaquePointer, _ pixels: UnsafePointer<UInt8>,
                              _ width: Int32, _ height: Int32,
                              _ pdfPage: Int32, _ length: UnsafeMutablePointer<Int32>,
                              _ sink: OcrLineSink?, _ target: UnsafeMutableRawPointer?) -> UnsafePointer<CChar>?
@_silgen_name("crispoffice_ocr_logical_rtl")
private func logicalRtl(_ input: UnsafePointer<UInt16>, _ length: Int32,
                        _ output: UnsafeMutablePointer<UInt16>, _ capacity: Int32) -> Int32
#endif

/// Owns one CrispEmbed context on a serial queue. Only encoded image/PDF
/// bytes and a verified model path cross the recognition boundary.
final class MailOcrWorker {
  private typealias Initialize = @convention(c) (UnsafePointer<CChar>, Int32) -> OpaquePointer?
  private typealias Recognize = @convention(c) (
    OpaquePointer, UnsafePointer<UInt8>, Int32, Int32, Int32, UnsafeMutablePointer<Int32>
  ) -> UnsafePointer<CChar>?
  private typealias SetLimit = @convention(c) (OpaquePointer, Int32) -> Void
  private typealias Free = @convention(c) (OpaquePointer) -> Void

  static let maxBytes = 8 * 1024 * 1024
  private static let longestSide = 1024
  private static let pdfLongestSide = 1536
  private static let maxTextUnits = 4096
  private static let pdfTextUnits = 16_384
  private let libraryPath: String?
  private var library: UnsafeMutableRawPointer?
  private var initialize: Initialize?
  private var recognize: Recognize?
  private var setLimit: SetLimit?
  private var free: Free?
  private var model: OpaquePointer?
  private var loadedPath: String?
  #if MAIL_OCR_HELPER
  private var lineModel: OpaquePointer?
  private var lineFiles: (String, String, Bool)?
  #endif

  init(frameworksPath: String? = Bundle.main.privateFrameworksPath) {
    libraryPath = frameworksPath.map {
      URL(fileURLWithPath: $0).appendingPathComponent("libcrispembed.dylib").path
    }
  }

  var available: Bool {
    #if arch(arm64)
      libraryPath.map { FileManager.default.fileExists(atPath: $0) } ?? false
    #else
      false
    #endif
  }

  private func openRuntime() -> Bool {
    if library != nil { return true }
    guard available, let libraryPath, let handle = dlopen(libraryPath, RTLD_NOW | RTLD_LOCAL) else {
      return false
    }
    guard let initSymbol = dlsym(handle, "crispembed_ocr_model_init"),
          let recognizeSymbol = dlsym(handle, "crispembed_ocr_model_recognize"),
          let limitSymbol = dlsym(handle, "crispembed_ocr_model_set_max_tokens"),
          let freeSymbol = dlsym(handle, "crispembed_ocr_model_free") else {
      dlclose(handle)
      return false
    }
    initialize = unsafeBitCast(initSymbol, to: Initialize.self)
    recognize = unsafeBitCast(recognizeSymbol, to: Recognize.self)
    setLimit = unsafeBitCast(limitSymbol, to: SetLimit.self)
    free = unsafeBitCast(freeSymbol, to: Free.self)
    library = handle
    return true
  }

  func unload() {
    if let model { free?(model) }
    model = nil
    loadedPath = nil
    #if MAIL_OCR_HELPER
    if let lineModel { lineOcrFree(lineModel) }
    lineModel = nil
    lineFiles = nil
    #endif
  }

  deinit {
    unload()
    if let library { dlclose(library) }
  }

  private func loadModel(_ path: String) -> OpaquePointer? {
    if loadedPath == path { return model }
    unload()
    guard openRuntime(), let initialize else { return nil }
    model = path.withCString { initialize($0, 2) }
    if let model {
      loadedPath = path
      setLimit?(model, 512)
    }
    return model
  }

  func text(from bytes: Data, pdf: Bool, modelPath: String,
            detectorPath: String? = nil, tesseract: Bool = false,
            visualRtl: Bool = false) -> String? {
    guard !bytes.isEmpty, bytes.count <= Self.maxBytes else { return nil }
    if pdf {
      guard let provider = CGDataProvider(data: bytes as CFData),
            let document = CGPDFDocument(provider),
            !document.isEncrypted, document.numberOfPages > 0 else { return nil }
      let textDocument = PDFDocument(data: bytes)
      var pages: [String] = []
      for index in 1...min(3, document.numberOfPages) {
        if let pageText = Self.embeddedText(textDocument?.page(at: index - 1)) {
          pages.append(pageText)
        } else if let page = document.page(at: index),
                  let image = Self.rasterize(page),
                  let pageText = text(from: image, modelPath: modelPath,
                                      detectorPath: detectorPath, tesseract: tesseract,
                                      visualRtl: visualRtl) {
          pages.append(pageText)
        }
        if pages.reduce(0, { $0 + $1.utf16.count }) >= Self.maxTextUnits { break }
      }
      return Self.bounded(pages.joined(separator: "\n"))
    }

    let options = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithData(bytes as CFData, options),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options)
            as? [CFString: Any],
          let width = properties[kCGImagePropertyPixelWidth] as? Int,
          let height = properties[kCGImagePropertyPixelHeight] as? Int,
          width > 0, height > 0, width <= 12_000, height <= 12_000,
          width * height <= 40_000_000,
          let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.longestSide,
          ] as CFDictionary) else { return nil }
    return text(from: thumbnail, modelPath: modelPath,
                detectorPath: detectorPath, tesseract: tesseract, visualRtl: visualRtl)
  }

  func pdfPage(at path: String, index: Int, modelPath: String, detectorPath: String?,
               tesseract: Bool, visualRtl: Bool, forceRaster: Bool) -> PdfOcrPageResponse? {
    let url = URL(fileURLWithPath: path)
    guard index >= 0, let document = CGPDFDocument(url as CFURL),
          !document.isEncrypted, index < document.numberOfPages,
          let page = document.page(at: index + 1) else { return nil }
    let existing = PDFDocument(url: url)?.page(at: index)
    if !forceRaster, let text = Self.embeddedText(existing, limit: Self.pdfTextUnits) {
      return PdfOcrPageResponse(text: text, lines: [])
    }
    // Keep higher resolution for line-based recognition. Document models
    // already rescale input internally and retain the established bound.
    let side = detectorPath == nil ? Self.longestSide : Self.pdfLongestSide
    let recognized = RasterOcrLines()
    if let image = Self.rasterize(page, longestSide: side, maxScale: 3),
       let scanned = text(from: image, modelPath: modelPath, detectorPath: detectorPath,
                          tesseract: tesseract, visualRtl: visualRtl,
                          pdfPage: true, lines: recognized) {
      let size = CGRect(x: 0, y: 0, width: image.width, height: image.height)
      let inverse = page.getDrawingTransform(.cropBox, rect: size, rotate: 0,
                                             preserveAspectRatio: true).inverted()
      let hasExistingText = existing?.string?.isEmpty == false
      let order = Self.readingOrder(recognized.entries.map(\.bounds), rightToLeft: visualRtl)
      var transcript: [String] = []
      let lines = order.compactMap { index -> PdfOcrPositionedLine? in
        let line = recognized.entries[index]
        guard let text = Self.normalizeLine(line.text, visualRtl: tesseract && visualRtl) else {
          return nil
        }
        transcript.append(text)
        let bounds = line.bounds
        let raster = CGRect(x: bounds.minX, y: size.height - bounds.maxY,
                            width: bounds.width, height: bounds.height)
        if hasExistingText,
           let text = existing?.selection(for: raster.applying(inverse))?.string,
           text.unicodeScalars.contains(where: CharacterSet.alphanumerics.contains) {
          return nil
        }
        let quad = line.points.map {
          CGPoint(x: $0.x, y: size.height - $0.y).applying(inverse)
        }
        func baseline(_ top: CGPoint, _ bottom: CGPoint) -> CGPoint {
          CGPoint(x: bottom.x + (top.x - bottom.x) * 0.15,
                  y: bottom.y + (top.y - bottom.y) * 0.15)
        }
        let start = baseline(quad[0], quad[3])
        let end = baseline(quad[1], quad[2])
        return PdfOcrPositionedLine(text: text, x: start.x, y: start.y,
                                    dx: end.x - start.x, dy: end.y - start.y,
                                    height: hypot(quad[0].x - start.x, quad[0].y - start.y),
                                    words: visualRtl ? nil : line.words)
      }
      let orderedText = Self.bounded(transcript.joined(separator: "\n"), limit: Self.pdfTextUnits)
      return PdfOcrPageResponse(text: orderedText ?? scanned, lines: lines)
    }
    guard let text = existing?.string,
          let bounded = Self.bounded(text, limit: Self.pdfTextUnits) else { return nil }
    return PdfOcrPageResponse(text: bounded, lines: [])
  }

  /// Resolve inter-word gaps against the rectified line image actually read
  /// by the recognizer. An ambiguous image keeps the whole-line placement.
  static func wordRanges(text: String, pixels: UnsafePointer<UInt8>,
                         width: Int, height: Int, pad: Int) -> [PdfOcrWordRange]? {
    let words = text.split(whereSeparator: \.isWhitespace)
    guard words.count > 1, words.count <= 64,
          width > 2 * pad + 4, height > 2 * pad + 4,
          !text.unicodeScalars.contains(where: {
            (0x0590...0x08ff).contains($0.value) || (0xfb1d...0xfeff).contains($0.value)
          }) else { return nil }
    let columns = pad..<(width - pad)
    let rows = pad..<(height - pad)
    func gray(_ x: Int, _ y: Int) -> Int {
      let offset = (y * width + x) * 3
      return (Int(pixels[offset]) * 77 + Int(pixels[offset + 1]) * 150
              + Int(pixels[offset + 2]) * 29) >> 8
    }
    var low = 255
    var high = 0
    for y in rows {
      for x in columns {
        let value = gray(x, y)
        low = min(low, value)
        high = max(high, value)
      }
    }
    guard high - low >= 45 else { return nil }
    let threshold = (low + high) / 2
    var ink: [Int] = []
    let minimumInk = max(1, rows.count / 20)
    for x in columns {
      var count = 0
      for y in rows where gray(x, y) <= threshold {
        count += 1
        if count == minimumInk {
          ink.append(x)
          break
        }
      }
    }
    guard let first = ink.first, let last = ink.last, first < last else { return nil }
    let minimumGap = max(2, rows.count / 12)
    let gaps = zip(ink, ink.dropFirst())
      .compactMap { left, right in right - left > minimumGap ? ((left + 1)..<right) : nil }
      .sorted { $0.count > $1.count }
    let needed = words.count - 1
    guard gaps.count >= needed,
          gaps.count == needed || Double(gaps[needed - 1].count) >= Double(gaps[needed].count) * 1.25
    else { return nil }
    let chosen = gaps.prefix(needed).sorted { $0.lowerBound < $1.lowerBound }
    let starts = [first] + chosen.map(\.upperBound)
    let ends = chosen.map(\.lowerBound) + [last + 1]
    let pixelsPerUnit = Double(max(1, columns.count - 1))
    var ranges: [PdfOcrWordRange] = []
    for (index, word) in words.enumerated() {
      let perCharacter = Double(ends[index] - starts[index]) / Double(word.count)
      guard perCharacter >= Double(rows.count) * 0.08,
            perCharacter <= Double(rows.count) * 1.5 else { return nil }
      ranges.append(.init(start: Double(starts[index] - pad) / pixelsPerUnit,
                          end: min(1, Double(ends[index] - pad) / pixelsPerUnit)))
    }
    return ranges
  }

  /// A clear gutter between overlapping columns takes precedence over row
  /// order. Full-width headings and footers may surround the column band.
  static func readingOrder(_ bounds: [CGRect], rightToLeft: Bool) -> [Int] {
    func topDown(_ indices: [Int]) -> [Int] {
      let sorted = indices.sorted {
        if bounds[$0].midY != bounds[$1].midY { return bounds[$0].midY < bounds[$1].midY }
        return $0 < $1
      }
      func horizontal(_ first: Int, _ second: Int) -> Bool {
        if bounds[first].midX == bounds[second].midX { return first < second }
        return rightToLeft ? bounds[first].midX > bounds[second].midX
                           : bounds[first].midX < bounds[second].midX
      }
      var output: [Int] = []
      var row: [Int] = []
      for index in sorted {
        let current = bounds[index]
        if let last = row.last {
          let previous = bounds[last]
          let overlap = previous.maxY - current.minY
          let intersects = row.contains {
            bounds[$0].minX < current.maxX && bounds[$0].maxX > current.minX
          }
          if overlap < min(previous.height, current.height) * 0.45 || intersects {
            output.append(contentsOf: row.sorted(by: horizontal))
            row.removeAll(keepingCapacity: true)
          }
        }
        row.append(index)
      }
      output.append(contentsOf: row.sorted(by: horizontal))
      return output
    }
    let rows = topDown(Array(bounds.indices))
    guard bounds.count >= 6 else { return rows }
    let heights = bounds.map(\.height).sorted()
    let lineHeight = max(1, heights[heights.count / 2])
    let edges = Array(Set(bounds.flatMap { [$0.minX, $0.maxX] })).sorted()
    var best: (score: CGFloat, order: [Int])?
    for (a, b) in zip(edges, edges.dropFirst()) {
      let cut = (a + b) / 2
      let left = rows.filter { bounds[$0].maxX <= cut }
      let right = rows.filter { bounds[$0].minX >= cut }
      guard left.count >= 3, right.count >= 3 else { continue }
      let leftEnd = left.map { bounds[$0].maxX }.max()!
      let rightStart = right.map { bounds[$0].minX }.min()!
      let gap = rightStart - leftEnd
      guard gap >= max(10, lineHeight * 0.85) else { continue }
      let begin = max(left.map { bounds[$0].minY }.min()!, right.map { bounds[$0].minY }.min()!)
      let end = min(left.map { bounds[$0].maxY }.max()!, right.map { bounds[$0].maxY }.max()!)
      guard end - begin >= lineHeight * 2 else { continue }
      let spanning = rows.filter { bounds[$0].minX < cut && bounds[$0].maxX > cut }
      let headings = spanning.filter { bounds[$0].maxY <= begin }
      let footers = spanning.filter { bounds[$0].minY >= end }
      guard headings.count + footers.count == spanning.count else { continue }
      let score = gap * CGFloat(min(left.count, right.count))
      if best.map({ score > $0.score }) ?? true {
        best = (score, headings + (rightToLeft ? right + left : left + right) + footers)
      }
    }
    return best?.order ?? rows
  }

  private static func embeddedText(_ page: PDFPage?, limit: Int = maxTextUnits) -> String? {
    guard let text = page?.string else { return nil }
    let prefix = String(text.unicodeScalars.prefix(limit))
    var readable = 0
    // A short page number or repeated replacement glyph should still allow OCR.
    for scalar in prefix.unicodeScalars where CharacterSet.alphanumerics.contains(scalar) {
      readable += 1
      if readable == 24 { return bounded(prefix, limit: limit) }
    }
    return nil
  }

  private static func rasterize(_ page: CGPDFPage, longestSide: Int = longestSide,
                                maxScale: CGFloat = 1.5) -> CGImage? {
    let box = page.getBoxRect(.cropBox)
    let rotated = !page.rotationAngle.isMultiple(of: 180)
    let width = rotated ? box.height : box.width
    let height = rotated ? box.width : box.height
    guard width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }
    let longest = max(width, height)
    let scale = min(maxScale, CGFloat(longestSide) / longest)
    let size = CGRect(
      x: 0, y: 0,
      width: max(1, (width * scale).rounded()),
      height: max(1, (height * scale).rounded()))
    guard let context = bitmap(width: Int(size.width), height: Int(size.height)) else {
      return nil
    }
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(size)
    context.concatenate(page.getDrawingTransform(.cropBox, rect: size, rotate: 0,
                                                  preserveAspectRatio: true))
    context.drawPDFPage(page)
    return context.makeImage()
  }

  private static func bitmap(width: Int, height: Int) -> CGContext? {
    CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue |
                          CGBitmapInfo.byteOrder32Big.rawValue)
  }

  private func text(from image: CGImage, modelPath: String,
                    detectorPath: String?, tesseract: Bool, visualRtl: Bool,
                    pdfPage: Bool = false, lines: RasterOcrLines? = nil) -> String? {
    let side = pdfPage ? Self.pdfLongestSide : Self.longestSide
    let limit = pdfPage ? Self.pdfTextUnits : Self.maxTextUnits
    guard image.width <= side, image.height <= side,
          let bitmap = Self.bitmap(width: image.width, height: image.height) else { return nil }
    let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    bitmap.setFillColor(gray: 1, alpha: 1)
    bitmap.fill(rect)
    bitmap.draw(image, in: rect)
    guard let pixels = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    var length: Int32 = 0
    let width = Int32(image.width), height = Int32(image.height)
    let output: UnsafePointer<CChar>?
    if let detectorPath {
      #if MAIL_OCR_HELPER
      let files = (detectorPath, modelPath, tesseract)
      if lineFiles.map({ $0 != files }) ?? true {
        unload()
        lineModel = detectorPath.withCString { detector in
          modelPath.withCString { lineOcrInit(detector, $0, tesseract ? 1 : 0) }
        }
        if lineModel != nil { lineFiles = files }
      }
      guard let lineModel else { return nil }
      output = lineOcrRecognize(lineModel, pixels, width, height, pdfPage ? 1 : 0, &length,
                                lines == nil ? nil : collectOcrLine,
                                lines.map { Unmanaged.passUnretained($0).toOpaque() })
      #else
      _ = detectorPath
      return nil
      #endif
    } else {
      guard let model = loadModel(modelPath), let recognize else { return nil }
      output = recognize(model, pixels, width, height, 4, &length)
    }
    guard let text = output, length > 0, length <= 65_536 else { return nil }
    let buffer = UnsafeRawBufferPointer(start: text, count: Int(length))
    let decoded = String(decoding: buffer, as: UTF8.self)
    if visualRtl && tesseract {
      return Self.bounded(decoded.split(separator: "\n").compactMap { line in
        Self.normalizeLine(String(line), visualRtl: true)
      }.joined(separator: "\n"), limit: limit)
    }
    return Self.bounded(decoded, limit: limit)
  }

  private static func normalizeLine(_ value: String, visualRtl: Bool) -> String? {
    #if MAIL_OCR_HELPER
    if visualRtl {
      let input = Array(value.precomposedStringWithCompatibilityMapping.utf16)
      guard !input.isEmpty else { return nil }
      var reordered = [UInt16](repeating: 0, count: input.count * 3 + 8)
      let count = logicalRtl(input, Int32(input.count), &reordered, Int32(reordered.count))
      guard count > 0 else { return nil }
      return bounded(String(decoding: reordered.prefix(Int(count)), as: UTF16.self))
    }
    #endif
    return bounded(value)
  }

  private static func bounded(_ value: String, limit: Int = maxTextUnits) -> String? {
    let normalized = value.replacingOccurrences(of: "\0", with: "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if normalized.isEmpty { return nil }
    var prefix = String()
    var units = 0
    for scalar in normalized.unicodeScalars {
      units += scalar.value <= 0xffff ? 1 : 2
      if units > limit { break }
      prefix.unicodeScalars.append(scalar)
    }
    return prefix
  }
}
