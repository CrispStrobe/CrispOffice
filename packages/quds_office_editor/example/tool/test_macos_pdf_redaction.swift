// Run from the example directory on macOS.
// xcrun swiftc macos/Runner/PdfArchiveRenderer.swift tool/test_macos_pdf_redaction.swift -o <test-binary>
// Run <test-binary> with an optional absolute path to the encrypted PDF fixture.
import CoreGraphics
import Foundation
import ImageIO

@main
struct PdfRedactionRasterTest {
  private static let crop = CGRect(x: 17, y: 31, width: 80, height: 60)

  private struct Pixels {
    let width: Int
    let height: Int
    let data: [UInt8]

    init(_ png: Data) {
      let image = CGImageSourceCreateImageAtIndex(
        CGImageSourceCreateWithData(png as CFData, nil)!, 0, nil
      )!
      width = image.width
      height = image.height
      let pixelCount = width * height
      let bytesPerRow = width * 4
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
      )!
      context.setBlendMode(.copy)
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
      data = Array(UnsafeBufferPointer(start: bytes, count: pixelCount * 4))
    }

    func color(_ x: Int, _ y: Int) -> [UInt8] {
      let start = (y * width + x) * 4
      return Array(data[start..<(start + 3)])
    }
  }

  private static func source(rotation: Int, unit: Double = 1,
                             annotations: [String] = []) -> Data {
    let content = """
      1 0 0 rg 0 0 120 130 re f
      0 1 0 rg 18 80 7 9 re f
      0 0 1 rg 75 34 8 7 re f
      1 1 1 rg BT /F1 6 Tf 30 72 Td (Private fixture text) Tj ET
      """
    let ids = annotations.indices.map { "\($0 + 6) 0 R" }.joined(separator: " ")
    let objects = [
      "<< /Type /Catalog /Pages 2 0 R /PageLabels << /Nums [0 << /P (Private label) >>] >> >>",
      "<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
      """
      << /Type /Page /Parent 2 0 R /MediaBox [0 0 120 130] /CropBox [17 31 97 91]
      /Rotate \(rotation) /UserUnit \(unit) /Resources << /Font << /F1 4 0 R >> >>
      /Contents 5 0 R /Annots [\(ids)] >>
      """,
      "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
      "<< /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream",
    ] + annotations
    var data = Data("%PDF-1.7\n".utf8)
    var offsets: [Int] = [0]
    for (index, object) in objects.enumerated() {
      offsets.append(data.count)
      data.append(contentsOf: "\(index + 1) 0 obj\n\(object)\nendobj\n".utf8)
    }
    let xref = data.count
    data.append(contentsOf: "xref\n0 \(offsets.count)\n0000000000 65535 f \n".utf8)
    for offset in offsets.dropFirst() {
      data.append(contentsOf: String(format: "%010d 00000 n \n", offset).utf8)
    }
    data.append(contentsOf: "trailer\n<< /Size \(offsets.count) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n".utf8)
    return data
  }

  private static func outputBounds(_ rect: CGRect, rotation: Int, pixels: Pixels) -> CGRect {
    let rotated: CGRect
    switch rotation {
    case 90:
      rotated = CGRect(x: crop.height - rect.maxY, y: rect.minX,
                       width: rect.height, height: rect.width)
    case 180:
      rotated = CGRect(x: crop.width - rect.maxX, y: crop.height - rect.maxY,
                       width: rect.width, height: rect.height)
    case 270:
      rotated = CGRect(x: rect.minY, y: crop.width - rect.maxX,
                       width: rect.height, height: rect.width)
    default:
      rotated = rect
    }
    let swap = rotation == 90 || rotation == 270
    return rotated.applying(CGAffineTransform(
      scaleX: CGFloat(pixels.width) / (swap ? crop.height : crop.width),
      y: CGFloat(pixels.height) / (swap ? crop.width : crop.height)
    )).integral
  }

  private static func assertMasks(_ decoded: Pixels, baseline: Pixels,
                                  masks: [CGRect], rotation: Int) {
    precondition(decoded.width == baseline.width && decoded.height == baseline.height)
    let available = masks.map { outputBounds($0, rotation: rotation, pixels: decoded) }
    for y in 0..<decoded.height {
      for x in 0..<decoded.width {
        let point = CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)
        let expected = available.contains(where: { $0.contains(point) })
        let actual = decoded.color(x, y)
        precondition(actual == (expected ? [0, 0, 0] : baseline.color(x, y)),
                     "Incorrect raster pixel (\(x), \(y)) at rotation \(rotation) degrees")
      }
    }
  }

  private static func requireFailure<T>(_ expected: PdfArchiveRenderer.Failure,
                                        _ expression: @autoclosure () throws -> T) {
    do {
      _ = try expression()
      preconditionFailure("Expected \(expected)")
    } catch {
      precondition(error as? PdfArchiveRenderer.Failure == expected, "Unexpected error \(error)")
    }
  }

  static func main() throws {
    let staging = FileManager.default.temporaryDirectory
      .appendingPathComponent("pdf-redaction-test-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: staging) }
    let path = staging.appendingPathComponent("fixture.pdf")
    let explicit = CGRect(x: 12.31, y: 8.29, width: 23.07, height: 17.93)
    let annotationRect = CGRect(x: 48, y: 25, width: 12, height: 11)
    let quadA = CGRect(x: 41, y: 39, width: 5, height: 4)
    let quadB = CGRect(x: 59, y: 44, width: 8, height: 9)
    let annots = [
      """
      << /Type /Annot /Subtype /Redact /Rect [65 55 77 66] /F 2
      /OverlayText (Private annotation payload) >>
      """,
      """
      << /Type /Annot /Subtype /Redact /Rect [58 38 84 52]
      /QuadPoints [58 52 63 52 58 48 63 48 76 47 84 47 76 38 84 38] >>
      """,
    ]

    for rotation in [0, 90, 180, 270] {
      for unit in [1.0, 1.5] {
        try source(rotation: rotation, unit: unit).write(to: path)
        let clean = try PdfArchiveRenderer.renderRedactedPage(
          at: path.path, pageIndex: 0, dpi: 90, regions: [])
        let ordinary = try PdfArchiveRenderer.renderPage(at: path.path, pageIndex: 0, includeText: true)
        precondition(clean.maskCount == 0 && clean.pageCount == 1)
        precondition(ordinary.label == "Private label")
        precondition(ordinary.textLines.map(\.text).joined().contains("Private fixture text"))
        try source(rotation: rotation, unit: unit, annotations: annots).write(to: path)
        let marked = try PdfArchiveRenderer.renderRedactedPage(
          at: path.path, pageIndex: 0, dpi: 90, regions: [explicit])
        precondition(marked.pageCount == 1 && marked.maskCount == 4)
        let swap = rotation == 90 || rotation == 270
        precondition(marked.width == unit * (swap ? crop.height : crop.width))
        precondition(marked.height == unit * (swap ? crop.width : crop.height))
        precondition(marked.geometry["rotation"] as? Int == rotation)
        precondition(marked.geometry["cropX"] as? CGFloat == crop.minX)
        precondition(marked.geometry["cropY"] as? CGFloat == crop.minY)
        precondition(marked.geometry["cropWidth"] as? CGFloat == crop.width)
        precondition(marked.geometry["cropHeight"] as? CGFloat == crop.height)
        let maskedPixels = Pixels(marked.png)
        precondition(maskedPixels.width == Int((marked.width * 1.25).rounded()))
        precondition(maskedPixels.height == Int((marked.height * 1.25).rounded()))
        assertMasks(maskedPixels, baseline: Pixels(clean.png),
                    masks: [explicit, annotationRect, quadA, quadB], rotation: rotation)
      }
    }

    try source(rotation: 0).write(to: path)
    let edge = CGRect(x: 0, y: 0, width: crop.width, height: crop.height)
    let completelyMasked = Pixels(try PdfArchiveRenderer.renderRedactedPage(
      at: path.path, pageIndex: 0, regions: [edge, explicit]).png)
    for y in 0..<completelyMasked.height {
      for x in 0..<completelyMasked.width {
        precondition(completelyMasked.color(x, y) == [0, 0, 0])
      }
    }

    try source(rotation: 0, annotations: [
      "<< /Type /Annot /Subtype /Square /Rect [20 35 45 45] /C [0 0 0] /IC [1 1 1] /BS << /W 2 >> >>",
      "<< /Type /Annot /Subtype /Link /Rect [75 35 84 45] /A << /S /URI /URI (https://example.test/) >> >>",
    ]).write(to: path)
    let ordinaryWithAnnotations = try PdfArchiveRenderer.renderPage(
      at: path.path, pageIndex: 0, dpi: 90, includeLinks: true)
    let annotatedPixels = Pixels(ordinaryWithAnnotations.png)
    let redactedWithoutAnnotations = Pixels(try PdfArchiveRenderer.renderRedactedPage(
      at: path.path, pageIndex: 0, dpi: 90, regions: []).png)
    precondition(ordinaryWithAnnotations.links.count == 1)
    precondition(annotatedPixels.color(15, 64) != redactedWithoutAnnotations.color(15, 64))

    let fields = ["x": 1.5, "y": 2.5, "width": 3.5, "height": 4.5]
    precondition(try! PdfArchiveRenderer.redactionRegions(from: [fields]) == [
      CGRect(x: 1.5, y: 2.5, width: 3.5, height: 4.5)
    ])
    requireFailure(.invalidRequest, try PdfArchiveRenderer.redactionRegions(from: nil))
    requireFailure(.invalidRequest, try PdfArchiveRenderer.redactionRegions(from: [
      ["x": true, "y": 2.0, "width": 3.0, "height": 4.0] as [String: Any]
    ]))
    requireFailure(.invalidRequest, try PdfArchiveRenderer.redactionRegions(from: [
      ["x": 0.0, "y": Double.nan, "width": 3.0, "height": 4.0]
    ]))
    requireFailure(.invalidRequest, try PdfArchiveRenderer.redactionRegions(from: [
      ["x": 0.0, "y": 0.0, "width": Double.infinity, "height": 4.0]
    ]))
    requireFailure(.invalidRequest, try PdfArchiveRenderer.redactionRegions(from: [
      ["x": 0.0, "y": 0.0, "width": -3.0, "height": 4.0]
    ]))
    requireFailure(.invalidRequest, try PdfArchiveRenderer.redactionRegions(from:
      Array(repeating: fields, count: 4097)))
    requireFailure(.invalidRequest, try PdfArchiveRenderer.renderRedactedPage(
      at: path.path, pageIndex: 0, regions: [CGRect(x: -1, y: 2, width: 3, height: 5)]))
    requireFailure(.invalidRequest, try PdfArchiveRenderer.renderRedactedPage(
      at: path.path, pageIndex: 0, regions: [CGRect(x: 79, y: 2, width: 3, height: 5)]))
    requireFailure(.invalidPage, try PdfArchiveRenderer.renderRedactedPage(
      at: path.path, pageIndex: 1, regions: []))
    requireFailure(.invalidRequest, try PdfArchiveRenderer.renderRedactedPage(
      at: path.path, pageIndex: 0, dpi: .infinity, regions: []))

    try source(rotation: 0, annotations: [
      "<< /Type /Annot /Subtype /Redact /Rect [19 50 39 61] /QuadPoints [19 50 39] >>",
    ]).write(to: path)
    requireFailure(.invalidPage, try PdfArchiveRenderer.renderRedactedPage(
      at: path.path, pageIndex: 0, regions: []))

    if let encrypted = CommandLine.arguments.dropFirst().first {
      requireFailure(.encrypted, try PdfArchiveRenderer.renderRedactedPage(
        at: encrypted, pageIndex: 0, regions: []))
    }
    print("Native redaction raster checks passed for four rotations, two user units, imported marks, and invalid requests.")
  }
}
