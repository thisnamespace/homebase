import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InglenookCore

@Suite("PKCE")
struct PKCETests {
    /// RFC 7636 appendix B.
    @Test func matchesTheRFCTestVector() throws {
        let octets: [UInt8] = [116, 24, 223, 180, 151, 153, 224, 37, 79, 250, 96, 125, 216, 173, 187, 186,
                               22, 212, 37, 77, 105, 214, 191, 240, 91, 88, 5, 88, 83, 132, 141, 121]
        #expect(PKCE.base64URL(Data(octets)) == "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        let pkce = try PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        #expect(pkce.challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        #expect(PKCE.method == "S256")
    }

    @Test func freshVerifiersAreValidAndDifferent() {
        let a = PKCE(), b = PKCE()
        #expect(a.verifier.count == 43)
        #expect(PKCE.isValid(a.verifier))
        #expect(a.verifier != b.verifier)
        #expect(a.challenge != a.verifier)
    }

    @Test func refusesBadVerifiers() {
        #expect(throws: PKCEError.badVerifier) { try PKCE(verifier: "too-short") }
        #expect(throws: PKCEError.badVerifier) { try PKCE(verifier: String(repeating: "a", count: 129)) }
        #expect(throws: PKCEError.badVerifier) { try PKCE(verifier: String(repeating: "a", count: 42) + "+") }
    }
}

@Suite("Google sign-in requests")
struct GoogleOAuthTests {
    /// Invented: not a real Google client.
    let client = GoogleClient(clientID: "000000000000-inglenookexample.apps.googleusercontent.com")

    func gmailGuard(_ access: AccessLevel) -> NetworkGuard {
        var policy = AccessPolicy()
        policy.set(Grant(access: access), for: .gmail)
        return NetworkGuard(policy: policy, brain: .onDevice)
    }

