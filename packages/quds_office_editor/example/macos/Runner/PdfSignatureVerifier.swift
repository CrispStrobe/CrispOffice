import Foundation
import Security

enum PdfSignatureVerifier {
  enum Result: String {
    case invalid, unavailable, verifiedUntrusted, verifiedTrusted
  }

  static func verify(cms: Data, detached: Data) -> Result {
    guard !cms.isEmpty, cms.count <= 1024 * 1024,
          !detached.isEmpty, detached.count <= 64 * 1024 * 1024
    else { return .unavailable }
    var instance: CMSDecoder?
    guard CMSDecoderCreate(&instance) == errSecSuccess, let decoder = instance,
          cms.withUnsafeBytes({
            CMSDecoderUpdateMessage(decoder, $0.baseAddress!, $0.count)
          }) == errSecSuccess, CMSDecoderFinalizeMessage(decoder) == errSecSuccess
    else { return .unavailable }

    // An encapsulated message can be valid independently of the PDF bytes.
    // This workflow accepts only detached signatures.
    var encapsulated: CFData?
    var count = 0
    guard CMSDecoderCopyContent(decoder, &encapsulated) == errSecSuccess,
          encapsulated == nil,
          CMSDecoderGetNumSigners(decoder, &count) == errSecSuccess, count == 1,
          CMSDecoderSetDetachedContent(decoder, detached as CFData) == errSecSuccess
    else { return .unavailable }

    var signer = CMSSignerStatus.unsigned
    var trust: SecTrust?
    guard CMSDecoderCopySignerStatus(decoder, 0, SecPolicyCreateBasicX509(),
                                    false, &signer, &trust, nil) == errSecSuccess
    else { return .unavailable }
    if signer == .invalidSignature { return .invalid }
    guard signer == .valid else { return .unavailable }

    // Evaluate against the host trust store at the current time. Neither the
    // PDF date nor an unqualified CMS signing time is a trusted timestamp.
    guard let trust,
          SecTrustSetNetworkFetchAllowed(trust, false) == errSecSuccess,
          SecTrustSetVerifyDate(trust, Date() as CFDate) == errSecSuccess
    else { return .verifiedUntrusted }
    return SecTrustEvaluateWithError(trust, nil) ? .verifiedTrusted : .verifiedUntrusted
  }
}
