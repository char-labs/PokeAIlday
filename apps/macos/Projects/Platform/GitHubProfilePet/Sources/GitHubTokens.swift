import Foundation

/// A GitHub App user token from the device flow: 8-hour access, 6-month refresh, both refreshed without a secret.
public struct GitHubTokens: Codable, Equatable, Sendable {
    public let access: String
    public let accessExpiry: Date
    public let refresh: String
    public let refreshExpiry: Date

    public init(access: String, accessExpiry: Date, refresh: String, refreshExpiry: Date) {
        self.access = access
        self.accessExpiry = accessExpiry
        self.refresh = refresh
        self.refreshExpiry = refreshExpiry
    }
}

/// A device-flow code the user types at `verificationURL`.
public struct DeviceCode: Equatable, Sendable {
    public let deviceCode: String
    public let userCode: String
    public let verificationURL: URL
    public let interval: Duration
    public let expiry: Date

    public init(deviceCode: String, userCode: String, verificationURL: URL, interval: Duration, expiry: Date) {
        self.deviceCode = deviceCode
        self.userCode = userCode
        self.verificationURL = verificationURL
        self.interval = interval
        self.expiry = expiry
    }
}

public enum GitHubError: Error, Equatable, Sendable {
    case authorizationPending, slowDown, expired, denied, badRefreshToken
    case unauthorized, forbidden, notFound, conflict
    case http(Int)
    case malformed
}

/// Where the app's requests go; `URLSession` in the app, a recording fake in tests.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

extension URLSession: HTTPTransport {
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GitHubError.malformed }
        return (data, http)
    }
}
