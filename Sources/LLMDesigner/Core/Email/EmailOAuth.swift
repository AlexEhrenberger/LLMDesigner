import AppKit
import AuthenticationServices
import CryptoKit
import Foundation

/// The tokens Microsoft answers with. The access token lives about an hour, in memory only.
struct OAuthTokens: Sendable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date
}

/// Signing in at Microsoft for Outlook's IMAP and SMTP (OAuth 2.0 with PKCE, a public client without secret). The
/// person registers the app once in Microsoft Entra and enters its client ID; the sign-in runs in a browser sheet
/// (`ASWebAuthenticationSession`) that hands the answer back through a URL scheme, so nothing on this Mac has to
/// listen on a port.
struct MicrosoftOAuth: Sendable {
    static let scopes = "offline_access https://outlook.office.com/IMAP.AccessAsUser.All https://outlook.office.com/SMTP.Send"
    static let bundleID = "app.llmdesigner.LLMDesigner"
    /// What Entra makes of the platform "iOS/macOS" with the app's bundle ID.
    static let callbackScheme = "msauth.\(bundleID)"
    static var redirectURI: String { "\(callbackScheme)://auth" }

    var clientID: String
    var tenant: String

    private var base: String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-."))
        let clean = tenant.unicodeScalars.allSatisfy(allowed.contains) && !tenant.isEmpty ? tenant : EmailAccount.defaultTenant
        return "https://login.microsoftonline.com/\(clean)/oauth2/v2.0"
    }

    /// A client ID is a GUID; anything else would only lead to an error page at Microsoft.
    static func isClientID(_ text: String) -> Bool {
        UUID(uuidString: text.trimmingCharacters(in: .whitespaces)) != nil
    }

    /// PKCE: the verifier stays here, Microsoft only sees its hash until the code is exchanged.
    static func pkce() -> (verifier: String, challenge: String) {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = base64URL(Data(bytes))
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        return (verifier, challenge)
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    func authorizeURL(state: String, challenge: String, loginHint: String) -> URL {
        var components = URLComponents(string: "\(base)/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "response_mode", value: "query"),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "login_hint", value: loginHint),
            URLQueryItem(name: "prompt", value: "select_account"),
        ]
        return components.url!
    }

    private func tokenRequest(_ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: URL(string: "\(base)/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = Data(fields.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&").utf8)
        return request
    }

    func codeRequest(code: String, verifier: String) -> URLRequest {
        tokenRequest(["client_id": clientID, "grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirectURI,
                      "code_verifier": verifier, "scope": Self.scopes])
    }

    func refreshRequest(refreshToken: String) -> URLRequest {
        tokenRequest(["client_id": clientID, "grant_type": "refresh_token", "refresh_token": refreshToken, "scope": Self.scopes])
    }

    /// The tokens, or Microsoft's own explanation of what went wrong (it names no token).
    static func tokens(from data: Data, now: Date = Date()) throws -> OAuthTokens {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let access = object["access_token"] as? String, !access.isEmpty {
            let lifetime = (object["expires_in"] as? Double) ?? Double(object["expires_in"] as? String ?? "") ?? 3600
            return OAuthTokens(accessToken: access, refreshToken: object["refresh_token"] as? String, expiresAt: now.addingTimeInterval(lifetime))
        }
        let code = object["error"] as? String ?? "unbekannt"
        let description = (object["error_description"] as? String).map { MailError.shortened($0) } ?? ""
        let hint = code == "invalid_grant" ? " Bitte das Konto neu anmelden." : ""
        throw MailError.unusableCredential("Microsoft lehnt die Anmeldung ab (\(code)). \(description)\(hint)")
    }

    /// The code from the URL Microsoft sent back, after checking that it answers our own request.
    static func code(from callback: URL, state: String) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let error = value("error") {
            throw MailError.unusableCredential("Microsoft hat die Anmeldung nicht abgeschlossen (\(error)). \(MailError.shortened(value("error_description") ?? ""))")
        }
        guard value("state") == state else {
            throw MailError.unusableCredential("Die Antwort von Microsoft passt nicht zu dieser Anmeldung.")
        }
        guard let code = value("code"), !code.isEmpty else {
            throw MailError.unusableCredential("Microsoft hat keinen Anmeldecode geschickt.")
        }
        return code
    }
}

/// The token endpoint, replaceable in tests.
typealias OAuthTokenFetcher = @Sendable (URLRequest) async throws -> Data

enum OAuthHTTP {
    static let fetch: OAuthTokenFetcher = { request in
        do {
            let (data, _) = try await URLSession(configuration: .ephemeral).data(for: request)
            return data
        } catch {
            throw MailError.connection(host: request.url?.host ?? "Microsoft", reason: error.localizedDescription)
        }
    }
}

/// The browser sheet for the Microsoft sign-in. It shares no cookies with Safari and keeps none afterwards.
@MainActor
final class OAuthBrowserSession: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func run(_ url: URL, scheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callback: .customScheme(scheme)) { callback, error in
                if let callback {
                    continuation.resume(returning: callback)
                } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(throwing: CancellationError())
                } else {
                    continuation.resume(throwing: MailError.unusableCredential("Die Anmeldung bei Microsoft ist fehlgeschlagen: \(error?.localizedDescription ?? "ohne Antwort")"))
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = true
            self.session = session
            if !session.start() {
                continuation.resume(throwing: MailError.unusableCredential("Das Anmeldefenster von Microsoft ließ sich nicht öffnen."))
            }
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated { NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible } ?? NSWindow() }
    }
}
