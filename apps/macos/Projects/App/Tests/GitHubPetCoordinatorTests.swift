import AppKit
import Foundation
import GitHubProfilePet
import PetDomain
import Testing
import PetPresentation

/// Spec 2026-12-21-github-readme-pet-gif §4: the public pet follows the game by itself, once things settle.
@MainActor
struct GitHubPetCoordinatorTests {
    private actor FakePublisher: GitHubPetPublishing {
        var gifs: [String] = []
        func publish(gif: Data, language: AppLanguage, mode: PublishMode) async -> PublishOutcome {
            gifs.append(String(decoding: gif, as: UTF8.self))
            return .published
        }
        func remove() async -> PublishOutcome { .published }
    }

    private final class MemoryTokens: GitHubTokenStore, @unchecked Sendable {
        var tokens: GitHubTokens? = GitHubTokens(access: "a", accessExpiry: .distantFuture, refresh: "r", refreshExpiry: .distantFuture)
        func load() -> GitHubTokens? { tokens }
        func save(_ tokens: GitHubTokens) throws { self.tokens = tokens }
        func delete() { tokens = nil }
    }

    private let settle: Duration = .seconds(1) // generous: tests run at background QoS

    private func coordinator(_ publisher: FakePublisher, clientID: String = "client", tokens: MemoryTokens = MemoryTokens(),
                             defaults: UserDefaults = UserDefaults(suiteName: "github-pet-\(UUID())")!,
                             quiet: Duration = .milliseconds(40), appVersion: String = "1")
        -> GitHubPetCoordinator {
        defaults.set("ash", forKey: GitHubPetCoordinator.loginKey)
        return GitHubPetCoordinator(clientID: clientID, publisher: publisher, tokens: tokens, defaults: defaults,
                                    quietPeriod: quiet, appVersion: appVersion) { pet, _, look in
            Data("\(pet.name)-\(pet.progression.profile.level)\(look.mini ? "-mini" : "")\(look.showsName ? "" : "-noname")".utf8)
        }
    }

    /// A new GamePokemon each time, as after a battle: only what the GIF shows should matter.
    private func pet(_ species: String, level: Int) -> GamePokemon { GamePokemon(species: species, level: level) }

