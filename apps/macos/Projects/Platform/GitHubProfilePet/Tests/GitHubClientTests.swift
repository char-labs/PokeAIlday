import Foundation
import Testing
@testable import GitHubProfilePet

/// Answers each request with the next canned response and records what was sent.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [(Int, String)]
    private(set) var requests: [URLRequest] = []

    init(_ replies: [(Int, String)]) { self.replies = replies }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (status, body) = lock.withLock {
            requests.append(request)
            return replies.isEmpty ? (500, "{}") : replies.removeFirst()
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }

    func body(_ index: Int) -> [String: Any] {
        let data = lock.withLock { requests[index].httpBody } ?? Data()
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    func form(_ index: Int) -> String {
        String(decoding: lock.withLock { requests[index].httpBody } ?? Data(), as: UTF8.self)
    }
}

final class SleepLog: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Duration] = []
    var slept: [Duration] { lock.withLock { values } }
    func record(_ value: Duration) { lock.withLock { values.append(value) } }
}

struct GitHubClientTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func client(_ transport: FakeTransport, sleeps: SleepLog = SleepLog()) -> GitHubClient {
        GitHubClient(clientID: "client", transport: transport, now: { Self.now }, sleep: { sleeps.record($0) })
    }

    private let code = DeviceCode(deviceCode: "dev", userCode: "ABCD-1234", verificationURL: URL(string: "https://github.com/login/device")!,
                                  interval: .seconds(5), expiry: now + 900)
    private let tokenBody = #"{"access_token":"a1","expires_in":28800,"refresh_token":"r1","refresh_token_expires_in":15897600}"#

    @Test func startingTheDeviceLoginSendsOnlyTheClientID() async throws {
        let transport = FakeTransport([(200, #"{"device_code":"dev","user_code":"ABCD-1234","verification_uri":"https://github.com/login/device","expires_in":900,"interval":5}"#)])
        let code = try await client(transport).startDeviceLogin()
        #expect(code.userCode == "ABCD-1234" && code.interval == .seconds(5) && code.expiry == Self.now + 900)
        #expect(transport.requests[0].url?.absoluteString == "https://github.com/login/device/code")
        #expect(transport.form(0) == "client_id=client")
    }

    @Test func pollingWaitsOnPendingAndSlowsDownOnRequest() async throws {
        let transport = FakeTransport([(200, #"{"error":"authorization_pending"}"#), (200, #"{"error":"slow_down"}"#), (200, tokenBody)])
        let sleeps = SleepLog()
        let tokens = try await client(transport, sleeps: sleeps).pollToken(code)
        #expect(sleeps.slept == [.seconds(5), .seconds(5), .seconds(10)])
        #expect(tokens == GitHubTokens(access: "a1", accessExpiry: Self.now + 28800, refresh: "r1", refreshExpiry: Self.now + 15_897_600))
        #expect(!transport.form(2).contains("client_secret"))
        #expect(transport.form(2).contains("grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Adevice_code"))
    }

    @Test func expiredAndDeniedCodesSurface() async {
        await #expect(throws: GitHubError.expired) {
            try await client(FakeTransport([(200, #"{"error":"expired_token"}"#)])).pollToken(code)
        }
        await #expect(throws: GitHubError.denied) {
            try await client(FakeTransport([(200, #"{"error":"access_denied"}"#)])).pollToken(code)
        }
    }

    @Test func refreshSendsNoSecret() async throws {
        let old = GitHubTokens(access: "a0", accessExpiry: Self.now, refresh: "r0", refreshExpiry: Self.now + 100)
        let transport = FakeTransport([(200, tokenBody)])
        #expect(try await client(transport).refresh(old).access == "a1")
        #expect(transport.form(0).contains("grant_type=refresh_token") && transport.form(0).contains("refresh_token=r0"))
        #expect(!transport.form(0).contains("client_secret"))
        await #expect(throws: GitHubError.badRefreshToken) {
            try await client(FakeTransport([(200, #"{"error":"bad_refresh_token"}"#)])).refresh(old)
        }
    }

    @Test func putSendsTheBotAuthorAndTheShaWhenReplacing() async throws {
        let transport = FakeTransport([(200, "{}")])
        try await client(transport).put(token: "t", login: "ash", path: "pokeailday-pet.gif", content: Data("GIF".utf8), sha: "s1")
        let request = transport.requests[0]
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.absoluteString == "https://api.github.com/repos/ash/ash/contents/pokeailday-pet.gif")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer t")
        let body = transport.body(0)
        #expect(body["message"] as? String == "chore: update PokeAIlday pet")
        #expect(body["content"] as? String == Data("GIF".utf8).base64EncodedString())
        #expect(body["sha"] as? String == "s1")
        #expect(body["author"] as? [String: String] == ["name": "pokeailday[bot]",
                                                         "email": "371698300+pokeailday[bot]@users.noreply.github.com"])
    }

    @Test func fileDecodesContentAndIsNilWhenMissing() async throws {
        let transport = FakeTransport([(200, #"{"content":"SGVs\nbG8=\n","sha":"s9"}"#), (404, "{}")])
        let file = try #require(try await client(transport).file(token: "t", login: "ash", path: "README.md"))
        #expect(String(decoding: file.content, as: UTF8.self) == "Hello" && file.sha == "s9")
        #expect(try await client(transport).file(token: "t", login: "ash", path: "README.md") == nil)
    }

    @Test func installationListFindsTheProfileRepo() async throws {
        let transport = FakeTransport([
            (200, #"{"installations":[{"id":7},{"id":8}]}"#),
            (200, #"{"repositories":[{"full_name":"ash/other"}]}"#),
            (200, #"{"repositories":[{"full_name":"Ash/ash"}]}"#),
        ])
        #expect(try await client(transport).profileRepoInstalled(token: "t", login: "ash"))
        #expect(transport.requests[2].url?.absoluteString.hasPrefix("https://api.github.com/user/installations/8/repositories") == true)
        // A cached list would hide an app installed within the last 60 seconds (2026-12-23 user report).
        #expect(transport.requests.allSatisfy { $0.cachePolicy == .reloadIgnoringLocalCacheData })
        #expect(try await client(FakeTransport([(200, #"{"installations":[]}"#)])).profileRepoInstalled(token: "t", login: "ash") == false)
    }

    @Test func statusCodesMapToErrors() async {
        for (status, error) in [(401, GitHubError.unauthorized), (403, .forbidden), (409, .conflict), (422, .conflict), (500, .http(500))] {
            await #expect(throws: error) {
                try await client(FakeTransport([(status, "{}")])).put(token: "t", login: "a", path: "p", content: Data(), sha: nil)
            }
        }
        await #expect(throws: GitHubError.notFound) {
            try await client(FakeTransport([(404, "{}")])).login(token: "t")
        }
    }
}
