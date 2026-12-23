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
    /// A change of the public pet: the GIF only, so a block the user removed stays removed, and only while no other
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
            if mode == .automatic {
                let readme = try await self.client.file(token: token, login: login, path: Self.readme)
                    .map { String(decoding: $0.content, as: UTF8.self) } ?? ""
                if ReadmePetBlock.isOwnedByAnother(readme, than: self.owner) { return .takenOver }
                // The file name rather than the markers: the user may have kept only the image.
                self.readmeShowsPet = readme.contains(ReadmePetBlock.gifPath)
            }
            var changed = try await self.write(token: token, login: login, path: ReadmePetBlock.gifPath) { $0 == gif ? nil : gif }
            if mode == .firstOrManual {
                changed = try await self.write(token: token, login: login, path: Self.readme) { current in
                    ReadmePetBlock.inserting(into: current.map { String(decoding: $0, as: UTF8.self) }, language: language, owner: self.owner, gif: gif)
                        .map { Data($0.utf8) }
                } || changed
                self.readmeShowsPet = true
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
    private func write(token: String, login: String, path: String, _ next: (Data?) -> Data?) async throws -> Bool {
        for attempt in 0..<2 {
            let current = try await client.file(token: token, login: login, path: path)
            guard let content = next(current?.content) else { return false }
            // GitHub returns no content for a file over 1 MB, so the same GIF is recognised by its blob SHA instead.
            if current?.sha == Self.blobSHA(content) { return false }
            do {
                try await client.put(token: token, login: login, path: path, content: content, sha: current?.sha)
                return true
            } catch GitHubError.conflict where attempt == 0 {
                continue
            }
        }
        return false
    }
}
