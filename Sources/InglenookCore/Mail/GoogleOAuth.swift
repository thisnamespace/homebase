import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Inglenook's own Google sign-in, so every request goes through `NetworkGuard` (rule 2) rather
/// than through Google's SDK. Pure: it builds requests and reads responses; the app opens the
/// sign-in page in Apple's sheet and sends the rest with `GuardedHTTP`.
/// All three hosts used here sit in the Gmail manifest, so nothing can reach them while Gmail is off.
public enum GoogleOAuth {
    public static let authoriseURL = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
    public static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!
    public static let revokeURL = URL(string: "https://oauth2.googleapis.com/revoke")!

    /// Read only. Restricted by Google.
    public static let readScope = "https://www.googleapis.com/auth/gmail.readonly"
    /// Archive and label. Also restricted. It would allow sending too; Inglenook has no send path.
    public static let modifyScope = "https://www.googleapis.com/auth/gmail.modify"

    /// The scopes to ask for at each access level. Google doesn't add scopes later for installed
    /// apps, so moving to read and write signs in again with both.
    public static func scopes(for access: AccessLevel) -> [String] {
        switch access {
        case .off: []
        case .read: [readScope]
        case .readWrite: [readScope, modifyScope]
        }
    }

    /// The page shown in Apple's sign-in sheet. `state` comes back on the redirect and must match.
    public static func authoriseURL(client: GoogleClient, access: AccessLevel, pkce: PKCE, state: String,
                                    loginHint: String? = nil) throws -> URL {
        let scopes = scopes(for: access)
        guard !scopes.isEmpty else { throw GoogleOAuthError.gmailIsOff }
        var components = URLComponents(url: authoriseURL, resolvingAgainstBaseURL: false)!
        var items = [
            URLQueryItem(name: "client_id", value: client.clientID),
            URLQueryItem(name: "redirect_uri", value: client.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: PKCE.method),
            URLQueryItem(name: "state", value: state)
        ]
        if let loginHint, !loginHint.isEmpty { items.append(URLQueryItem(name: "login_hint", value: loginHint)) }
        components.queryItems = items
        return components.url!
    }

    /// A random value for `state`, kept in memory for one sign-in.
    public static func newState() -> String {
        var generator = SystemRandomNumberGenerator()
        return PKCE.base64URL(Data((0..<16).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }

    /// Reads the redirect Apple's sheet hands back. Returns the code, or throws if the user said
    /// no or the state doesn't match the one sent.
    public static func code(fromRedirect url: URL, client: GoogleClient, expectedState: String) throws -> String {
        guard url.scheme?.lowercased() == client.redirectScheme.lowercased(),
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            throw GoogleOAuthError.unexpectedRedirect
        }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == expectedState else { throw GoogleOAuthError.stateMismatch }
        if let error = value("error") { throw GoogleOAuthError.provider(error) }
        guard let code = value("code"), !code.isEmpty else { throw GoogleOAuthError.unexpectedRedirect }
        return code
    }

    /// Swaps the code for tokens. The verifier proves this is the app that started the sign-in.
    public static func tokenRequest(client: GoogleClient, code: String, pkce: PKCE) -> URLRequest {
        formPost(tokenURL, [
            ("code", code),
            ("client_id", client.clientID),
            ("redirect_uri", client.redirectURI),
            ("grant_type", "authorization_code"),
            ("code_verifier", pkce.verifier)
        ])
    }

    /// A fresh access token from the refresh token kept in the vault.
    public static func refreshRequest(client: GoogleClient, refreshToken: String) -> URLRequest {
        formPost(tokenURL, [
            ("client_id", client.clientID),
            ("refresh_token", refreshToken),
            ("grant_type", "refresh_token")
        ])
    }

    /// Sign out: Google forgets the grant, and the app deletes the token from the vault.
    public static func revokeRequest(token: String) -> URLRequest {
        formPost(revokeURL, [("token", token)])
    }

    /// Reads a token response. Google may grant fewer scopes than asked, so read `scope`.
    public static func tokens(from data: Data, now: Date = Date()) throws -> GoogleTokens {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GoogleOAuthError.unreadableResponse
        }
        if let error = json["error"] as? String { throw GoogleOAuthError.provider(error) }
        guard let access = json["access_token"] as? String, !access.isEmpty else {
            throw GoogleOAuthError.unreadableResponse
        }
        let expiresIn = json["expires_in"]
        let seconds = (expiresIn as? Double) ?? (expiresIn as? Int).map(Double.init) ?? 0
        let scopes = (json["scope"] as? String)?.split(separator: " ").map(String.init) ?? []
        return GoogleTokens(accessToken: access, refreshToken: json["refresh_token"] as? String,
                            expiresAt: now.addingTimeInterval(seconds), grantedScopes: Set(scopes))
    }

    static func formPost(_ url: URL, _ fields: [(String, String)]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(fields.map { "\(formEncode($0.0))=\(formEncode($0.1))" }.joined(separator: "&").utf8)
        request.timeoutInterval = 30
        return request
    }

    /// Percent-encodes everything but RFC 3986's unreserved characters.
    static func formEncode(_ value: String) -> String {
        let unreserved = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~".utf8)
        return value.utf8.map { unreserved.contains($0) ? String(UnicodeScalar($0)) : String(format: "%%%02X", $0) }.joined()
    }
}

/// The app's iOS OAuth client from Google Cloud. The real id lives in `Config/Local.xcconfig`,
/// which git ignores; it is never in the repository.
public struct GoogleClient: Sendable, Equatable {
    public let clientID: String

    public init(clientID: String) {
        self.clientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Google's iOS redirect: the client id reversed, as a URL scheme.
    /// "123-abc.apps.googleusercontent.com" becomes "com.googleusercontent.apps.123-abc".
    public var redirectScheme: String {
        clientID.split(separator: ".").reversed().joined(separator: ".")
    }

    public var redirectURI: String { "\(redirectScheme):/oauth2redirect" }
}

public struct GoogleTokens: Sendable, Equatable {
    /// Held in memory only.
    public var accessToken: String
    /// Kept in the vault. Google sends it on the first sign-in, not on a refresh.
    public var refreshToken: String?
    public var expiresAt: Date
    public var grantedScopes: Set<String>

    public init(accessToken: String, refreshToken: String?, expiresAt: Date, grantedScopes: Set<String>) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.grantedScopes = grantedScopes
    }

    /// The access level the user actually granted, which may be less than asked for.
    public var grantedAccess: AccessLevel {
        guard grantedScopes.contains(GoogleOAuth.readScope) || grantedScopes.contains(GoogleOAuth.modifyScope) else { return .off }
        return grantedScopes.contains(GoogleOAuth.modifyScope) ? .readWrite : .read
    }
}

public enum GoogleOAuthError: Error, Equatable, Sendable {
    case gmailIsOff
    case unexpectedRedirect
    case stateMismatch
    case provider(String)
    case unreadableResponse
}