    func form(_ request: URLRequest) -> [String: String] {
        let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        var fields: [String: String] = [:]
        for pair in body.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            fields[parts[0]] = parts.count > 1 ? parts[1].removingPercentEncoding : ""
        }
        return fields
    }

    func query(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    @Test func redirectIsTheReversedClientID() {
        #expect(client.redirectScheme == "com.googleusercontent.apps.000000000000-inglenookexample")
        #expect(client.redirectURI == "com.googleusercontent.apps.000000000000-inglenookexample:/oauth2redirect")
    }

    @Test func authoriseURLAsksForPKCEAndOnlyTheScopesNeeded() throws {
        let pkce = try PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        let url = try GoogleOAuth.authoriseURL(client: client, access: .read, pkce: pkce, state: "state-1")
        #expect(url.host == "accounts.google.com")
        #expect(url.path == "/o/oauth2/v2/auth")
        let q = query(url)
        #expect(q["client_id"] == client.clientID)
        #expect(q["redirect_uri"] == client.redirectURI)
        #expect(q["response_type"] == "code")
        #expect(q["scope"] == "https://www.googleapis.com/auth/gmail.readonly")
        #expect(q["code_challenge"] == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        #expect(q["code_challenge_method"] == "S256")
        #expect(q["state"] == "state-1")
        #expect(q["code_verifier"] == nil)
        #expect(q["client_secret"] == nil)

        let both = try GoogleOAuth.authoriseURL(client: client, access: .readWrite, pkce: pkce, state: "s", loginHint: "parent@example.com")
        #expect(query(both)["scope"] == "https://www.googleapis.com/auth/gmail.readonly https://www.googleapis.com/auth/gmail.modify")
        #expect(query(both)["login_hint"] == "parent@example.com")

        #expect(throws: GoogleOAuthError.gmailIsOff) {
            try GoogleOAuth.authoriseURL(client: client, access: .off, pkce: pkce, state: "s")
        }
    }

    @Test func neverAsksToSendMail() {
        for access in AccessLevel.allCases {
            #expect(!GoogleOAuth.scopes(for: access).contains { $0.contains("send") || $0.contains("compose") || $0 == "https://mail.google.com/" })
        }
    }

    @Test func tokenRequestCarriesTheVerifierAndNoSecret() throws {
        let pkce = try PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        let request = GoogleOAuth.tokenRequest(client: client, code: "4/invented-code", pkce: pkce)
        #expect(request.url == URL(string: "https://oauth2.googleapis.com/token"))
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(form(request) == [
            "code": "4/invented-code",
            "client_id": client.clientID,
            "redirect_uri": client.redirectURI,
            "grant_type": "authorization_code",
            "code_verifier": "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        ])
        let raw = String(decoding: request.httpBody!, as: UTF8.self)
        #expect(raw.contains("code=4%2Finvented-code"))
        #expect(raw.contains("redirect_uri=com.googleusercontent.apps.000000000000-inglenookexample%3A%2Foauth2redirect"))
    }

    @Test func refreshAndRevokeRequests() {
        let refresh = GoogleOAuth.refreshRequest(client: client, refreshToken: "1//invented-refresh")
        #expect(refresh.url?.host == "oauth2.googleapis.com")
        #expect(form(refresh) == ["client_id": client.clientID, "refresh_token": "1//invented-refresh", "grant_type": "refresh_token"])

        let revoke = GoogleOAuth.revokeRequest(token: "1//invented-refresh")
        #expect(revoke.url == URL(string: "https://oauth2.googleapis.com/revoke"))
        #expect(revoke.httpMethod == "POST")
        #expect(form(revoke) == ["token": "1//invented-refresh"])
    }

    @Test func readsTheRedirect() throws {
        let good = URL(string: "\(client.redirectURI)?state=s1&code=4/abc&scope=x")!
        #expect(try GoogleOAuth.code(fromRedirect: good, client: client, expectedState: "s1") == "4/abc")

        #expect(throws: GoogleOAuthError.stateMismatch) {
            try GoogleOAuth.code(fromRedirect: good, client: client, expectedState: "other")
        }
        let denied = URL(string: "\(client.redirectURI)?state=s1&error=access_denied")!
        #expect(throws: GoogleOAuthError.provider("access_denied")) {
            try GoogleOAuth.code(fromRedirect: denied, client: client, expectedState: "s1")
        }
        let elsewhere = URL(string: "com.example.other:/oauth2redirect?state=s1&code=4/abc")!
        #expect(throws: GoogleOAuthError.unexpectedRedirect) {
            try GoogleOAuth.code(fromRedirect: elsewhere, client: client, expectedState: "s1")
        }
    }

    @Test func readsGrantedScopes() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let full = #"{"access_token":"ya29.invented","expires_in":3599,"refresh_token":"1//invented","scope":"https://www.googleapis.com/auth/gmail.readonly https://www.googleapis.com/auth/gmail.modify","token_type":"Bearer"}"#
        let tokens = try GoogleOAuth.tokens(from: Data(full.utf8), now: now)
        #expect(tokens.accessToken == "ya29.invented")
        #expect(tokens.refreshToken == "1//invented")
        #expect(tokens.expiresAt == now.addingTimeInterval(3599))
        #expect(tokens.grantedAccess == .readWrite)

        // The user unticked archive and label on Google's page.
        let partial = #"{"access_token":"ya29.b","expires_in":3599,"scope":"https://www.googleapis.com/auth/gmail.readonly"}"#
        #expect(try GoogleOAuth.tokens(from: Data(partial.utf8)).grantedAccess == .read)

        let none = #"{"access_token":"ya29.c","expires_in":3599,"scope":"openid"}"#
        #expect(try GoogleOAuth.tokens(from: Data(none.utf8)).grantedAccess == .off)

        #expect(throws: GoogleOAuthError.provider("invalid_grant")) {
            try GoogleOAuth.tokens(from: Data(#"{"error":"invalid_grant"}"#.utf8))
        }
        #expect(throws: GoogleOAuthError.unreadableResponse) { try GoogleOAuth.tokens(from: Data("<html>".utf8)) }
    }

    // MARK: Network guard

    func everyURL() throws -> [URL] {
        let pkce = PKCE()
        return [
            try GoogleOAuth.authoriseURL(client: client, access: .readWrite, pkce: pkce, state: "s"),
            GoogleOAuth.tokenRequest(client: client, code: "c", pkce: pkce).url!,
            GoogleOAuth.refreshRequest(client: client, refreshToken: "r").url!,
            GoogleOAuth.revokeRequest(token: "r").url!
        ]
    }

    @Test func everyHostIsInTheGmailManifest() throws {
        let hosts = Set(ConnectorManifest.manifest(for: .gmail).hosts)
        for url in try everyURL() {
            #expect(url.scheme == "https")
            #expect(hosts.contains(url.host!))
        }
    }

    @Test func guardRefusesGoogleWhileGmailIsOff() throws {
        let off = gmailGuard(.off)
        for url in try everyURL() {
            #expect(throws: NetworkGuardError.hostNotAllowed(url.host!)) { try off.check(url) }
        }
        // A Gemini brain shares googleapis.com but not these hosts.
        let gemini = NetworkGuard(policy: AccessPolicy(), brain: BrainSettings(kind: .gemini))
        for url in try everyURL() {
            #expect(throws: NetworkGuardError.hostNotAllowed(url.host!)) { try gemini.check(url) }
        }
    }

    @Test func guardAllowsGoogleOnceGmailIsOn() throws {
        let on = gmailGuard(.read)
        for url in try everyURL() { try on.check(url) }
    }
}
