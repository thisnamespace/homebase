import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

public enum PKCEError: Error, Equatable, Sendable {
    case badVerifier
}

/// Proof Key for Code Exchange (RFC 7636) with the S256 method. The app keeps the verifier in
/// memory for one sign-in, sends the challenge to the sign-in page, and the verifier with the code.
/// No client secret is involved: Google's iOS clients have none.
public struct PKCE: Sendable, Equatable {
    public let verifier: String
    public let challenge: String
    public static let method = "S256"

    /// A fresh verifier: 32 random bytes, base64url, 43 characters.
    public init() {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        try! self.init(verifier: PKCE.base64URL(Data(bytes)))
    }

    /// For a known verifier, such as the RFC's test vector.
    public init(verifier: String) throws {
        guard PKCE.isValid(verifier) else { throw PKCEError.badVerifier }
        self.verifier = verifier
        self.challenge = PKCE.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    /// RFC 7636 section 4.1: 43 to 128 characters from A to Z, a to z, 0 to 9, and - . _ ~
    public static func isValid(_ verifier: String) -> Bool {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return (43...128).contains(verifier.count) && verifier.allSatisfy { allowed.contains($0) }
    }

    /// Base64 with the URL-safe alphabet and no padding (RFC 7636 appendix A).
    public static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
