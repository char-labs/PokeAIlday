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
