// Test-only bridge from a Flutter integration test to the real PDFKit renderer.
// xcrun swiftc macos/Runner/PdfArchiveRenderer.swift tool/test_macos_pdf_redaction_bridge.swift -o <helper>
// Set CRISP_PDF_REDACTION_NATIVE_HELPER to the absolute path of <helper>.
import CoreGraphics
import Foundation

private struct Region: Decodable {
  var x: Double
  var y: Double
  var width: Double
  var height: Double

  var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

private struct RenderRequest: Decodable {
  var path: String
  var pageIndex: Int
  var dpi: Double
  var regions: [Region]
}

@main
struct RedactionTestBridge {
  static func main() throws {
    guard CommandLine.arguments.count == 2 else {
      throw PdfArchiveRenderer.Failure.invalidRequest
    }
    let request = try JSONDecoder().decode(
      RenderRequest.self, from: Data(CommandLine.arguments[1].utf8))
    let page = try PdfArchiveRenderer.renderRedactedPage(
      at: request.path, pageIndex: request.pageIndex, dpi: request.dpi,
      regions: request.regions.map(\.rect))
    let result: [String: Any] = [
      "png": page.png.base64EncodedString(), "width": page.width, "height": page.height,
      "pageCount": page.pageCount, "maskCount": page.maskCount, "geometry": page.geometry,
    ]
    try FileHandle.standardOutput.write(contentsOf: JSONSerialization.data(withJSONObject: result))
  }
}
