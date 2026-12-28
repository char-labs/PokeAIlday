import Foundation
import PetDomain
import Testing
@testable import AppUpdates

struct StaticReleaseFeedTests {
    private let feedURL = URL(string: "https://pokeailday.vercel.app/releases/latest.json")!
    private let identity = AppUpdateIdentity(build: 1, version: "0.1.0", osVersion: "14.0.0", architecture: "arm64")

    private func feed(version: String = "0.1.1", build: Int64 = 2, page: String = "https://pokeailday.vercel.app/#download",
                      notes: String = "새 기능") throws -> StaticReleaseFeed {
        let json = """
        {"version":"\(version)","build":\(build),
         "downloadPage":{"ko":"\(page)","en":"https://pokeailday.vercel.app/en/#download"},
         "notes":{"ko":"\(notes)","en":"New"}}
        """
        return try JSONDecoder().decode(StaticReleaseFeed.self, from: Data(json.utf8))
    }

    @Test func newerBuildOffersManualDownloadInTheAppLanguage() throws {
        let policy = try feed().policy(feedURL: feedURL, identity: identity, language: .korean)
        #expect(policy.decision == .optional)
        #expect(policy.currentBuild == identity.build)
        #expect(policy.targetRelease?.version == "0.1.1")
        #expect(policy.targetRelease?.releaseNotes == "새 기능")
        #expect(policy.targetRelease?.downloadPageURL?.absoluteString == "https://pokeailday.vercel.app/#download")
        let english = try feed().policy(feedURL: feedURL, identity: identity, language: .english)
        #expect(english.targetRelease?.releaseNotes == "New")
        #expect(english.targetRelease?.downloadPageURL?.absoluteString == "https://pokeailday.vercel.app/en/#download")
    }

    /// The same file carries the Windows app's own entry (spec 2026-12-13-windows-settings); it changes nothing here.
    @Test func theWindowsEntryIsIgnored() throws {
        let json = """
        {"version":"0.1.1","build":2,"downloadPage":{"ko":"https://pokeailday.vercel.app/#download"},"notes":{"ko":"새 기능"},
         "windows":{"version":"9.9.9","downloadPage":{"ko":"https://pokeailday.com/#download","en":"https://pokeailday.com/en/#download"},
                    "notes":{"ko":"\(String(repeating: "가", count: 501))","en":"New"}}}
        """
        let release = try JSONDecoder().decode(StaticReleaseFeed.self, from: Data(json.utf8))
            .policy(feedURL: feedURL, identity: identity, language: .korean).targetRelease
        #expect(release?.version == "0.1.1" && release?.releaseNotes == "새 기능")
    }

    @Test func sameOrOlderBuildIsUpToDate() throws {
        #expect(try feed(version: "0.1.0", build: 1).policy(feedURL: feedURL, identity: identity, language: .korean).decision == .upToDate)
        #expect(try feed(version: "0.1.0", build: 1).policy(feedURL: feedURL, identity: identity, language: .korean).targetRelease == nil)
    }

