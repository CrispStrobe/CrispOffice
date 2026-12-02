import Darwin
import Foundation

@main
struct MailOcrHelperMain {
  static func main() throws {
    // Keep an IPC-only descriptor. CrispEmbed diagnostics can contain OCR
    // results, so neither of its standard log streams may reach the caller.
    let responseDescriptor = dup(STDOUT_FILENO)
    let null = open("/dev/null", O_WRONLY)
    guard responseDescriptor >= 0, null >= 0 else { return }
    guard dup2(null, STDOUT_FILENO) >= 0, dup2(null, STDERR_FILENO) >= 0 else { return }
    close(null)
    // The pinned Metal backend can abort during archive serialization in an
    // inherited macOS sandbox. Keep GPU inference and skip the disk archive.
    setenv("GGML_METAL_PIPELINE_CACHE_DISABLE", "1", 1)
    let response = FileHandle(fileDescriptor: responseDescriptor, closeOnDealloc: true)
    let frameworks = URL(fileURLWithPath: CommandLine.arguments[0])
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Frameworks").path
    let worker = MailOcrWorker(frameworksPath: frameworks)
    let input = FileHandle.standardInput
    while let header = try MailOcrProtocol.read(from: input, limit: MailOcrProtocol.maxRequestBytes),
          let bytes = try MailOcrProtocol.read(from: input, limit: MailOcrProtocol.maxBytes) {
      let request = try JSONDecoder().decode(MailOcrRequest.self, from: header)
      let payload: Data
      if let path = request.pdfPath, let page = request.pdfPage, request.pdf, bytes.isEmpty {
        let result = worker.pdfPage(at: path, index: page, modelPath: request.model,
                              detectorPath: request.detector, tesseract: request.tesseract ?? false,
                              visualRtl: request.visualRtl ?? false,
                              forceRaster: request.forceRaster ?? false,
                              includeTextTables: request.includeTextTables ?? false)
        payload = try result.map { try JSONEncoder().encode($0) } ?? Data()
      } else {
        let text = worker.text(from: bytes, pdf: request.pdf, modelPath: request.model,
                               detectorPath: request.detector, tesseract: request.tesseract ?? false,
                               visualRtl: request.visualRtl ?? false)
        payload = Data((text ?? "").utf8)
      }
      try MailOcrProtocol.write(payload.count <= MailOcrProtocol.maxResponseBytes ? payload : Data(),
                                to: response)
    }
  }
}
