import Foundation
import AuthenticationServices
import CryptoKit
import UIKit

/// Google OAuth 2.0 client for installed apps with PKCE.
///
/// Flow:
///   1. `signIn()` opens an `ASWebAuthenticationSession` against
///      https://accounts.google.com/o/oauth2/v2/auth with PKCE (S256).
///   2. Google redirects to <reversedClientID>:/oauth2redirect?code=...
///   3. We exchange the code at https://oauth2.googleapis.com/token for
///      an access + refresh token, persisted via `AuthStore`.
///   4. `validAccessToken()` returns a non-expired access token,
///      transparently refreshing if needed.
///
/// Configuration is read from Info.plist:
///   - `GoogleOAuthClientID`        — full iOS client ID
///   - `GoogleOAuthRedirectScheme`  — reversed client ID, also registered in CFBundleURLTypes
@MainActor
final class GoogleAuthService: ObservableObject {

    enum AuthError: LocalizedError {
        case missingConfiguration
        case userCancelled
        case oauthFailure(String)
        case noRefreshToken
        case malformedResponse

        var errorDescription: String? {
            switch self {
            case .missingConfiguration: return "Google OAuth client ID is not configured."
            case .userCancelled:        return "Sign-in was cancelled."
            case .oauthFailure(let m):  return m
            case .noRefreshToken:       return "No refresh token; please sign in again."
            case .malformedResponse:    return "Unexpected response from Google."
            }
        }
    }

    @Published private(set) var tokens: AuthStore.Tokens?
    @Published private(set) var isAuthenticating = false

    /// Photos Library scope sufficient for uploading and reading items the app created.
    private static let scopes = "https://www.googleapis.com/auth/photoslibrary.appendonly https://www.googleapis.com/auth/photoslibrary.readonly.appcreateddata"

    /// Endpoint the user agent loads.
    private static let authorizeURL = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
    /// Endpoint where we exchange the auth code and refresh tokens.
    private static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!

    private var webAuthSession: ASWebAuthenticationSession?
    /// Holds the protocol conformance off-actor so AuthenticationServices'
    /// nonisolated callback can resolve the anchor without crossing isolation.
    private let presentationCoordinator = AuthPresentationCoordinator()

    var isSignedIn: Bool { tokens != nil }

    init() {
        self.tokens = AuthStore.load()
    }

    func attachPresentationAnchor(_ window: UIWindow?) {
        presentationCoordinator.window = window
    }

    // MARK: - Public API

    /// Returns a fresh access token, refreshing if necessary. Throws on hard auth failure
    /// (callers should treat that as a sign-out trigger).
    func validAccessToken() async throws -> String {
        guard let current = tokens else { throw AuthError.noRefreshToken }
        if !current.isExpired { return current.accessToken }
        return try await refreshAccessToken(using: current)
    }