    @Test func opensPagesOnlyOnTheFeedHostAndRejectsPlainHTTP() throws {
        let moved = URL(string: "https://pokeailday.com/releases/latest.json")!
        #expect(try feed().policy(feedURL: moved, identity: identity, language: .korean)
            .targetRelease?.downloadPageURL?.absoluteString == "https://pokeailday.com/#download")
        #expect(try feed(page: "https://evil.example/#download").policy(feedURL: feedURL, identity: identity, language: .korean)
            .targetRelease?.downloadPageURL?.absoluteString == "https://pokeailday.vercel.app/#download")
        #expect(throws: AppUpdateFailure.self) {
            try feed(page: "http://pokeailday.vercel.app/#download").policy(feedURL: feedURL, identity: identity, language: .korean)
        }
    }

    @Test func rejectsMalformedVersionBuildOrOversizedNotes() throws {
        let invalid = [try feed(version: "v1"), try feed(build: 0), try feed(notes: String(repeating: "가", count: 501))]
        for feed in invalid {
            #expect(throws: AppUpdateFailure.self) { try feed.policy(feedURL: feedURL, identity: identity, language: .korean) }
        }
    }

    @Test func signedArtifactBecomesAnInstallableRelease() throws {
        let signature = Data(repeating: 1, count: 64).base64EncodedString(), sha = String(repeating: "a", count: 64)
        let json = """
        {"version":"0.1.1","build":2,"downloadPage":{"ko":"https://pokeailday.vercel.app/#download"},"notes":{"ko":"새 기능"},
         "artifact":{"url":"https://github.com/o/r/releases/download/v0.1.1/a.dmg","bytes":123,"sha256":"\(sha)","edSignature":"\(signature)"}}
        """
        let release = try #require(try JSONDecoder().decode(StaticReleaseFeed.self, from: Data(json.utf8))
            .policy(feedURL: feedURL, identity: identity, language: .korean).targetRelease)
        #expect(release.artifactURL.host == "github.com" && release.artifactBytes == 123)
        let configuration = AppUpdateConfiguration(enabled: true, feedURL: URL(string: "https://pokeailday.vercel.app/releases/appcast.xml"),
            publicKey: Data(repeating: 2, count: 32).base64EncodedString(), artifactHosts: ["github.com"])
        try configuration.validate(release, identity: identity)
        let unsigned = try feed().policy(feedURL: feedURL, identity: identity, language: .korean).targetRelease!
        #expect(throws: AppUpdateFailure.self) { try configuration.validate(unsigned, identity: identity) }
    }

    private let primary = URL(string: "https://pokeailday.com/releases/latest.json")!
    private let feedJSON = Data(#"{"version":"0.1.1","build":2,"downloadPage":{"ko":"https://pokeailday.vercel.app/#download"},"notes":{"ko":"새 기능"}}"#.utf8)

    /// Answers per host and records which hosts were asked.
    private final class Hosts: @unchecked Sendable {
        var asked: [String] = []
        let answers: [String: Result<(Int, Data), Error>]
        init(_ answers: [String: Result<(Int, Data), Error>]) { self.answers = answers }
        func load(_ request: URLRequest) throws -> (Data, URLResponse) {
            let host = request.url!.host!; asked.append(host)
            let (status, data) = try answers[host, default: .failure(URLError(.cannotFindHost))].get()
            return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    @Test func aBlockedPrimaryHostFallsBackToTheSameFeedOnTheFallbackHost() async throws {
        let blockPage = Data("<html>접속이 차단되었습니다</html>".utf8)
        for blocked in [Result<(Int, Data), Error>.failure(URLError(.timedOut)), .success((200, blockPage)), .success((403, blockPage))] {
            let hosts = Hosts(["pokeailday.com": blocked, "pokeailday.vercel.app": .success((200, feedJSON))])
            let policy = try await AppUpdateCoordinator.staticFeedFetch(url: primary, fallbackHost: "pokeailday.vercel.app",
                                                                        load: { try hosts.load($0) })(identity)
            #expect(hosts.asked == ["pokeailday.com", "pokeailday.vercel.app"])
            #expect(policy.targetRelease?.downloadPageURL?.host == "pokeailday.vercel.app")
        }
    }

    @Test func aReachablePrimaryHostIsTheOnlyRequest() async throws {
        let hosts = Hosts(["pokeailday.com": .success((200, feedJSON))])
        let policy = try await AppUpdateCoordinator.staticFeedFetch(url: primary, fallbackHost: "pokeailday.vercel.app",
                                                                    load: { try hosts.load($0) })(identity)
        #expect(hosts.asked == ["pokeailday.com"])
        #expect(policy.targetRelease?.downloadPageURL?.host == "pokeailday.com")
        let alone = Hosts([:])
        await #expect(throws: URLError.self) {
            try await AppUpdateCoordinator.staticFeedFetch(url: primary, load: { try alone.load($0) })(identity)
        }
        #expect(alone.asked == ["pokeailday.com"])
    }

    @Test func sparkleUsesTheFallbackAppcastOnlyWhenTheReleaseCameFromThere() {
        let configuration = AppUpdateConfiguration(enabled: true, feedURL: URL(string: "https://pokeailday.com/releases/appcast.xml"),
            publicKey: "", artifactHosts: ["github.com"], fallbackHost: "pokeailday.vercel.app")
        #expect(configuration.appcastURL(forPageHost: "pokeailday.vercel.app")?.absoluteString
            == "https://pokeailday.vercel.app/releases/appcast.xml")
        #expect(configuration.appcastURL(forPageHost: "pokeailday.com") == nil)
        #expect(configuration.appcastURL(forPageHost: "evil.example") == nil)
        #expect(AppUpdateConfiguration(enabled: true, feedURL: configuration.feedURL, publicKey: "", artifactHosts: ["github.com"])
            .appcastURL(forPageHost: "pokeailday.vercel.app") == nil)
    }

    @Test func bundledWebFeedParsesAndMatchesTheShippedRelease() throws {
        let relative = "apps/web/public/releases/latest.json"
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent(relative).path) {
            guard root.path != "/" else { throw CocoaError(.fileNoSuchFile) }
            root.deleteLastPathComponent()
        }
        let data = try Data(contentsOf: root.appendingPathComponent(relative))
        let feed = try JSONDecoder().decode(StaticReleaseFeed.self, from: data)
        let policy = try feed.policy(feedURL: feedURL, identity: identity, language: .korean)
        #expect(policy.decision == .upToDate || policy.targetRelease?.downloadPageURL != nil)
    }
}
