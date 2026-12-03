import Foundation

// Reads the synthetic fixture independently of the Dart PDF parser.
@main
struct TestPdfSignatures {
  static func main() throws {
    let document = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    let pdf = String(decoding: document, as: UTF8.self)
    let pattern = try NSRegularExpression(
      pattern: #"/ByteRange\[0+ (\d+) (\d+) (\d+)\] /Contents<([0-9a-f]+)>"#)
    let range = NSRange(pdf.startIndex..., in: pdf)
    let matches = pattern.matches(in: pdf, range: range)
    precondition(!matches.isEmpty)
    for match in matches {
      func group(_ index: Int) -> Substring {
        pdf[Range(match.range(at: index), in: pdf)!]
      }
      let start = Int(group(1))!
      let end = Int(group(2))!
      let signedEnd = end + Int(group(3))!
      precondition(signedEnd <= document.count)
      var signed = Data(document.prefix(start))
      signed.append(document[end..<signedEnd])
      let hex = Array(group(4))
      let padded = stride(from: 0, to: hex.count, by: 2).map {
        UInt8(String(hex[$0...$0 + 1]), radix: 16)!
      }
      precondition(padded[0] == 0x30 && padded[1] == 0x82)
      let length = 4 + Int(padded[2]) * 256 + Int(padded[3])
      let cms = Data(padded.prefix(length))
      precondition(PdfSignatureVerifier.verify(cms: cms, detached: signed) == .verifiedUntrusted)
      if signedEnd < document.count {
        var wrongRevision = signed
        wrongRevision.append(document.suffix(from: signedEnd))
        precondition(PdfSignatureVerifier.verify(cms: cms, detached: wrongRevision) == .invalid)
      }
      signed[0] ^= 1
      precondition(PdfSignatureVerifier.verify(cms: cms, detached: signed) == .invalid)
      signed[0] ^= 1
      var corrupt = cms
      corrupt[corrupt.count - 1] ^= 1
      precondition(PdfSignatureVerifier.verify(cms: corrupt, detached: signed) == .invalid)
    }
    print("macOS Security checked \(matches.count) detached signature(s), rejected tampering, and kept the synthetic certificate untrusted.")
  }
}
