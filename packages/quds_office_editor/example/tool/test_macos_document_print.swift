import Cocoa
import PDFKit

// Compile with macos/Runner/StudioDocumentPrint.swift and run the executable.
@main
struct TestMacDocumentPrint {
  static func main() throws {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let destination = directory.appendingPathComponent("output.pdf")

    let data = NSMutableData()
    var bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
    guard let consumer = CGDataConsumer(data: data),
          let context = CGContext(consumer: consumer, mediaBox: &bounds, nil) else {
      fatalError("Could not create fixture PDF")
    }
    for page in 1...3 {
      context.beginPDFPage(nil)
      context.fill(CGRect(x: 40 * page, y: 40 * page, width: 80, height: 80))
      context.endPDFPage()
    }
    context.closePDF()

    let previous = NSPrintInfo(dictionary: [
      .allPages: false, .firstPage: 1, .lastPage: 1,
      .jobDisposition: NSPrintInfo.JobDisposition.save,
      .jobSavingURL: destination,
    ])
    guard let operation = StudioDocumentPrint.operation(
      pdf: data as Data, name: "Synthetic print", previous: previous
    ) else {
      fatalError("PDFKit returned no print operation")
    }

    operation.showsPrintPanel = false
    operation.showsProgressPanel = false
    let attributes = operation.printInfo.dictionary()
    precondition((attributes[NSPrintInfo.AttributeKey.allPages] as? Bool) == true)
    precondition(operation.printInfo.jobDisposition == .save)
    precondition(attributes[NSPrintInfo.AttributeKey.jobSavingURL] as? URL == destination)
    guard operation.run(), PDFDocument(url: destination)?.pageCount == 3 else {
      fatalError("Native PDF save did not preserve all three pages")
    }
    print("Native PDF save preserved all three pages after a single-page preset")
  }
}