    func signIn() async throws {
        guard let config = Self.config else { throw AuthError.missingConfiguration }
        isAuthenticating = true
        defer { isAuthenticating = false }
        EventLogger.shared.log(.authStart)

        let verifier = Self.makeCodeVerifier()
        let challenge = Self.codeChallenge(for: verifier)
        let state = UUID().uuidString
        let redirectURI = "\(config.redirectScheme):/oauth2redirect"

        var components = URLComponents(url: Self.authorizeURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
        ]

        let callbackURL: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: components.url!,
                callbackURLScheme: config.redirectScheme
            ) { url, error in
                if let error {
                    let nsError = error as NSError
                    if nsError.code == ASWebAuthenticationSessionError.canceledLogin.rawValue {
                        continuation.resume(throwing: AuthError.userCancelled)
                    } else {
                        continuation.resume(throwing: AuthError.oauthFailure(error.localizedDescription))
                    }
                    return
                }
                guard let url else {
                    continuation.resume(throwing: AuthError.malformedResponse)
                    return
                }
                continuation.resume(returning: url)
            }
            session.presentationContextProvider = self.presentationCoordinator
            session.prefersEphemeralWebBrowserSession = false
            self.webAuthSession = session
            session.start()
        }

        // Validate state and extract the auth code.
        guard
            let comps = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
            let returnedState = comps.queryItems?.first(where: { $0.name == "state" })?.value,
            returnedState == state,
            let code = comps.queryItems?.first(where: { $0.name == "code" })?.value
        else {
            throw AuthError.oauthFailure("OAuth response missing code or state mismatch.")
        }

        let exchanged = try await exchangeCode(code, verifier: verifier, redirectURI: redirectURI, config: config)
        try persist(exchanged)
        EventLogger.shared.log(.authSuccess)
    }

    func signOut() {
        AuthStore.clear()
        tokens = nil
        EventLogger.shared.log(.authSignOut)
    }

    // MARK: - Token exchange / refresh

    private func exchangeCode(_ code: String,
                              verifier: String,
                              redirectURI: String,
                              config: Config) async throws -> AuthStore.Tokens {
        var request = URLRequest(url: Self.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = [
            "client_id": config.clientID,
            "code": code,
            "code_verifier": verifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI,
        ]
        request.httpBody = Self.encodeFormURLEncoded(body).data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.assertSuccess(response, data: data)
        return try parseTokenResponse(data, fallbackRefresh: nil)
    }

    private func refreshAccessToken(using current: AuthStore.Tokens) async throws -> String {
        guard let config = Self.config else { throw AuthError.missingConfiguration }
        guard let refreshToken = current.refreshToken else {
            // No refresh token — force a full re-auth.
            signOut()
            throw AuthError.noRefreshToken
        }
        var request = URLRequest(url: Self.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = [
            "client_id": config.clientID,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token",
        ]
        request.httpBody = Self.encodeFormURLEncoded(body).data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        do {
            try Self.assertSuccess(response, data: data)
        } catch {
            // Refresh failed (likely revoked): clear local state.
            signOut()
            throw error
        }
        let refreshed = try parseTokenResponse(data, fallbackRefresh: refreshToken)
        try persist(refreshed)
        return refreshed.accessToken
    }

    private func parseTokenResponse(_ data: Data, fallbackRefresh: String?) throws -> AuthStore.Tokens {
        struct Response: Decodable {
            let access_token: String
            let refresh_token: String?
            let expires_in: Int
            let scope: String?
        }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        return AuthStore.Tokens(
            accessToken: decoded.access_token,
            refreshToken: decoded.refresh_token ?? fallbackRefresh,
            expiresAt: Date().addingTimeInterval(TimeInterval(decoded.expires_in)),
            scope: decoded.scope ?? Self.scopes,
            account: tokens?.account
        )
    }

    private func persist(_ tokens: AuthStore.Tokens) throws {
        try AuthStore.save(tokens)
        self.tokens = tokens
    }

    // MARK: - Helpers

    private struct Config {
        let clientID: String
        let redirectScheme: String
    }

    private static var config: Config? {
        guard
            let clientID = Bundle.main.object(forInfoDictionaryKey: "GoogleOAuthClientID") as? String,
            let scheme   = Bundle.main.object(forInfoDictionaryKey: "GoogleOAuthRedirectScheme") as? String,
            !clientID.contains("YOUR_GOOGLE_OAUTH_CLIENT_ID"),
            !scheme.contains("YOUR_REVERSED_CLIENT_ID")
        else { return nil }
        return Config(clientID: clientID, redirectScheme: scheme)
    }

    static var isConfigured: Bool { config != nil }

    private static func encodeFormURLEncoded(_ params: [String: String]) -> String {
        params
            .map { "\($0.key.urlQueryEncoded)=\($0.value.urlQueryEncoded)" }
            .joined(separator: "&")
    }

    private static func assertSuccess(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw AuthError.malformedResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "<binary>"
            throw AuthError.oauthFailure("HTTP \(http.statusCode): \(body)")
        }
    }

    private static func makeCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URLEncodedString
    }

    private static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64URLEncodedString
    }
}

// MARK: - ASWebAuthenticationPresentationContextProviding

/// Tiny non-actor-isolated NSObject that owns the presentation anchor and
/// fulfills `ASWebAuthenticationPresentationContextProviding`. Held by the
/// (@MainActor) `GoogleAuthService` so the protocol's non-isolated callback
/// can resolve the anchor without crossing actor boundaries.
final class AuthPresentationCoordinator: NSObject, ASWebAuthenticationPresentationContextProviding {
    weak var window: UIWindow?

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        if let window { return window }
        return UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow }) ?? ASPresentationAnchor()
    }
}

// MARK: - String / Data helpers

private extension String {
    /// RFC 3986 query-encoding (allow only unreserved characters).
    var urlQueryEncoded: String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return addingPercentEncoding(withAllowedCharacters: allowed) ?? self
    }
}

private extension Data {
    /// base64url (RFC 4648 §5) without padding.
    var base64URLEncodedString: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