    @Test func aChangeWaitsForTheQuietPeriod() async throws {
        let publisher = FakePublisher()
        let sync = coordinator(publisher)
        sync.petChanged(pet("Pikachu", level: 5))
        #expect(await publisher.gifs.isEmpty)
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs == ["Pikachu-5"])
    }

    @Test func rapidChangesPublishOnlyTheLast() async throws {
        let publisher = FakePublisher()
        let sync = coordinator(publisher)
        sync.petChanged(pet("Pikachu", level: 5))
        sync.petChanged(pet("Pikachu", level: 6))
        sync.petChanged(pet("Pikachu", level: 7))
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs == ["Pikachu-7"])
    }

    @Test func experienceOnlyChangesPublishNothing() async throws {
        let publisher = FakePublisher()
        let sync = coordinator(publisher)
        sync.petChanged(pet("Pikachu", level: 5))
        try await Task.sleep(for: settle)
        sync.petChanged(pet("Pikachu", level: 5))
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs == ["Pikachu-5"])
    }

    @Test func offlineChangesPublishOnceOnRecovery() async throws {
        let publisher = FakePublisher()
        let sync = coordinator(publisher)
        sync.setOnline(false)
        sync.petChanged(pet("Pikachu", level: 5))
        sync.petChanged(pet("Eevee", level: 9))
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs.isEmpty)
        sync.setOnline(true)
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs == ["Eevee-9"])
    }

    @Test func autoPublishOffPublishesNothing() async throws {
        let publisher = FakePublisher()
        let sync = coordinator(publisher)
        sync.setGitHubAutoPublish(false)
        sync.petChanged(pet("Pikachu", level: 5))
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs.isEmpty)
    }

    @Test func noClientIDMeansNoNetwork() async throws {
        let publisher = FakePublisher()
        let sync = coordinator(publisher, clientID: "")
        #expect(!sync.githubAvailable)
        sync.petChanged(pet("Pikachu", level: 5))
        sync.publishGitHubNow()
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs.isEmpty)
    }

    @Test func removingTurnsAutoUpdateOffAndSaysOldCommitsKeepIt() async throws {
        let sync = coordinator(FakePublisher())
        sync.removeFromGitHub()
        try await Task.sleep(for: settle)
        #expect(sync.githubMessage == L10n.t("제거해도 지난 커밋에는 남아요."))
        guard case .connected(_, _, _, let autoPublish) = sync.githubStatus else { Issue.record("\(sync.githubStatus)"); return }
        #expect(!autoPublish)
    }

    /// 2026-12-22 user report: GIF로 저장 froze the app. The save panel opened modally below the game panel
    /// (dock + 2) and behind other apps, so nothing could be clicked; it now opens above the game panel.
    /// The same panel helper serves 백업 내보내기 and 가져오기.
    @Test func saveAndOpenPanelsOpenAboveTheGamePanel() {
        let gamePanel = Int(CGWindowLevelForKey(.dockWindow)) + 2
        #expect(GitHubPetCoordinator.gifSavePanel().raisedAboveGamePanel().level.rawValue > gamePanel)
        #expect(NSOpenPanel().raisedAboveGamePanel().level.rawValue > gamePanel)
        #expect(GitHubPetCoordinator.gifSavePanel().allowedContentTypes == [.gif])
    }

    /// 2026-12-22 user request: switching to the mini pet republishes the same pet in its new look.
    @Test func switchingToTheMiniPetPublishesAgain() async throws {
        let publisher = FakePublisher()
        let sync = coordinator(publisher)
        sync.petChanged(pet("Pikachu", level: 5))
        try await Task.sleep(for: settle)
        sync.setGitHubMini(true)
        try await Task.sleep(for: settle)
        #expect(sync.githubMini)
        #expect(await publisher.gifs == ["Pikachu-5", "Pikachu-5-mini"])
    }

    /// 2026-12-22 user report: the Keychain asked for the login password on every publish. The tokens are read
    /// from the Keychain once and then kept in memory, and a refresh writes through.
    @Test func theTokensAreReadFromTheKeychainOnce() throws {
        final class Counting: GitHubTokenStore, @unchecked Sendable {
            var reads = 0, writes = 0
            var stored: GitHubTokens? = GitHubTokens(access: "a", accessExpiry: .distantFuture, refresh: "r", refreshExpiry: .distantFuture)
            func load() -> GitHubTokens? { reads += 1; return stored }
            func save(_ tokens: GitHubTokens) throws { writes += 1; stored = tokens }
            func delete() { stored = nil }
        }
        let keychain = Counting()
        let cached = CachedGitHubTokenStore(keychain)
        _ = cached.load(); _ = cached.load(); _ = cached.load()
        #expect(keychain.reads == 1)
        let fresh = GitHubTokens(access: "b", accessExpiry: .distantFuture, refresh: "s", refreshExpiry: .distantFuture)
        try cached.save(fresh)
        #expect(cached.load()?.access == "b" && keychain.writes == 1 && keychain.reads == 1)
        cached.delete()
        #expect(cached.load() == nil && keychain.stored == nil)
    }

    /// 2026-12-22 user request: Debug builds keep the tokens in a file only the user can read, not the Keychain.
    @Test func theDebugTokenFileRoundTripsWithOwnerOnlyAccess() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("github-\(UUID())/github-tokens.json")
        let store = FileGitHubTokenStore(url: url)
        #expect(store.load() == nil)
        let tokens = GitHubTokens(access: "a", accessExpiry: .distantFuture, refresh: "r", refreshExpiry: .distantFuture)
        try store.save(tokens)
        #expect(store.load() == tokens)
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
        store.delete()
        #expect(store.load() == nil)
    }

    /// 2026-12-22 user request: turning the desktop pet's 이름 표시 off republishes the GIF without the name.
    @Test func turningTheNameOffPublishesAgain() async throws {
        let publisher = FakePublisher()
        let defaults = UserDefaults(suiteName: "github-pet-\(UUID())")!
        let sync = coordinator(publisher, defaults: defaults)
        sync.petChanged(pet("Pikachu", level: 5))
        try await Task.sleep(for: settle)
        defaults.set(false, forKey: PetDisplayPreferences.showsNameKey)
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs == ["Pikachu-5", "Pikachu-5-noname"])
    }

    /// 2026-12-22 user report: the name was switched off before the app started, so the README kept the old GIF.
    @Test func aSwitchFlippedWhileTheAppWasClosedPublishesAtTheNextLaunch() async throws {
        let defaults = UserDefaults(suiteName: "github-pet-\(UUID())")!
        var first: GitHubPetCoordinator? = coordinator(FakePublisher(), defaults: defaults)
        first?.petChanged(pet("Pikachu", level: 5))
        try await Task.sleep(for: settle)
        first = nil
        defaults.set(false, forKey: PetDisplayPreferences.showsNameKey)
        let publisher = FakePublisher()
        let second = coordinator(publisher, defaults: defaults)
        second.petChanged(pet("Pikachu", level: 5))
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs == ["Pikachu-5-noname"])
    }

    /// Token ticks report the same pet every few seconds; they must not restart the quiet period.
    @Test func ticksOfTheSamePetDoNotPostponeThePublish() async throws {
        let publisher = FakePublisher()
        let sync = coordinator(publisher, quiet: .seconds(2)) // far longer than a tick, even at background QoS
        let end = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < end {
            sync.petChanged(pet("Pikachu", level: 5))
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(await publisher.gifs == ["Pikachu-5"])
    }

    /// 2026-12-22 user request: an app update that draws the pet differently reaches the README by itself.
    @Test func anAppUpdatePublishesOnceWithoutTheUser() async throws {
        let defaults = UserDefaults(suiteName: "github-pet-\(UUID())")!
        for (version, expected) in [("1", 1), ("1", 0), ("2", 1)] {
            let publisher = FakePublisher()
            let sync = coordinator(publisher, defaults: defaults, appVersion: version)
            sync.petChanged(pet("Pikachu", level: 5))
            try await Task.sleep(for: settle)
            #expect(await publisher.gifs.count == expected)
        }
    }
}
