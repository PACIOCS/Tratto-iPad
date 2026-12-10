import AuthenticationServices
import CryptoKit
import Foundation
import Security
import UIKit

/// Accesso a Google con OAuth 2.0 per le app native: ASWebAuthenticationSession + PKCE, client di tipo iOS
/// (nessun segreto). Il refresh token sta nel Portachiavi, l'access token resta in memoria e si rinnova da solo.
/// È l'equivalente di Identity.getAuthorizationClient di Android (Drive.authorize / silentToken).
actor DriveAuth {
    static let shared = DriveAuth()

    private static let authURL = "https://accounts.google.com/o/oauth2/v2/auth"
    private static let tokenURL = "https://oauth2.googleapis.com/token"
    private static let revokeURL = "https://oauth2.googleapis.com/revoke"

    private var access = ""
    private var expires = Date.distantPast

    /// C'è un account collegato (refresh token salvato).
    nonisolated var hasAccount: Bool { Keychain.read() != nil }

    /// Access token valido senza mostrare nulla (per il backup in background).
    /// Lancia `DriveError.needsConsent` se serve di nuovo il permesso.
    func token() async throws -> String {
        if !access.isEmpty && expires.timeIntervalSinceNow > 60 { return access }
        guard DriveConfig.isConfigured else { throw DriveError.notConfigured }
        guard let refresh = Keychain.read() else { throw DriveError.needsConsent }
        let r: TokenResponse
        do {
            r = try await Self.post(Self.tokenURL, [
                "client_id": DriveConfig.clientID, "grant_type": "refresh_token", "refresh_token": refresh,
            ])
        } catch DriveError.oauth(let code, _) where code == "invalid_grant" {
            // permesso revocato dall'account Google o token scaduto: serve di nuovo il consenso
            Keychain.delete()
            throw DriveError.needsConsent
        }
        remember(r)
        return access
    }

    /// Accesso interattivo: scelta dell'account e consenso nel browser di sistema. Salva il refresh token.
    func signIn() async throws -> String {
        guard DriveConfig.isConfigured else { throw DriveError.notConfigured }
        let verifier = Self.randomURLSafe(48)
        let challenge = Self.base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = Self.randomURLSafe(16)
        var c = URLComponents(string: Self.authURL)!
        c.queryItems = [
            URLQueryItem(name: "client_id", value: DriveConfig.clientID),
            URLQueryItem(name: "redirect_uri", value: DriveConfig.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: DriveConfig.scope),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "prompt", value: "select_account"),
        ]
        let callback = try await WebLogin.run(url: c.url!, scheme: DriveConfig.callbackScheme)
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func item(_ n: String) -> String? { items.first { $0.name == n }?.value }
        if let e = item("error") { throw e == "access_denied" ? DriveError.denied : DriveError.oauth(e, nil) }
        guard item("state") == state, let code = item("code"), !code.isEmpty else { throw DriveError.badResponse }
        let r: TokenResponse = try await Self.post(Self.tokenURL, [
            "client_id": DriveConfig.clientID, "grant_type": "authorization_code", "code": code,
            "code_verifier": verifier, "redirect_uri": DriveConfig.redirectURI,
        ])
        guard let refresh = r.refresh_token, !refresh.isEmpty else { throw DriveError.badResponse }
        // senza il permesso per Drive (casella tolta nel consenso) non serve a nulla
        if let s = r.scope, !s.split(separator: " ").contains(Substring(DriveConfig.scope)) { throw DriveError.denied }
        Keychain.save(refresh)
        remember(r)
        return access
    }

    /// Scollega: revoca il permesso presso Google (se c'è rete) e cancella il token dal Portachiavi.
    func signOut() async {
        let t = Keychain.read()
        Keychain.delete()
        access = ""
        expires = .distantPast
        if let t { _ = try? await Self.send(Self.revokeURL, ["token": t]) }
    }

    /// Dopo un 401 di Drive: l'access token non vale più.
    func invalidate() {
        access = ""
        expires = .distantPast
    }

    private func remember(_ r: TokenResponse) {
        access = r.access_token ?? ""
        expires = Date().addingTimeInterval(TimeInterval(r.expires_in ?? 3600))
        if access.isEmpty { expires = .distantPast }
    }

    // MARK: - Rete

    private struct TokenResponse: Decodable {
        var access_token: String?
        var expires_in: Int?
        var refresh_token: String?
        var scope: String?
    }

    private struct OAuthError: Decodable {
        var error: String?
        var error_description: String?
    }

    private static func post<T: Decodable>(_ url: String, _ form: [String: String]) async throws -> T {
        let data = try await send(url, form)
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw DriveError.badResponse }
    }

    /// POST di un modulo; lancia l'errore OAuth di Google se la risposta non è 2xx.
    @discardableResult
    private static func send(_ url: String, _ form: [String: String]) async throws -> Data {
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(form.map { "\(DriveNet.enc($0.key))=\(DriveNet.enc($0.value))" }.joined(separator: "&").utf8)
        let (data, resp) = try await DriveNet.session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            if let e = try? JSONDecoder().decode(OAuthError.self, from: data), let err = e.error {
                throw DriveError.oauth(err, e.error_description)
            }
            throw DriveError.http(code, String(data: data, encoding: .utf8) ?? "")
        }
        return data
    }

    private static func randomURLSafe(_ bytes: Int) -> String {
        var b = [UInt8](repeating: 0, count: bytes)
        if SecRandomCopyBytes(kSecRandomDefault, bytes, &b) != errSecSuccess {
            for i in b.indices { b[i] = UInt8.random(in: 0...255) }
        }
        return base64url(Data(b))
    }

    private static func base64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// MARK: - Finestra di accesso

/// Apre la pagina di accesso di Google nel browser di sistema e restituisce l'URL di ritorno (redirect).
private final class WebLogin: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let anchor: ASPresentationAnchor
    private var session: ASWebAuthenticationSession?

    private init(anchor: ASPresentationAnchor) { self.anchor = anchor }

    @MainActor
    static func run(url: URL, scheme: String) async throws -> URL {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first ?? UIWindow()
        let login = WebLogin(anchor: window)
        return try await withCheckedThrowingContinuation { cont in
            let done: (URL?, Error?) -> Void = { url, error in
                login.session = nil // tiene viva la sessione fino alla risposta
                if let url { cont.resume(returning: url); return }
                if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin {
                    cont.resume(throwing: DriveError.cancelled)
                } else {
                    cont.resume(throwing: error ?? DriveError.cancelled)
                }
            }
            let s: ASWebAuthenticationSession
            if #available(iOS 17.4, *) {
                s = ASWebAuthenticationSession(url: url, callback: .customScheme(scheme), completionHandler: done)
            } else {
                s = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme, completionHandler: done)
            }
            // si riusa l'accesso a Google già fatto in Safari
            s.prefersEphemeralWebBrowserSession = false
            s.presentationContextProvider = login
            login.session = s
            if !s.start() { login.session = nil; cont.resume(throwing: DriveError.cancelled) }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { anchor }
}

// MARK: - Portachiavi

/// Refresh token di Google nel Portachiavi (solo su questo dispositivo, leggibile dopo il primo sblocco).
enum Keychain {
    private static let service = "dev.paciocs.tratto.drive"
    private static let account = "google-refresh-token"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data,
              let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    static func save(_ value: String) {
        delete()
        var q = query
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete() { SecItemDelete(query as CFDictionary) }
}
