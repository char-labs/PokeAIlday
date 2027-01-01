import CryptoKit
import Foundation
import PetDomain

/// Where the GitHub tokens live: the Keychain in the app.
public protocol GitHubTokenStore: Sendable {
    func load() -> GitHubTokens?
    func save(_ tokens: GitHubTokens) throws
    func delete()
}

public enum PublishMode: Sendable {
    /// The first connection and 「지금 반영」: the GIF, the README block if missing, and this Mac as the block's owner.
    case firstOrManual
    /// A change of the public pet: the GIF and any legacy image URL, so a block the user removed stays removed, and only while no other
    /// Mac connected later.
    case automatic
}

public enum PublishOutcome: Equatable, Sendable {
    case published, unchanged, needsReconnect
    /// Another Mac connected later, so this one no longer publishes by itself.
    case takenOver
    case needsProfileRepo(login: String)
    case needsInstall(login: String)
    case failed(GitHubError)
}

/// Writes the profile pet to `<login>/<login>` (spec 2026-12-21-github-readme-pet-gif §3–4).
public actor GitHubPetPublisher {
    private static let readme = "README.md"
    /// Refresh a little before the access token's end so a request never starts with a dying token.
    private static let refreshMargin: TimeInterval = 60

    private let client: GitHubClient
    private let tokens: GitHubTokenStore
    /// This Mac's random ID in the README block.
    private let owner: String
    private let now: @Sendable () -> Date
    /// Whether the README still showed the GIF at the last publish; nil before one.
    public private(set) var readmeShowsPet: Bool?

    public init(client: GitHubClient, tokens: GitHubTokenStore, owner: String, now: @escaping @Sendable () -> Date = Date.init) {
        self.client = client
        self.tokens = tokens
        self.owner = owner
        self.now = now
    }

    public func publish(gif: Data, language: AppLanguage, mode: PublishMode) async -> PublishOutcome {
        await run { token, login in
            let current = try await self.client.file(token: token, login: login, path: Self.readme)
            let readme = current.map { String(decoding: $0.content, as: UTF8.self) } ?? ""
            if mode == .automatic {
                if ReadmePetBlock.isOwnedByAnother(readme, than: self.owner) { return .takenOver }
                self.readmeShowsPet = readme.contains(ReadmePetBlock.gifPath)
            }
            _ = try await self.client.petBranch(token: token, login: login, create: true,
                                                initialize: current == nil && mode == .firstOrManual)
            var changed = try await self.write(token: token, login: login, path: ReadmePetBlock.gifPath,
                                               branch: ReadmePetBlock.branch) { $0 == gif ? nil : gif }
            if mode == .firstOrManual || ReadmePetBlock.migrated(readme, login: login) != nil {
                changed = try await self.write(token: token, login: login, path: Self.readme) { data in
                    let text = data.map { String(decoding: $0, as: UTF8.self) }
                    if mode == .automatic, ReadmePetBlock.isOwnedByAnother(text ?? "", than: self.owner) { return nil }
                    let inserted = mode == .firstOrManual
                        ? ReadmePetBlock.inserting(into: text, language: language, owner: self.owner, gif: gif) : nil
                    let migrated = ReadmePetBlock.migrated(inserted ?? text ?? "", login: login)
                    return (migrated ?? inserted).map { Data($0.utf8) }
                } || changed
                if mode == .firstOrManual { self.readmeShowsPet = true }
            }
            return changed ? .published : .unchanged
        }
    }

    /// Takes the README block and the GIF off the profile; earlier commits keep them in history.
    public func remove() async -> PublishOutcome {
        await run { token, login in
            var changed = try await self.write(token: token, login: login, path: Self.readme) { current in
                current.flatMap { ReadmePetBlock.removing(from: String(decoding: $0, as: UTF8.self)) }.map { Data($0.utf8) }
            }
            if try await self.client.petBranch(token: token, login: login, create: false),
               let file = try await self.client.file(token: token, login: login, path: ReadmePetBlock.gifPath, branch: ReadmePetBlock.branch) {
                try await self.client.delete(token: token, login: login, path: ReadmePetBlock.gifPath, sha: file.sha, branch: ReadmePetBlock.branch)
                changed = true
            }
            if let gif = try await self.client.file(token: token, login: login, path: ReadmePetBlock.gifPath) {
                try await self.client.delete(token: token, login: login, path: ReadmePetBlock.gifPath, sha: gif.sha)
                changed = true
            }
            return changed ? .published : .unchanged
        }
    }

    /// Runs `body` with a live token on an installed profile repo, refreshing once on expiry or a 401.
    private func run(_ body: @escaping (String, String) async throws -> PublishOutcome) async -> PublishOutcome {
        guard var current = tokens.load() else { return .needsReconnect }
        do {
            if current.accessExpiry < now() + Self.refreshMargin { current = try await refresh(current) }
            do {
                return try await attempt(token: current.access, body)
            } catch GitHubError.unauthorized {
                current = try await refresh(current)
                return try await attempt(token: current.access, body)
            }
        } catch GitHubError.badRefreshToken, GitHubError.unauthorized {
            tokens.delete()
            return .needsReconnect
        } catch let error as GitHubError {
            return .failed(error)
        } catch {
            return .failed(.malformed)
        }
    }

    private func attempt(token: String, _ body: (String, String) async throws -> PublishOutcome) async throws -> PublishOutcome {
        let login = try await client.login(token: token)
        guard try await client.profileRepoInstalled(token: token, login: login) else {
            return try await client.repoExists(token: token, login: login) ? .needsInstall(login: login) : .needsProfileRepo(login: login)
        }
        return try await body(token, login)
    }

    private func refresh(_ old: GitHubTokens) async throws -> GitHubTokens {
        let fresh = try await client.refresh(old)
        try tokens.save(fresh)
        return fresh
    }

    /// The SHA Git gives a file with these bytes.
    static func blobSHA(_ content: Data) -> String {
        Insecure.SHA1.hash(data: Data("blob \(content.count)\0".utf8) + content).map { String(format: "%02x", $0) }.joined()
    }

    /// Replaces a file with what `next` makes of its current bytes (nil: leave it), re-reading once on a conflict.
    private func write(token: String, login: String, path: String, branch: String? = nil, _ next: (Data?) -> Data?) async throws -> Bool {
        for attempt in 0..<2 {
            let current = try await client.file(token: token, login: login, path: path, branch: branch)
            guard let content = next(current?.content) else { return false }
            // GitHub returns no content for a file over 1 MB, so the same GIF is recognised by its blob SHA instead.
            if current?.sha == Self.blobSHA(content) { return false }
            do {
                try await client.put(token: token, login: login, path: path, content: content, sha: current?.sha, branch: branch)
                return true
            } catch GitHubError.conflict where attempt == 0 {
                continue
            }
        }
        return false
    }
}
