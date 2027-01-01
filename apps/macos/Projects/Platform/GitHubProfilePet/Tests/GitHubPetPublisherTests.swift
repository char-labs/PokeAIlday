import Foundation
import Testing
@testable import GitHubProfilePet

/// A pretend GitHub: files by path, the profile repo and installation flags, and a log of writes.
final class FakeGitHub: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    var files: [String: (Data, String)] = [:]
    var branchExists = true
    var hasMarker = true
    var empty = false
    var repoExists = true
    var installed = true
    var validToken = "a1"
    var putStatus: [Int] = []
    var refreshBody = #"{"access_token":"a2","expires_in":28800,"refresh_token":"r2","refresh_token_expires_in":15897600}"#
    private(set) var writes: [String] = []
    private var shaCounter = 0

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (status, body) = lock.withLock { route(request) }
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    private func route(_ request: URLRequest) -> (Int, String) {
        let url = request.url!.absoluteString
        if url.hasPrefix("https://github.com/login/oauth/access_token") {
            validToken = "a2"
            return (200, refreshBody)
        }
        guard request.value(forHTTPHeaderField: "Authorization") == "Bearer \(validToken)" else { return (401, "{}") }
        let path = request.url!.path
        if path == "/user" { return (200, #"{"login":"ash"}"#) }
        if path == "/user/installations" { return (200, installed ? #"{"installations":[{"id":1}]}"# : #"{"installations":[]}"#) }
        if path == "/user/installations/1/repositories" { return (200, #"{"repositories":[{"full_name":"ash/ash"}]}"#) }
        if path == "/repos/ash/ash" { return repoExists ? (200, #"{"default_branch":"main"}"#) : (404, "{}") }
        if path == "/repos/ash/ash/commits/HEAD" { return (empty ? 409 : 200, "{}") }
        if path == "/repos/ash/ash/git/trees" { return (201, #"{"sha":"tree"}"#) }
        if path == "/repos/ash/ash/git/commits" { return (201, #"{"sha":"commit"}"#) }
        if path == "/repos/ash/ash/git/refs" {
            guard !branchExists else { return (422, "{}") }
            branchExists = true
            return (201, "{}")
        }
        let prefix = "/repos/ash/ash/contents/"
        guard path.hasPrefix(prefix) else { return (500, "{}") }
        let name = String(path.dropFirst(prefix.count))
        let body = (request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
        let branch = request.httpMethod == "GET" ? request.url?.query == "ref=pokeailday" : body["branch"] as? String == "pokeailday"
        if name == ".pokeailday" {
            guard branch && branchExists && hasMarker else { return (404, "{}") }
            let content = Data("PokeAIlday profile pet v1\n".utf8).base64EncodedString()
            return (200, #"{"content":"\#(content)","sha":"marker"}"#)
        }
        if name == "README.md" && branch { return (400, "{}") }
        if name == "pokeailday-pet.gif" && !branch {
            return (request.httpMethod == "GET" ? 404 : 400, "{}")
        }
        switch request.httpMethod {
        case "PUT":
            if !putStatus.isEmpty, case let status = putStatus.removeFirst(), status != 200 { return (status, "{}") }
            guard body["sha"] as? String == files[name]?.1 else { return (409, "{}") }
            shaCounter += 1
            files[name] = (Data(base64Encoded: body["content"] as! String)!, "s\(shaCounter)")
            writes.append("PUT \(name)")
            return (200, "{}")
        case "DELETE":
            files[name] = nil
            writes.append("DELETE \(name)")
            return (200, "{}")
        default:
            guard let (data, sha) = files[name] else { return (404, "{}") }
            return (200, #"{"content":"\#(data.base64EncodedString())","sha":"\#(sha)"}"#)
        }
    }

    func text(_ name: String) -> String? { lock.withLock { files[name].map { String(decoding: $0.0, as: UTF8.self) } } }
}

final class MemoryTokenStore: GitHubTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: GitHubTokens?
    init(_ tokens: GitHubTokens?) { self.tokens = tokens }
    func load() -> GitHubTokens? { lock.withLock { tokens } }
    func save(_ tokens: GitHubTokens) throws { lock.withLock { self.tokens = tokens } }
    func delete() { lock.withLock { tokens = nil } }
}

struct GitHubPetPublisherTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    let gif = Data("GIF89a-pet".utf8)
    let fresh = GitHubTokens(access: "a1", accessExpiry: now + 3600, refresh: "r1", refreshExpiry: now + 86400)

    private func publisher(_ github: FakeGitHub, _ store: MemoryTokenStore, owner: String = "m1") -> GitHubPetPublisher {
        GitHubPetPublisher(client: GitHubClient(clientID: "c", transport: github, now: { Self.now }, sleep: { _ in }),
                           tokens: store, owner: owner, now: { Self.now })
    }

    @Test func firstPublishWritesGifAndBlock() async {
        let github = FakeGitHub()
        github.files["README.md"] = (Data("# Hi\n".utf8), "r0")
        let outcome = await publisher(github, MemoryTokenStore(fresh)).publish(gif: gif, language: .korean, mode: .firstOrManual)
        #expect(outcome == .published)
        #expect(github.writes == ["PUT pokeailday-pet.gif", "PUT README.md"])
        #expect(github.text("README.md") == ReadmePetBlock.block(language: .korean, owner: "m1", gif: gif)
            .replacingOccurrences(of: "./pokeailday-pet.gif", with: "https://raw.githubusercontent.com/ash/ash/refs/heads/pokeailday/pokeailday-pet.gif") + "\n\n# Hi\n")
    }

    @Test func migrationResumesAfterReadmeFailureAndPreservesCustomizations() async {
        let github = FakeGitHub()
        github.branchExists = false
        let pet = publisher(github, MemoryTokenStore(fresh))
        let legacy = "outside ./pokeailday-pet.gif\r\n" + ReadmePetBlock.block(language: .korean, owner: "m1", gif: gif)
            .replacingOccurrences(of: "center", with: "left")
        github.files["README.md"] = (Data(legacy.utf8), "old")
        github.putStatus = [200, 403]
        #expect(await pet.publish(gif: gif, language: .korean, mode: .automatic) == .failed(.forbidden))
        #expect(github.text("README.md") == legacy)
        #expect(await pet.publish(gif: gif, language: .korean, mode: .automatic) == .published)
        #expect(github.text("README.md") == legacy.replacingOccurrences(of: "src=\"./", with: "src=\"https://raw.githubusercontent.com/ash/ash/refs/heads/pokeailday/"))
        #expect(await pet.publish(gif: gif, language: .korean, mode: .automatic) == .unchanged)
        #expect(await pet.publish(gif: Data("next".utf8), language: .korean, mode: .automatic) == .published)
        #expect(github.writes == ["PUT pokeailday-pet.gif", "PUT README.md", "PUT pokeailday-pet.gif"])
    }

    @Test func existingUnmanagedBranchIsNeverOverwritten() async {
        let github = FakeGitHub()
        github.hasMarker = false
        #expect(await publisher(github, MemoryTokenStore(fresh)).publish(gif: gif, language: .korean, mode: .firstOrManual) == .failed(.conflict))
        #expect(github.writes.isEmpty)
    }

    @Test func emptyRepositoryStartsWithReadme() async {
        let github = FakeGitHub()
        github.empty = true
        github.branchExists = false
        #expect(await publisher(github, MemoryTokenStore(fresh)).publish(gif: gif, language: .korean, mode: .firstOrManual) == .published)
        #expect(github.writes == ["PUT README.md", "PUT pokeailday-pet.gif", "PUT README.md"])
    }

    /// Automatic updates only swap the picture, so a block the user deleted stays deleted.
    @Test func automaticPublishLeavesTheReadmeAlone() async {
        let github = FakeGitHub()
        github.files["README.md"] = (Data("# Hi\n".utf8), "r0")
        let outcome = await publisher(github, MemoryTokenStore(fresh)).publish(gif: gif, language: .korean, mode: .automatic)
        #expect(outcome == .published)
        #expect(github.writes == ["PUT pokeailday-pet.gif"])
    }

    @Test func identicalGifMakesNoCommit() async {
        let github = FakeGitHub()
        github.files["pokeailday-pet.gif"] = (gif, "g0")
        #expect(await publisher(github, MemoryTokenStore(fresh)).publish(gif: gif, language: .korean, mode: .automatic) == .unchanged)
        #expect(github.writes.isEmpty)
    }

    /// GitHub returns an empty content for a file over 1 MB, which the smooth GIF can be; its blob SHA still tells.
    @Test func anIdenticalGifWithoutItsContentMakesNoCommit() async {
        let github = FakeGitHub()
        github.files["pokeailday-pet.gif"] = (Data(), "8b9c3412c3c6ad8750d1997cc64be08c7dda5535") // git hash-object of `gif`
        #expect(await publisher(github, MemoryTokenStore(fresh)).publish(gif: gif, language: .korean, mode: .automatic) == .unchanged)
        #expect(github.writes.isEmpty)
    }

    /// 2026-12-22 user request: connecting a new Mac stops the earlier one's automatic updates, until it publishes by hand.
    @Test func onlyTheMacConnectedLastPublishesByItself() async {
        let github = FakeGitHub()
        let old = publisher(github, MemoryTokenStore(fresh), owner: "old"), new = publisher(github, MemoryTokenStore(fresh), owner: "new")
        let other = Data("GIF89a-other".utf8)
        #expect(await old.publish(gif: other, language: .korean, mode: .firstOrManual) == .published)
        #expect(await new.publish(gif: gif, language: .korean, mode: .firstOrManual) == .published)
        #expect(await old.publish(gif: other, language: .korean, mode: .automatic) == .takenOver)
        #expect(github.files["pokeailday-pet.gif"]?.0 == gif)
        #expect(await new.publish(gif: gif, language: .korean, mode: .automatic) == .unchanged)
        #expect(await old.publish(gif: other, language: .korean, mode: .firstOrManual) == .published)
        #expect(await new.publish(gif: gif, language: .korean, mode: .automatic) == .takenOver)
    }

    /// Spec 2026-12-23-github-pet-analytics: an automatic publish notices that the user took the pet off the README.
    @Test func anAutomaticPublishNoticesARemovedBlock() async {
        let github = FakeGitHub()
        let pet = publisher(github, MemoryTokenStore(fresh))
        #expect(await pet.readmeShowsPet == nil)
        _ = await pet.publish(gif: gif, language: .korean, mode: .firstOrManual)
        _ = await pet.publish(gif: gif, language: .korean, mode: .automatic)
        #expect(await pet.readmeShowsPet == true)
        github.files["README.md"] = (Data("# Ash".utf8), "s")
        _ = await pet.publish(gif: gif, language: .korean, mode: .automatic)
        #expect(await pet.readmeShowsPet == false)
    }

    @Test func aConflictIsRetriedOnce() async {
        let github = FakeGitHub()
        github.putStatus = [409]
        #expect(await publisher(github, MemoryTokenStore(fresh)).publish(gif: gif, language: .korean, mode: .automatic) == .published)
        #expect(github.writes == ["PUT pokeailday-pet.gif"])
    }

    @Test func aProtectedBranchSurfacesForbidden() async {
        let github = FakeGitHub()
        github.putStatus = [403]
        #expect(await publisher(github, MemoryTokenStore(fresh)).publish(gif: gif, language: .korean, mode: .automatic)
            == .failed(.forbidden))
    }

    /// The access token died early (the Mac slept past its expiry clock): refresh once and go on.
    @Test func a401RefreshesOnceThenRetries() async {
        let github = FakeGitHub()
        github.validToken = "other"
        let store = MemoryTokenStore(fresh)
        #expect(await publisher(github, store).publish(gif: gif, language: .korean, mode: .automatic) == .published)
        #expect(store.load()?.access == "a2")
    }

    @Test func anExpiringTokenIsRefreshedFirst() async {
        let github = FakeGitHub()
        github.validToken = "a2"
        let store = MemoryTokenStore(GitHubTokens(access: "a1", accessExpiry: Self.now + 30, refresh: "r1", refreshExpiry: Self.now + 86400))
        #expect(await publisher(github, store).publish(gif: gif, language: .korean, mode: .automatic) == .published)
        #expect(store.load()?.refresh == "r2")
    }

    @Test func aDeadRefreshTokenAsksToReconnectAndClearsTokens() async {
        let github = FakeGitHub()
        github.validToken = "other"
        github.refreshBody = #"{"error":"bad_refresh_token"}"#
        let store = MemoryTokenStore(fresh)
        #expect(await publisher(github, store).publish(gif: gif, language: .korean, mode: .automatic) == .needsReconnect)
        #expect(store.load() == nil)
        #expect(await publisher(FakeGitHub(), MemoryTokenStore(nil)).publish(gif: gif, language: .korean, mode: .automatic) == .needsReconnect)
    }

    @Test func missingRepoAndInstallAreReported() async {
        let noRepo = FakeGitHub()
        noRepo.installed = false
        noRepo.repoExists = false
        #expect(await publisher(noRepo, MemoryTokenStore(fresh)).publish(gif: gif, language: .korean, mode: .firstOrManual)
            == .needsProfileRepo(login: "ash"))
        let noInstall = FakeGitHub()
        noInstall.installed = false
        #expect(await publisher(noInstall, MemoryTokenStore(fresh)).publish(gif: gif, language: .korean, mode: .firstOrManual)
            == .needsInstall(login: "ash"))
        #expect(noRepo.writes.isEmpty && noInstall.writes.isEmpty)
    }

    @Test func removeDeletesGifAndBlock() async {
        let github = FakeGitHub()
        github.files["pokeailday-pet.gif"] = (gif, "g0")
        github.files["README.md"] = (Data((ReadmePetBlock.block(language: .korean, owner: "m1", gif: gif) + "\n\n# Hi\n").utf8), "r0")
        #expect(await publisher(github, MemoryTokenStore(fresh)).remove() == .published)
        #expect(github.files["pokeailday-pet.gif"] == nil)
        #expect(github.text("README.md") == "# Hi\n")
    }
}
