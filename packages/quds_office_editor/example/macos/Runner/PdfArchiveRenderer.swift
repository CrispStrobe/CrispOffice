import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Reads and renders PDF content without involving a window or view.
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

  struct Link {
    enum Target {
      case uri(URL)
      case page(index: Int, point: CGPoint?)
    }

    let bounds: CGRect
    let target: Target

    var channelValue: [String: Any] {
      var value: [String: Any] = [
        "x": bounds.minX, "y": bounds.minY, "width": bounds.width, "height": bounds.height
      ]
      switch target {
      case .uri(let url):
        value["uri"] = url.absoluteString
      case .page(let index, let point):
        value["pageIndex"] = index
        if let point {
          value["targetX"] = point.x
          value["targetY"] = point.y
        }
      }
      return value
    }
  }

  struct Outline {
    let title: String
    let pageIndex: Int?
    let target: CGPoint?
    let isOpen: Bool
    let children: [Outline]

    var channelValue: [String: Any] {
      var value: [String: Any] = ["title": title, "children": children.map(\.channelValue)]
      if let pageIndex { value["pageIndex"] = pageIndex }
      if let target {
        value["targetX"] = target.x
        value["targetY"] = target.y
      }
      if !children.isEmpty { value["isOpen"] = isOpen }
      return value
    }
  }

  private struct PageGeometry {
    let crop: CGRect
    let boxWidth: CGFloat
    let boxHeight: CGFloat
    let unit: CGFloat
    let rotation: Int

    var width: CGFloat { boxWidth * unit }
    var height: CGFloat { boxHeight * unit }
    var channelValue: [String: Any] {
      [
        "cropX": crop.minX, "cropY": crop.minY, "cropWidth": crop.width,
        "cropHeight": crop.height, "rotation": rotation
      ]
    }

    init(_ page: PDFPage) throws {
      crop = page.bounds(for: .cropBox)
      rotation = (page.rotation % 360 + 360) % 360
      let rotated = !rotation.isMultiple(of: 180)
      boxWidth = rotated ? crop.height : crop.width
      boxHeight = rotated ? crop.width : crop.height
      // PDFKit draws and reports bounds in source user space even when a
      // page specifies a different physical size for one user-space unit.
      var explicitUnit: CGFloat = 1
      if let dictionary = page.pageRef?.dictionary {
        CGPDFDictionaryGetNumber(dictionary, "UserUnit", &explicitUnit)
      }
      unit = explicitUnit
      guard crop.minX.isFinite, crop.minY.isFinite, crop.maxX.isFinite, crop.maxY.isFinite,
            unit.isFinite, unit > 0, width.isFinite, height.isFinite, width > 0, height > 0 else {
        throw Failure.invalidPage
      }
    }
  }

  private static let wordsPattern = try! NSRegularExpression(pattern: "\\S+")
  private static let outlineDepthLimit = 32
  private static let outlineItemLimit = 4096
  private static let redactionRegionLimit = 4096

  private struct Raster {
    let context: CGContext
    let width: Int
    let height: Int
    let scaleX: CGFloat
    let scaleY: CGFloat

    var bounds: CGRect { CGRect(x: 0, y: 0, width: width, height: height) }

    init(geometry: PageGeometry, dpi: Double) throws {
      let scale = min(dpi / 72, 4096 / max(geometry.width, geometry.height))
      width = max(1, Int((geometry.width * scale).rounded()))
      height = max(1, Int((geometry.height * scale).rounded()))
      scaleX = CGFloat(width) / geometry.boxWidth
      scaleY = CGFloat(height) / geometry.boxHeight
      guard scaleX.isFinite && scaleY.isFinite else { throw Failure.invalidPage }
      guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
              data: nil, width: width, height: height, bitsPerComponent: 8,
              bytesPerRow: width * 4, space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue |
                CGBitmapInfo.byteOrder32Big.rawValue
            ) else { throw Failure.rendering }
      self.context = context
    }

    func draw(_ page: PDFPage, annotations: Bool) {
      context.saveGState()
      defer { context.restoreGState() }
      context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
      context.fill(bounds)
      context.scaleBy(x: scaleX, y: scaleY)
      page.displaysAnnotations = annotations
      page.draw(with: .cropBox, to: context)
    }

    func png() throws -> Data {
      let png = NSMutableData()
      guard let image = context.makeImage(),
            let encoder = CGImageDestinationCreateWithData(
              png, UTType.png.identifier as CFString, 1, nil
            ) else { throw Failure.rendering }
      CGImageDestinationAddImage(encoder, image, nil)
      guard CGImageDestinationFinalize(encoder) else { throw Failure.rendering }
      return png as Data
    }
  }

  enum Failure: String, Error {
    case invalidRequest = "pdf_archive_invalid_request"
    case invalidDocument = "pdf_archive_invalid_document"
    case encrypted = "pdf_archive_encrypted"
    case invalidPage = "pdf_archive_invalid_page"
    case rendering = "pdf_archive_rendering_failed"
  }

  static func renderPage(at path: String, pageIndex: Int, dpi: Double = 150,
                         includeText: Bool = false, includeLinks: Bool = false)
    throws -> (png: Data, width: Double, height: Double, pageCount: Int,
              textLines: [TextLine], links: [Link], label: String?) {
    guard pageIndex >= 0, (72...600).contains(dpi) else { throw Failure.invalidRequest }
    let document = try openDocument(at: path)
    let pageCount = document.pageCount
    guard pageIndex < pageCount, let page = document.page(at: pageIndex) else {
      throw Failure.invalidPage
    }

    // PDFKit draws relative to the selected box origin and applies page
    // rotation. Report the resulting page dimensions in points, independent
    // of rounding or reducing the image's sampling resolution.
    let geometry = try PageGeometry(page)
    let raster = try Raster(geometry: geometry, dpi: dpi)
    let context = raster.context
    let transform = includeText || includeLinks ? cropTransform(for: page, in: context) : .identity
    let annotations = includeText || includeLinks ? page.annotations : []
    let redactions = annotations.compactMap { annotation -> CGRect? in
      annotation.type?.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == "Redact"
        ? annotation.bounds : nil
    }
    let textLines = includeText
      ? selectableText(in: page, crop: geometry.crop, transform: transform, unit: geometry.unit,
                       excluding: redactions) : []
    let links = includeLinks
      ? archiveLinks(in: annotations, excluding: redactions, document: document, geometry: geometry,
                     transform: transform, context: context) : []
    raster.draw(page, annotations: true)
    // PDFKit supplies physical numbering even when there is no PageLabels
    // tree. Leave equivalent defaults implicit and preserve explicit blanks.
    let label = page.label
    return (try raster.png(), geometry.width, geometry.height, pageCount, textLines, links,
            label == String(pageIndex + 1) ? nil : label)
  }

  /// Validates the wire representation before it reaches the PDF worker.
  static func redactionRegions(from payload: Any?) throws -> [CGRect] {
    guard let rows = payload as? [[String: Any]], rows.count <= redactionRegionLimit else {
      throw Failure.invalidRequest
    }
    func number(_ value: Any?) throws -> Double {
      guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
            number.doubleValue.isFinite else { throw Failure.invalidRequest }
      return number.doubleValue
    }
    return try rows.map { row in
      guard row.count == 4 else { throw Failure.invalidRequest }
      let rect = try CGRect(x: number(row["x"]), y: number(row["y"]),
                            width: number(row["width"]), height: number(row["height"]))
      guard validRectangle(rect) else { throw Failure.invalidRequest }
      return rect
    }
  }

  struct RedactedRaster {
    let png: Data
    let width: Double
    let height: Double
    let pageCount: Int
    let maskCount: Int
    let geometry: [String: Any]
  }

  /// The result contains only pixels and non-content dimensions.
  static func renderRedactedPage(at path: String, pageIndex: Int, dpi: Double = 150,
                                 regions: [CGRect]) throws -> RedactedRaster {
    guard pageIndex >= 0, (72...600).contains(dpi), regions.count <= redactionRegionLimit
      else { throw Failure.invalidRequest }
    let document = try openDocument(at: path)
    let pageCount = document.pageCount
    guard pageIndex < pageCount, let page = document.page(at: pageIndex) else {
      throw Failure.invalidPage
    }
    let geometry = try PageGeometry(page)
    guard geometry.rotation.isMultiple(of: 90) else { throw Failure.invalidPage }
    let crop = geometry.crop
    let tolerance = 0.000001
    var masks = try regions.map { input -> CGRect in
      guard validRectangle(input),
            input.minX >= -tolerance, input.minY >= -tolerance,
            input.maxX <= crop.width + tolerance, input.maxY <= crop.height + tolerance else {
        throw Failure.invalidRequest
      }
      let raw = CGRect(x: crop.minX + input.minX, y: crop.maxY - input.maxY,
                       width: input.width, height: input.height)
      let mask = raw.intersection(crop)
      guard validRectangle(mask) else { throw Failure.invalidRequest }
      return mask
    }
    masks.append(contentsOf: try importedRedactionMasks(on: page, crop: crop))
    let raster = try Raster(geometry: geometry, dpi: dpi)
    let context = raster.context
    let pixelMasks: [CGRect]
    context.saveGState()
    do {
      defer { context.restoreGState() }
      context.scaleBy(x: raster.scaleX, y: raster.scaleY)
      page.transform(context, for: .cropBox)
      let renderedCrop = context.convertToDeviceSpace(crop)
      let pixelTolerance = 0.00001
      guard validRectangle(renderedCrop),
            abs(renderedCrop.minX) <= pixelTolerance,
            abs(renderedCrop.minY) <= pixelTolerance,
            abs(renderedCrop.maxX - raster.bounds.maxX) <= pixelTolerance,
            abs(renderedCrop.maxY - raster.bounds.maxY) <= pixelTolerance else {
        throw Failure.invalidPage
      }
      pixelMasks = try masks.map { mask in
        let pixels = context.convertToDeviceSpace(mask)
        guard validRectangle(pixels) else { throw Failure.invalidPage }
        let rounded = pixels.integral.intersection(raster.bounds)
        guard validRectangle(rounded) else { throw Failure.invalidPage }
        return rounded
      }
    }
    raster.draw(page, annotations: false)
    // The source is no longer being drawn and its graphics state has been
    // restored. Every touched device pixel is replaced with opaque black.
    context.setBlendMode(.copy)
    context.setShouldAntialias(false)
    context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
    for rect in pixelMasks { context.fill(context.convertToUserSpace(rect)) }
    return RedactedRaster(png: try raster.png(), width: geometry.width,
                          height: geometry.height, pageCount: pageCount,
                          maskCount: pixelMasks.count, geometry: geometry.channelValue)
  }

  private static func validRectangle(_ rect: CGRect) -> Bool {
    rect.origin.x.isFinite && rect.origin.y.isFinite &&
      rect.width.isFinite && rect.height.isFinite &&
      rect.size.width > 0 && rect.size.height > 0 &&
      rect.maxX.isFinite && rect.maxY.isFinite &&
      rect.minX < rect.maxX && rect.minY < rect.maxY
  }

  private static func importedRedactionMasks(on page: PDFPage, crop: CGRect) throws -> [CGRect] {
    guard let dictionary = page.pageRef?.dictionary else { throw Failure.invalidPage }
    var annotations: CGPDFArrayRef?
    if !CGPDFDictionaryGetArray(dictionary, "Annots", &annotations) {
      var value: CGPDFObjectRef?
      if CGPDFDictionaryGetObject(dictionary, "Annots", &value) { throw Failure.invalidPage }
      return []
    }
    guard let annotations else { throw Failure.invalidPage }
    let count = CGPDFArrayGetCount(annotations)
    guard count <= 16384 else { throw Failure.invalidPage }
    var masks: [CGRect] = []
    var remaining = redactionRegionLimit

    func coordinates(_ array: CGPDFArrayRef, from index: Int, count: Int) throws -> [CGFloat] {
      try (index..<(index + count)).map { offset in
        var value: CGFloat = 0
        guard CGPDFArrayGetNumber(array, offset, &value), value.isFinite else {
          throw Failure.invalidPage
        }
        return value
      }
    }

    func append(_ rect: CGRect) throws {
      remaining -= 1
      guard remaining >= 0, validRectangle(rect) else { throw Failure.invalidPage }
      let visible = rect.intersection(crop)
      if !visible.isNull && !visible.isEmpty { masks.append(visible) }
    }

    for index in 0..<count {
      var annotation: CGPDFDictionaryRef?
      guard CGPDFArrayGetDictionary(annotations, index, &annotation),
            let annotation else { throw Failure.invalidPage }
      var name: UnsafePointer<CChar>?
      guard CGPDFDictionaryGetName(annotation, "Subtype", &name),
            let name else { throw Failure.invalidPage }
      guard String(cString: name) == "Redact" else { continue }
      var quads: CGPDFArrayRef?
      if CGPDFDictionaryGetArray(annotation, "QuadPoints", &quads), let quads {
        let length = CGPDFArrayGetCount(quads)
        guard length > 0, length.isMultiple(of: 8), length / 8 <= remaining
          else { throw Failure.invalidPage }
        for start in stride(from: 0, to: length, by: 8) {
          let xy = try coordinates(quads, from: start, count: 8)
          let xs = [xy[0], xy[2], xy[4], xy[6]]
          let ys = [xy[1], xy[3], xy[5], xy[7]]
          let x = xs.min()!, y = ys.min()!
          try append(CGRect(x: x, y: y, width: xs.max()! - x, height: ys.max()! - y))
        }
      } else {
        var badQuads: CGPDFObjectRef?
        guard !CGPDFDictionaryGetObject(annotation, "QuadPoints", &badQuads)
          else { throw Failure.invalidPage }
        var rect: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(annotation, "Rect", &rect), let rect,
              CGPDFArrayGetCount(rect) == 4 else { throw Failure.invalidPage }
        let xy = try coordinates(rect, from: 0, count: 4)
        try append(CGRect(x: min(xy[0], xy[2]), y: min(xy[1], xy[3]),
                          width: abs(xy[2] - xy[0]), height: abs(xy[3] - xy[1])))
      }
    }
    return masks
  }

  static func readOutline(at path: String) throws -> [Outline] {
    let document = try openDocument(at: path)
    guard let root = document.outlineRoot else { return [] }
    // The bitmap is only used to read PDFKit's crop transform.
    guard let context = CGContext(
      data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else { throw Failure.rendering }
    let pageCount = document.pageCount
    var remainingItems = outlineItemLimit

    func children(of parent: PDFOutline, depth: Int) -> [Outline] {
      guard depth <= outlineDepthLimit else { return [] }
      var result: [Outline] = []
      for index in 0..<parent.numberOfChildren {
        guard remainingItems > 0 else { break }
        remainingItems -= 1
        guard let item = parent.child(at: index) else { continue }
        let nested = children(of: item, depth: depth + 1)
        guard let title = item.label, title.utf16.count <= 4096,
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
          result.append(contentsOf: nested)
          continue
        }
        let destination: PDFDestination?
        if let action = item.action {
          destination = (action as? PDFActionGoTo)?.destination
        } else {
          destination = item.destination
        }
        var targetIndex: Int?
        var target: CGPoint?
        if let destination, let page = destination.page {
          let index = document.index(for: page)
          if (0..<pageCount).contains(index) {
            targetIndex = index
            target = archiveTargetPoint(destination.point, on: page, context: context)
          }
        }
        if targetIndex != nil || !nested.isEmpty {
          result.append(Outline(title: title, pageIndex: targetIndex, target: target,
                                isOpen: item.isOpen, children: nested))
        }
      }
      return result
    }

    return children(of: root, depth: 1)
  }

  private static func openDocument(at path: String) throws -> PDFDocument {
    guard path.hasPrefix("/"), !path.contains("\0") else { throw Failure.invalidRequest }
    guard let document = PDFDocument(url: URL(fileURLWithPath: path)) else {
      throw Failure.invalidDocument
    }
    guard !document.isEncrypted && !document.isLocked else { throw Failure.encrypted }
    return document
  }

  private static func cropTransform(for page: PDFPage, in context: CGContext) -> CGAffineTransform {
    context.saveGState()
    defer { context.restoreGState() }
    page.transform(context, for: .cropBox)
    return context.ctm
  }

  private static func archiveLinks(in annotations: [PDFAnnotation], excluding redactions: [CGRect],
                                   document: PDFDocument, geometry: PageGeometry,
                                   transform: CGAffineTransform, context: CGContext) -> [Link] {
    let frame = CGRect(x: 0, y: 0, width: geometry.width, height: geometry.height)
    return annotations.compactMap { annotation in
      // PDF annotation flags Invisible, Hidden, and NoView.
      let flags = (annotation.value(forAnnotationKey: .flags) as? NSNumber)?.intValue ?? 0
      guard annotation.type?.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == "Link",
            annotation.shouldDisplay, flags & 0x23 == 0 else { return nil }
      let cropped = annotation.bounds.intersection(geometry.crop)
      guard !cropped.isEmpty, !cropped.isInfinite,
            !redactions.contains(where: { $0.intersects(cropped) }) else { return nil }
      let box = cropped.applying(transform)
      let bounds = CGRect(x: box.minX * geometry.unit, y: frame.height - box.maxY * geometry.unit,
                          width: box.width * geometry.unit,
                          height: box.height * geometry.unit).intersection(frame)
      guard !bounds.isEmpty, bounds.minX.isFinite, bounds.minY.isFinite,
            bounds.maxX.isFinite, bounds.maxY.isFinite else { return nil }

      let destination: PDFDestination?
      if let action = annotation.action {
        if let action = action as? PDFActionURL,
           let url = action.url, let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https"), url.host?.isEmpty == false {
          return Link(bounds: bounds, target: .uri(url))
        }
        destination = (action as? PDFActionGoTo)?.destination
      } else {
        destination = annotation.destination
      }
      guard let destination, let targetPage = destination.page else { return nil }
      let targetIndex = document.index(for: targetPage)
      guard (0..<document.pageCount).contains(targetIndex) else { return nil }
      let targetPoint = archiveTargetPoint(destination.point, on: targetPage, context: context)
      return Link(bounds: bounds, target: .page(index: targetIndex, point: targetPoint))
    }
  }

  private static func archiveTargetPoint(_ point: CGPoint, on page: PDFPage,
                                         context: CGContext) -> CGPoint? {
    guard point.x.isFinite, point.y.isFinite,
          point.x != kPDFDestinationUnspecifiedValue, point.y != kPDFDestinationUnspecifiedValue,
          let geometry = try? PageGeometry(page),
          (geometry.crop.minX...geometry.crop.maxX).contains(point.x),
          (geometry.crop.minY...geometry.crop.maxY).contains(point.y) else { return nil }
    let mapped = point.applying(cropTransform(for: page, in: context))
    return CGPoint(x: mapped.x * geometry.unit, y: geometry.height - mapped.y * geometry.unit)
  }

  private static func selectableText(in page: PDFPage, crop: CGRect,
                                     transform: CGAffineTransform, unit: CGFloat,
                                     excluding redactions: [CGRect]) -> [TextLine] {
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
