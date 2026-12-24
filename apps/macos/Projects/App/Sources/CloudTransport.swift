import AppKit
import AppUpdates
import AuthenticationServices
import CryptoKit
import Foundation
import PetDomain

enum CloudError: Error { case http(Int), invalidResponse, expired, signInFailed, accountInUse }

/// A short-lived HTTP operation may fail, but it never switches the game into server-authoritative mode.
@MainActor
final class CloudTransport: NSObject, ASWebAuthenticationPresentationContextProviding {
    struct Session: Codable {
        let userId: UUID
        let token: String
        let expiresAt: Date
    }
    let origin: URL
    private let session: URLSession
    private let persist: (String?) throws -> Void
    private var authenticating = false
    private let browser: ((URL) async throws -> URL)?
    private var auth: ASWebAuthenticationSession?
    private var credentials: Session?
    var owner: UUID? { credentials?.userId }
    let scope: String
    let device: UUID

    static var configuredOrigin: URL? {
        var value = Bundle.main.object(forInfoDictionaryKey: "PokeAIldayCloudOrigin") as? String
        #if DEBUG
        value = ProcessInfo.processInfo.environment["POKEAILDAY_API_URL"] ?? value
        #endif
        return validatedOrigin(value)
    }

    static func validatedOrigin(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value), let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.fragment == nil, url.query == nil,
              url.path.isEmpty || url.path == "/" else { return nil }
        #if DEBUG
        if url.scheme == "http", ["127.0.0.1", "localhost"].contains(host) { return url }
        #endif
        return url.scheme == "https" ? url : nil
    }

    init(origin: URL, defaults: UserDefaults, session: URLSession = URLSession(configuration: .ephemeral),
         read: (() -> String?)? = nil, persist: ((String?) throws -> Void)? = nil,
         browser: ((URL) async throws -> URL)? = nil) {
        self.browser = browser
        self.origin = origin
        self.session = session
        let key = "cloud.\(Bundle.main.bundleIdentifier ?? "mac").\(origin.absoluteString)"
        scope = key
        self.device = defaults.string(forKey: key + ".device").flatMap(UUID.init(uuidString:)) ?? UUID()
        defaults.set(device.uuidString, forKey: key + ".device")
        let load = read ?? { Keychain.read(key: key) }
        self.persist = persist ?? { value in
            if let value { try Keychain.write(value, key: key) } else { Keychain.delete(key: key) }
        }
        super.init()
        if defaults.bool(forKey: key + ".signedIn"), let text = load() {
            credentials = try? JSONDecoder().decode(Session.self, from: Data(text.utf8))
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
    }

    enum Provider: String, Codable, CaseIterable { case github, google }

    /// Only the opaque attempt ID goes to the website. The verifier and state belong to this invocation.
    struct Attempt {
        let verifier = randomToken()
        let state = randomToken()

        private static func randomToken() -> String {
            var generator = SystemRandomNumberGenerator()
            return encode(Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
        }

        private static func encode(_ data: Data) -> String {
            data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }

        var challenge: String { Self.encode(Data(SHA256.hash(data: Data(verifier.utf8)))) }

        private static func isToken(_ value: String) -> Bool {
            value.utf8.count == 43 && value.utf8.allSatisfy { byte in
                (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) || byte == 45 || byte == 95
            }
        }

        func website(id: String, linking provider: Provider?, language: AppLanguage) throws -> URL {
            guard Self.isToken(id) else { throw CloudError.invalidResponse }
            let path = language == .english ? "/en/login/" : "/login/"
            let link = provider.map { "&provider=\($0.rawValue)" } ?? ""
            guard let url = URL(string: "https://pokeailday.com\(path)#attempt=\(id)\(link)") else { throw CloudError.invalidResponse }
            return url
        }

        func code(from callback: URL) throws -> String {
            guard let url = URLComponents(url: callback, resolvingAgainstBaseURL: false),
                  url.scheme == "pokeailday", url.host == "auth", url.percentEncodedPath == "/callback",
                  url.fragment == nil, url.user == nil, url.password == nil, url.port == nil,
                  let items = url.queryItems, items.count == 2,
                  items.first(where: { $0.name == "state" })?.value == state else { throw CloudError.signInFailed }
            if items.first(where: { $0.name == "error" })?.value == "access_denied" { throw CancellationError() }
            guard let code = items.first(where: { $0.name == "code" })?.value,
                  code.hasPrefix("app."), Self.isToken(String(code.dropFirst(4))) else { throw CloudError.signInFailed }
            return code
        }
    }

    func login(linking provider: Provider? = nil) async throws {
        struct Reply: Decodable { let attemptId: String }
        let original = owner
        guard (provider == nil) == (original == nil), !authenticating else { throw CloudError.signInFailed }
        authenticating = true
        defer { authenticating = false }
        let attempt = Attempt()
        var fields = ["deviceId": device.uuidString, "deviceName": "Mac \(device.uuidString.prefix(6))",
                      "codeChallenge": attempt.challenge, "state": attempt.state]
        fields["linkProvider"] = provider?.rawValue
        let body = try JSONEncoder().encode(fields)
        let response: Data
        if provider != nil {
            response = try await authorized("/v1/auth/attempts", method: "POST", body: body)
        } else {
            response = try await send("/v1/auth/attempts", method: "POST", body: body)
        }
        let id = try JSONDecoder().decode(Reply.self, from: response).attemptId
        let url = try attempt.website(id: id, linking: provider, language: L10n.language)
        let callback: URL
        if let browser { callback = try await browser(url) }
        else { callback = try await authenticate(url) }
        let code = try attempt.code(from: callback)
        guard original == owner else { throw CloudError.signInFailed }
        let exchange = ["code": code, "deviceId": device.uuidString, "codeVerifier": attempt.verifier]
        do {
            let data = try await send("/v1/auth/session/exchange", method: "POST", body: JSONEncoder().encode(exchange))
            guard original == owner else { throw CloudError.signInFailed }
            try accept(data)
        } catch CloudError.http(409) {
            throw CloudError.accountInUse
        } catch {
            // Failure of a one-use login code says nothing about the existing session.
            throw CloudError.signInFailed
        }
    }

    private func authenticate(_ url: URL) async throws -> URL {
        defer { auth = nil }
        return try await withCheckedThrowingContinuation { result in
            let web = ASWebAuthenticationSession(url: url, callbackURLScheme: "pokeailday") { callback, error in
                if let callback { result.resume(returning: callback) }
                else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                    result.resume(throwing: CancellationError())
                } else { result.resume(throwing: CloudError.signInFailed) }
            }
            web.presentationContextProvider = self
            auth = web
            if !web.start() { result.resume(throwing: CloudError.signInFailed) }
        }
    }

    func clear() {
        credentials = nil
        try? persist(nil)
    }

    nonisolated static func wireDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { value in
            let raw = try value.singleValueContainer().decode(String.self)
            if let date = try? Date(raw, strategy: .iso8601.time(includingFractionalSeconds: true)) { return date }
            return try Date(raw, strategy: .iso8601)
        }
        return decoder
    }

    private func accept(_ data: Data) throws {
        let session = try Self.wireDecoder().decode(Session.self, from: data)
        guard !session.token.isEmpty, session.expiresAt > Date(), owner == nil || owner == session.userId else { throw CloudError.invalidResponse }
        try persist(String(decoding: JSONEncoder().encode(session), as: UTF8.self))
        credentials = session
    }

    func authorized(_ path: String, method: String, body: Data?) async throws -> Data {
        guard let session = credentials else { throw CloudError.expired }
        if session.expiresAt.timeIntervalSinceNow < 86_400 {
            let data = try await send("/v1/auth/session/refresh", method: "POST", token: session.token)
            guard session.token == credentials?.token else { throw CloudError.expired }
            try accept(data)
        }
        guard let token = credentials?.token else { throw CloudError.expired }
        let data = try await send(path, method: method, body: body, token: token)
        guard credentials?.token == token else { throw CloudError.expired }
        return data
    }

    private func send(_ path: String, method: String, body: Data? = nil, token: String? = nil) async throws -> Data {
        var request = URLRequest(url: origin.appending(path: path), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.httpMethod = method
        request.httpBody = body
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        AppUpdateIdentity.current.apply(to: &request)
        let (data, response) = try await session.data(for: request, delegate: CloudNoRedirect())
        guard let http = response as? HTTPURLResponse else { throw CloudError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw CloudError.http(http.statusCode) }
        return data
    }
}

private final class CloudNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
