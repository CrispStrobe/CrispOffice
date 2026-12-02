import Darwin
import Foundation

struct PdfOcrPageResponse: Codable {
  let text: String
  let lines: [PdfOcrPositionedLine]
  let tables: [String]?
  let tableLayouts: [PdfOcrTableLayout]?

  init(text: String, lines: [PdfOcrPositionedLine], tables: [String]? = nil,
       tableLayouts: [PdfOcrTableLayout]? = nil) {
    self.text = text
    self.lines = lines
    self.tables = tables
    self.tableLayouts = tableLayouts
  }

  func encoded(maxBytes: Int = MailOcrProtocol.maxResponseBytes) throws -> Data {
    let encoder = JSONEncoder()
    let payload = try encoder.encode(self)
    if payload.count <= maxBytes || tableLayouts == nil { return payload }
    return try encoder.encode(PdfOcrPageResponse(text: text, lines: lines, tables: tables))
  }
}

struct PdfOcrTableLayout: Codable, Equatable {
  let merges: [PdfOcrTableMerge]
  let rightToLeft: Bool
}

struct PdfOcrTableMerge: Codable, Equatable {
  let r1: Int
  let c1: Int
  let r2: Int
  let c2: Int
}

struct PdfOcrPositionedLine: Codable {
  let text: String
  let x: Double
  let y: Double
  let dx: Double
  let dy: Double
  let height: Double
  let words: [PdfOcrWordRange]?
}

struct PdfOcrWordRange: Codable {
  let start: Double
  let end: Double
}

struct MailOcrRequest: Codable {
  let model: String
  let pdf: Bool
  let detector: String?
  let tesseract: Bool?
  let visualRtl: Bool?
  let pdfPath: String?
  let pdfPage: Int?
  let forceRaster: Bool?
  let includeTextTables: Bool?

  init(model: String, pdf: Bool, detector: String? = nil, tesseract: Bool? = nil,
       visualRtl: Bool? = nil,
       pdfPath: String? = nil, pdfPage: Int? = nil, forceRaster: Bool? = nil,
       includeTextTables: Bool? = nil) {
    self.model = model
    self.pdf = pdf
    self.detector = detector
    self.tesseract = tesseract
    self.visualRtl = visualRtl
    self.pdfPath = pdfPath
    self.pdfPage = pdfPage
    self.forceRaster = forceRaster
    self.includeTextTables = includeTextTables
  }
}

enum MailOcrProtocol {
  static let maxBytes = 8 * 1024 * 1024
  static let maxRequestBytes = 8192
  static let maxResponseBytes = 262144

  static func read(from stream: FileHandle, limit: Int) throws -> Data? {
    guard let header = try readExactly(4, from: stream) else { return nil }
    let count = header.reduce(0) { ($0 << 8) | Int($1) }
    guard count <= limit else { throw CocoaError(.fileReadCorruptFile) }
    guard let data = try readExactly(count, from: stream) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    return data
  }

  private static func readExactly(_ count: Int, from stream: FileHandle) throws -> Data? {
    var data = Data()
    while data.count < count {
      guard let chunk = try stream.read(upToCount: count - data.count), !chunk.isEmpty else {
        if data.isEmpty { return nil }
        throw CocoaError(.fileReadCorruptFile)
      }
      data.append(chunk)
    }
    return data
  }

  static func write(_ data: Data, to stream: FileHandle) throws {
    var count = UInt32(data.count).bigEndian
    try withUnsafeBytes(of: &count) { try stream.write(contentsOf: $0) }
    try stream.write(contentsOf: data)
  }
}

#if !MAIL_OCR_HELPER
final class MailOcrJob {
  let id: Int
  private let lock = NSLock()
  private var process: Process?
  private var cancelled = false

  init(id: Int) { self.id = id }

  var isCancelled: Bool { lock.withLock { cancelled } }

  func attach(_ process: Process) {
    lock.withLock {
      self.process = process
      if cancelled, process.isRunning { process.terminate() }
    }
  }

  func detach() { lock.withLock { process = nil } }

  func cancel() {
    lock.withLock {
      cancelled = true
      if let process, process.isRunning { process.terminate() }
    }
  }
}

/// Launches one worker on demand. Call on the Mail OCR serial queue.
final class MailOcrProcess {
  private var child: Process?
  private var input: FileHandle?
  private var output: FileHandle?

  private var executable: URL {
    Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/CrispOfficeOCR")
  }

  var available: Bool {
    #if arch(arm64)
      FileManager.default.isExecutableFile(atPath: executable.path)
    #else
      false
    #endif
  }

  private func start() throws {
    if child?.isRunning == true { return }
    unload()
    let process = Process()
    let stdin = Pipe()
    let stdout = Pipe()
    guard fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) >= 0 else {
      throw CocoaError(.fileWriteUnknown)
    }
    process.executableURL = executable
    process.standardInput = stdin
    process.standardOutput = stdout
    process.standardError = FileHandle.nullDevice
    // Suppress inherited engine debugging and tensor dump configuration.
    process.environment = ["PATH": "/usr/bin:/bin"]
    try process.run()
    child = process
    input = stdin.fileHandleForWriting
    output = stdout.fileHandleForReading
  }

  func unload() {
    try? input?.close()
    try? output?.close()
    if let child, child.isRunning { child.terminate() }
    child = nil
    input = nil
    output = nil
  }

  func text(from bytes: Data, request: MailOcrRequest, job: MailOcrJob) -> String? {
    guard available, !job.isCancelled, request.pdfPath != nil || !bytes.isEmpty,
          bytes.count <= MailOcrProtocol.maxBytes else { return nil }
    do {
      try start()
      guard let child, let input, let output else { return nil }
      job.attach(child)
      defer { job.detach() }
      let header = try JSONEncoder().encode(request)
      guard header.count <= MailOcrProtocol.maxRequestBytes else { return nil }
      try MailOcrProtocol.write(header, to: input)
      try MailOcrProtocol.write(bytes, to: input)
      guard let result = try MailOcrProtocol.read(
        from: output, limit: MailOcrProtocol.maxResponseBytes) else {
        unload()
        return nil
      }
      return result.isEmpty || job.isCancelled ? nil : String(decoding: result, as: UTF8.self)
    } catch {
      unload()
      return nil
    }
  }
}
#endif
