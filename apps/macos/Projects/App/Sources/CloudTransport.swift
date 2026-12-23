import AppKit
import AppUpdates
import AuthenticationServices
import Foundation

enum CloudError: Error { case http(Int), invalidResponse, expired }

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
        guard let value, let url = URL(string: value), let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.fragment == nil, url.query == nil,
              url.path.isEmpty || url.path == "/" else { return nil }
        #if DEBUG
        if url.scheme == "http", ["127.0.0.1", "localhost"].contains(host) { return url }
        #endif
        return url.scheme == "https" ? url : nil
    }

    init(origin: URL, defaults: UserDefaults, session: URLSession = URLSession(configuration: .ephemeral),
         read: (() -> String?)? = nil, persist: ((String?) throws -> Void)? = nil) {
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

    func login() async throws {
        guard var components = URLComponents(url: origin.appending(path: "v1/auth/github/start"), resolvingAgainstBaseURL: false)
        else { throw CloudError.invalidResponse }
        components.queryItems = [URLQueryItem(name: "deviceId", value: device.uuidString),
                                 URLQueryItem(name: "deviceName", value: "Mac \(device.uuidString.prefix(6))")]
        guard let url = components.url else { throw CloudError.invalidResponse }
        defer { auth = nil }
        let code: String = try await withCheckedThrowingContinuation { result in
            let web = ASWebAuthenticationSession(url: url, callbackURLScheme: "pokeailday") { callback, error in
                guard let callback, callback.scheme == "pokeailday", callback.host == "auth", callback.path == "/callback",
                      let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value,
                      !code.isEmpty else { result.resume(throwing: error ?? CloudError.invalidResponse); return }
                result.resume(returning: code)
            }
            web.presentationContextProvider = self
            auth = web
            if !web.start() { result.resume(throwing: CloudError.invalidResponse) }
        }
        let data = try await send("/v1/auth/session/exchange", method: "POST", body: JSONEncoder().encode(["code": code]))
        try accept(data)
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
