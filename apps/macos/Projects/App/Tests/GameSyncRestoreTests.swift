import Foundation
import Testing

private final class RestoreProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var payload = Data()
    nonisolated(unsafe) static var methods: [String] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.methods.append(request.httpMethod ?? "")
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.payload)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor
@Suite(.serialized)
struct GameSyncRestoreTests {
    @Test func optionalMissingResponsesDoNotMakeRequiredResponsesOptional() async throws {
        for status in [204, 404] {
            let (client, defaults, session, suite) = fixture(status: status)
            defer { session.invalidateAndCancel(); defaults.removePersistentDomain(forName: suite) }
            #expect(try await !client.inspectExistingSave())
            do {
                _ = try await client.fetchGamePolicy()
                Issue.record("Required response must fail for \(status)")
            } catch {}
            #expect(RestoreProtocol.methods == ["GET", "GET"])
        }
    }

    @Test func requiredPolicyStillDecodesAndOptionalConflictRequiresReview() async throws {
        let (client, defaults, session, suite) = fixture(status: 200,
            payload: #"{"policyVersion":1,"roster":{"maximumPokemonCount":6}}"#)
        defer { session.invalidateAndCancel(); defaults.removePersistentDomain(forName: suite) }
        #expect(try await client.fetchGamePolicy().roster.maximumPokemonCount == 6)
        RestoreProtocol.status = 409
        RestoreProtocol.payload = Data(#"{"current":{"version":1}}"#.utf8)
        do { _ = try await client.inspectExistingSave(); Issue.record("Conflict is not an absent save") } catch {}
        #expect(client.requiresSaveReview)
    }

    private func fixture(status: Int, payload: String = "") -> (GameSyncClient, UserDefaults, URLSession, String) {
        RestoreProtocol.status = status
        RestoreProtocol.payload = Data(payload.utf8)
        RestoreProtocol.methods = []
        let suite = "sync-restore-test-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RestoreProtocol.self]
        let session = URLSession(configuration: config)
        return (GameSyncClient(defaults: defaults, transport: session, sessionKey: suite), defaults, session, suite)
    }

    @Test func missingSaveDoesNotUploadBlankGame() async throws {
        let (client, defaults, session, suite) = fixture(status: 404)
        defer { session.invalidateAndCancel(); defaults.removePersistentDomain(forName: suite) }
        let found = try await client.inspectExistingSave()
        #expect(!found && !client.requiresSaveReview && !client.hasPendingConflict)
        #expect(RestoreProtocol.methods == ["GET"])
    }

    @Test func existingSaveRequiresExplicitChoiceWithoutWriting() async throws {
        let payload = #"{"version":7,"schemaVersion":1,"state":{"pokemon":[],"serverAuthority":true},"updatedAt":"2026-11-06T00:00:00Z"}"#
        let (client, defaults, session, suite) = fixture(status: 200, payload: payload)
        defer { session.invalidateAndCancel(); defaults.removePersistentDomain(forName: suite) }
        #expect(try await client.inspectExistingSave())
        #expect(client.hasPendingConflict)
        await client.sync(state: Data("{}".utf8))
        #expect(client.hasPendingConflict && RestoreProtocol.methods == ["GET"])
        #expect(client.resolveConflict(useServer: true) != nil)
        #expect(!client.hasPendingConflict)
        #expect(RestoreProtocol.methods == ["GET"])
    }

    @Test func failedOrMalformedProbeBlocksUploadsAcrossRestartAndCanRetry() async throws {
        for status in [500, 200] {
            let (client, defaults, session, suite) = fixture(status: status, payload: "not-json")
            defer { session.invalidateAndCancel(); defaults.removePersistentDomain(forName: suite) }
            do { _ = try await client.inspectExistingSave(); Issue.record("Probe should fail") } catch {}
            #expect(client.requiresSaveReview)
            await client.sync(state: Data("{}".utf8))
            let restarted = GameSyncClient(defaults: defaults, transport: session, sessionKey: suite)
            #expect(restarted.requiresSaveReview)
            await restarted.sync(state: Data("{}".utf8))
            #expect(RestoreProtocol.methods == ["GET"])
            RestoreProtocol.status = 404
            #expect(try await !restarted.inspectExistingSave())
            #expect(!restarted.requiresSaveReview && RestoreProtocol.methods == ["GET", "GET"])
        }
    }
}
