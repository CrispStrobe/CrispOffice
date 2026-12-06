import Cocoa
import PDFKit

enum StudioDocumentPrint {
  static func operation(
    pdf: Data, name: String, previous: NSPrintInfo = .shared
  ) -> NSPrintOperation? {
    guard !pdf.isEmpty,
          let document = PDFDocument(data: pdf),
          let page = document.page(at: 0) else { return nil }

    var attributes = previous.dictionary() as? [NSPrintInfo.AttributeKey: Any] ?? [:]
    // CrispOffice already applied the requested range to the PDF. Start the
    // system panel with that entire job, even if a past job printed page one.
    attributes.removeValue(forKey: .firstPage)
    attributes.removeValue(forKey: .lastPage)
    attributes[.allPages] = true
    attributes[.scalingFactor] = 1.0

    let info = NSPrintInfo(dictionary: attributes)
    let size = page.bounds(for: .mediaBox).size
    info.paperSize = size
    info.orientation = size.width > size.height ? .landscape : .portrait
    guard let operation = document.printOperation(
      for: info, scalingMode: .pageScaleNone, autoRotate: false
    ) else { return nil }
    operation.jobTitle = name
    operation.printPanel.options = [.showsPreview, .showsCopies, .showsPageRange]
    return operation
  }
}
