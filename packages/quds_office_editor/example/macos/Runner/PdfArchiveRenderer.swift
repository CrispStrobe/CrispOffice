import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Renders one visible PDF page without involving a window or view.
enum PdfArchiveRenderer {
  enum Failure: String, Error {
    case invalidRequest = "pdf_archive_invalid_request"
    case invalidDocument = "pdf_archive_invalid_document"
    case encrypted = "pdf_archive_encrypted"
    case invalidPage = "pdf_archive_invalid_page"
    case rendering = "pdf_archive_rendering_failed"
  }

  static func renderPage(at path: String, pageIndex: Int, dpi: Double = 150)
    throws -> (png: Data, width: Double, height: Double, pageCount: Int) {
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
    return (png as Data, width, height, pageCount)
  }
}
