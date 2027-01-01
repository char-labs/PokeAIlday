import AppKit
import Foundation
import GitHubProfilePet
@testable import PetDomain
import Testing
import PetPresentation

/// Spec 2026-12-21-github-readme-pet-gif §4: the public pet follows the game by itself, once things settle.
@MainActor
struct GitHubPetCoordinatorTests {
    private actor FakePublisher: GitHubPetPublishing {
        var gifs: [String] = []
        var removals = 0
        var removeOutcome = PublishOutcome.published
        /// Another Mac connected later: automatic publishes stop until this one publishes by hand.
        var ownedByAnother = false
        func loseOwnership() { ownedByAnother = true }
        func setRemoveOutcome(_ outcome: PublishOutcome) { removeOutcome = outcome }
        /// Answers given before the normal ones, as while the user still installs the app on GitHub. A lone `needsInstall` repeats.
        var setup: [PublishOutcome] = []
        func setSetup(_ outcomes: [PublishOutcome]) { setup = outcomes }
        /// Publishes that still fail, as while GitHub is down.
        var failures = 0
        var attempts = 0
        func failNext(_ count: Int) { failures = count }
        var readmeShowsPet: Bool? = true
        func setReadmeShowsPet(_ shows: Bool) { readmeShowsPet = shows }
        func publish(gif: Data, language: AppLanguage, mode: PublishMode) async -> PublishOutcome {
            attempts += 1
            if failures > 0 { failures -= 1; return .failed(.malformed) }
            if !setup.isEmpty { return setup.count == 1 && setup[0] == .needsInstall(login: "ash") ? setup[0] : setup.removeFirst() }
            if mode == .firstOrManual { ownedByAnother = false }
            if ownedByAnother { return .takenOver }
            // Like the real one: a manual publish puts the block back, and the same picture is no commit.
            if mode == .firstOrManual { readmeShowsPet = true }
            gifs.append(String(decoding: gif, as: UTF8.self))
            return gifs.dropLast().last == gifs.last ? .unchanged : .published
        }
        func remove() async -> PublishOutcome {
            removals += 1
            return removeOutcome
        }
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
                             quiet: Duration = .milliseconds(40), appVersion: String = "1",
                             record: @escaping @MainActor (AnalyticsEvent) -> Void = { _ in })
        -> GitHubPetCoordinator {
        defaults.set("ash", forKey: GitHubPetCoordinator.loginKey)
        return GitHubPetCoordinator(clientID: clientID, publisher: publisher, tokens: tokens, defaults: defaults,
                                    quietPeriod: quiet, appVersion: appVersion, record: record) { pet, _, look in
            let size = look.scale == 2 ? "" : "@\(look.scale)x"
            return Data("\(pet.name)-\(pet.progression.profile.level)\(look.mini ? "-mini" : "")\(look.showsName ? "" : "-noname")\(size)".utf8)
        }
    }

    /// A new GamePokemon each time, as after a battle: only what the GIF shows should matter.
    private func pet(_ species: String, level: Int) -> GamePokemon {
        // One identity, so the gender the picture shows stays the same.
        GamePokemon(species: species, level: level, id: UUID(uuidString: "00000000-0000-0000-0000-0000000000FF")!)
    }

    @Test func aChangeWaitsForTheQuietPeriod() async throws {
        let publisher = FakePublisher()
        let sync = coordinator(publisher)
        sync.petChanged(pet("Pikachu", level: 5))
        #expect(await publisher.gifs.isEmpty)
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs == ["Pikachu-5"])
    }

    /// Spec §1.8: choosing the small size publishes the same pet again at 1×, after the quiet period.
    @Test func aSizeChangePublishesAgain() async throws {
        let publisher = FakePublisher()
        let sync = coordinator(publisher)
        sync.petChanged(pet("Pikachu", level: 5))
        try await Task.sleep(for: settle)
        sync.setGitHubPetScale(1)
        #expect(sync.githubPetScale == 1)
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs == ["Pikachu-5", "Pikachu-5@1x"])
        sync.setGitHubPetScale(3) // not offered: wider than a README column
        #expect(sync.githubPetScale == 1)
    }

    /// 2026-12-22 user report: right after connecting, the profile still showed another Mac's pet because GitHub serves
    /// the old picture for up to 5 minutes. The app says so, in place of a leftover 「코드를 복사했어요.」.
    @Test func aManualPublishSaysTheProfileMayLag() async throws {
        let publisher = FakePublisher()
        let sync = coordinator(publisher)
        sync.setGitHubAutoPublish(false)
        sync.petChanged(pet("Pikachu", level: 5))
        sync.publishGitHubNow()
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs == ["Pikachu-5"])
        #expect(sync.githubMessage == L10n.t("새 그림은 최대 10분 뒤에 프로필에 보여요."))
    }

    /// 2026-12-22 user request: when another Mac connects, this one stops by itself and says why, also after a relaunch;
    /// turning 자동 반영 on again takes the profile back.
    @Test func anotherMacStopsAutomaticUpdatesUntilTurnedOnAgain() async throws {
        let publisher = FakePublisher()
        await publisher.loseOwnership()
        let defaults = UserDefaults(suiteName: "github-pet-\(UUID())")!
        let first = coordinator(publisher, defaults: defaults)
        first.petChanged(pet("Pikachu", level: 5))
        try await Task.sleep(for: settle)
        let sync = coordinator(publisher, defaults: defaults)
        guard case .connected(_, _, let reason, let auto) = sync.githubStatus else { Issue.record("\(sync.githubStatus)"); return }
        #expect(!auto && reason == L10n.t("다른 Mac에서 연결해서 자동 반영을 껐어요."))
        sync.petChanged(pet("Pikachu", level: 6))
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs.isEmpty)
        sync.setGitHubAutoPublish(true)
        try await Task.sleep(for: settle)
        guard case .connected(_, _, let cleared, let on) = sync.githubStatus else { Issue.record("\(sync.githubStatus)"); return }
        #expect(on && cleared == nil)
        sync.petChanged(pet("Pikachu", level: 7))
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs == ["Pikachu-6", "Pikachu-7"])
    }

    private func waitingCoordinator(_ publisher: FakePublisher, opened: @escaping @MainActor (URL) -> Void) -> GitHubPetCoordinator {
        let defaults = UserDefaults(suiteName: "github-pet-\(UUID())")!
        defaults.set("ash", forKey: GitHubPetCoordinator.loginKey)
        defaults.set(false, forKey: GitHubPetCoordinator.autoPublishKey)
        let sync = GitHubPetCoordinator(clientID: "client", publisher: publisher, tokens: MemoryTokens(), defaults: defaults,
                                        setupCheckInterval: .milliseconds(40), openURL: opened) { _, _, _ in Data("gif".utf8) }
        sync.petChanged(pet("Pikachu", level: 5))
        return sync
    }

    /// 2026-12-23 user report: the app was installed on GitHub, but the page kept asking for it. The game panel never
    /// activates the app, so it must notice by itself, past a network error and without opening the browser again.
    @Test func anInstallationIsNoticedWithoutComingBackToTheApp() async throws {
        let publisher = FakePublisher()
        await publisher.setSetup([.needsProfileRepo(login: "ash"), .needsProfileRepo(login: "ash"), .needsInstall(login: "ash"),
                                  .needsInstall(login: "ash"), .failed(.malformed), .published])
        var opened: [String] = []
        let sync = waitingCoordinator(publisher) { opened.append($0.path) }
        sync.publishGitHubNow()
        try await Task.sleep(for: settle)
        guard case .connected(_, _, let failure, _) = sync.githubStatus else { Issue.record("\(sync.githubStatus)"); return }
        #expect(failure == nil)
        #expect(opened == ["/new", "/apps/pokeailday/installations/new"])
        #expect(await publisher.gifs.isEmpty, "connected, so the checks stopped")
    }

    @Test func disconnectingStopsLookingForTheInstallation() async throws {
        let publisher = FakePublisher()
        await publisher.setSetup([.needsInstall(login: "ash")])
        let sync = waitingCoordinator(publisher) { _ in }
        sync.publishGitHubNow()
        try await Task.sleep(for: settle)
        #expect(sync.githubStatus == .needsInstall(login: "ash"))
        sync.disconnectGitHub(removingPet: false)
        await publisher.setSetup([])
        try await Task.sleep(for: settle)
        #expect(sync.githubStatus == .disconnected)
        #expect(await publisher.gifs.isEmpty)
    }

    /// The ID in the README block is random and stays the same on this Mac.
    @Test func theMacIDIsMadeOnce() {
        let defaults = UserDefaults(suiteName: "github-pet-\(UUID())")!
        #expect(GitHubPetCoordinator.owner(in: defaults) == GitHubPetCoordinator.owner(in: defaults))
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

    /// 2026-12-24 user request: the profile shows the Pokémon the app shows, and the GitHub screen says who stands in.
    @Test func aFaintedFirstSlotPublishesTheStandIn() async throws {
        let publisher = FakePublisher()
        let sync = coordinator(publisher)
        var game = TrainerGame()
        var first = pet("Gengar", level: 53)
        game.pokemon = [first, GamePokemon(species: "Dragonite", level: 55)]
        sync.gameChanged(game)
        #expect(sync.githubStandIn == nil)
        try await Task.sleep(for: settle)
        first.hp = 0
        game.pokemon[0] = first
        sync.gameChanged(game)
        #expect(sync.githubStandIn?.name == "Dragonite")
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs == ["Gengar-53", "Dragonite-55"])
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

    /// Spec §5: 연결 해제 asks first; keeping the pet only forgets the login and points to the app installation.
    @Test func disconnectingAsksAndKeepingThePetOnlyForgetsTheLogin() async throws {
        let publisher = FakePublisher()
        let sync = coordinator(publisher)
        sync.askToDisconnectGitHub()
        #expect(sync.githubStatus == .confirmingDisconnect(login: "ash"))
        sync.cancelGitHubDisconnect()
        guard case .connected = sync.githubStatus else { Issue.record("\(sync.githubStatus)"); return }
        sync.askToDisconnectGitHub()
        sync.disconnectGitHub(removingPet: false)
        #expect(sync.githubStatus == .disconnected && sync.githubUninstallLogin == "ash")
        #expect(sync.githubMessage == L10n.t("프로필의 펫은 그대로 남아 있어요. 다시 연결해 「프로필에서 제거」로 지울 수 있어요."))
        #expect(await publisher.removals == 0)
    }

    @Test func removingThePetFirstThenDisconnects() async throws {
        let publisher = FakePublisher()
        let sync = coordinator(publisher)
        sync.disconnectGitHub(removingPet: true)
        try await Task.sleep(for: settle)
        #expect(await publisher.removals == 1)
        #expect(sync.githubStatus == .disconnected && sync.githubUninstallLogin == "ash")
        #expect(sync.githubMessage == L10n.t("프로필에서 펫을 지웠어요. 지난 커밋에는 남아요."))
    }

    /// The user already took the pet off the profile by hand: nothing to remove is not a failure.
    @Test func removingAPetThatIsAlreadyGoneStillDisconnects() async throws {
        let publisher = FakePublisher()
        await publisher.setRemoveOutcome(.unchanged)
        let sync = coordinator(publisher)
        sync.disconnectGitHub(removingPet: true)
        try await Task.sleep(for: settle)
        #expect(sync.githubStatus == .disconnected && sync.githubUninstallLogin == "ash")
    }

    /// If the pet cannot be removed, the account stays connected so the user can try again.
    @Test func aFailedRemovalKeepsTheConnection() async throws {
        let publisher = FakePublisher()
        await publisher.setRemoveOutcome(.failed(.forbidden))
        let sync = coordinator(publisher)
        sync.disconnectGitHub(removingPet: true)
        try await Task.sleep(for: settle)
        guard case .connected = sync.githubStatus else { Issue.record("\(sync.githubStatus)"); return }
        #expect(sync.githubUninstallLogin == nil)
        #expect(sync.githubMessage == L10n.t("펫을 지우지 못해서 연결은 그대로 두었어요."))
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

    @Test func legacyConnectionPublishesOnceEvenAtSameVersion() async throws {
        let defaults = UserDefaults(suiteName: "github-pet-\(UUID())")!
        let key = GitHubPetCoordinator.publishedKey
        let initial = coordinator(FakePublisher(), defaults: defaults)
        initial.petChanged(pet("Pikachu", level: 5))
        try await Task.sleep(for: settle)
        let data = try #require(defaults.data(forKey: key))
        var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "branch")
        defaults.set(try JSONSerialization.data(withJSONObject: legacy), forKey: key)
        for (enabled, expected) in [(false, 0), (true, 1), (true, 0)] {
            defaults.set(enabled, forKey: GitHubPetCoordinator.autoPublishKey)
            let publisher = FakePublisher()
            let sync = coordinator(publisher, defaults: defaults)
            sync.petChanged(pet("Pikachu", level: 5))
            try await Task.sleep(for: settle)
            #expect(await publisher.gifs.count == expected)
        }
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

    /// 2026-12-23 user request: a failed publish is tried again by itself, without waiting for a token tick.
    @Test func aFailedPublishIsTriedAgainByItself() async throws {
        let publisher = FakePublisher()
        await publisher.failNext(2)
        let sync = coordinator(publisher)
        sync.petChanged(pet("Pikachu", level: 5))
        try await Task.sleep(for: settle)
        #expect(await publisher.attempts == 3)
        #expect(await publisher.gifs == ["Pikachu-5"])
        guard case .connected(_, _, let failure, _) = sync.githubStatus else { Issue.record("\(sync.githubStatus)"); return }
        #expect(failure == nil)
    }

    /// 2026-12-23 user request: "무한 재시도는 안돼". Three retries, then not even token ticks try the same picture
    /// again; a new picture or the connection coming back does.
    @Test func retriesStopAfterThreeUntilSomethingChanges() async throws {
        let publisher = FakePublisher()
        await publisher.failNext(.max)
        let sync = coordinator(publisher)
        sync.petChanged(pet("Pikachu", level: 5))
        try await Task.sleep(for: settle)
        #expect(await publisher.attempts == 4)
        sync.petChanged(pet("Pikachu", level: 5))
        sync.setOnline(true) // a path update without having been offline
        try await Task.sleep(for: settle)
        #expect(await publisher.attempts == 4)
        guard case .connected(_, _, let failure, _) = sync.githubStatus else { Issue.record("\(sync.githubStatus)"); return }
        #expect(failure == L10n.t("반영하지 못했어요. 인터넷 연결을 확인하고 다시 해 주세요."))
        sync.setOnline(false)
        sync.setOnline(true)
        try await Task.sleep(for: settle)
        #expect(await publisher.attempts == 8)
        await publisher.failNext(0)
        sync.petChanged(pet("Pikachu", level: 6))
        try await Task.sleep(for: settle)
        #expect(await publisher.gifs == ["Pikachu-6"])
    }

    /// With 자동 반영 off nothing retries, so the page must not promise it.
    @Test func aFailedManualPublishRetriesOnlyWithAutoUpdateOn() async throws {
        for auto in [true, false] {
            let publisher = FakePublisher()
            await publisher.failNext(1)
            let sync = coordinator(publisher)
            sync.setGitHubAutoPublish(auto)
            sync.petChanged(pet("Pikachu", level: 5))
            sync.publishGitHubNow()
            try await Task.sleep(for: settle)
            #expect(await publisher.gifs == (auto ? ["Pikachu-5"] : []))
        }
    }

    /// Spec 2026-12-23-github-pet-analytics: from the first showing to taking the pet off and disconnecting, each event
    /// recorded after the state it leads to, and never the GitHub login.
    @Test func usingAndLeavingTheProfilePetIsRecorded() async throws {
        let publisher = FakePublisher()
        let defaults = UserDefaults(suiteName: "github-pet-\(UUID())")!
        var events: [AnalyticsEvent] = [], states: [String] = []
        #expect(GitHubPetCoordinator.analyticsStatus(in: defaults) == "none")
        let sync = coordinator(publisher, defaults: defaults) {
            events.append($0)
            states.append(GitHubPetCoordinator.analyticsStatus(in: defaults))
        }
        #expect(GitHubPetCoordinator.analyticsStatus(in: defaults) == "connected")
        sync.petChanged(pet("Pikachu", level: 5))
        sync.publishGitHubNow()
        try await Task.sleep(for: settle)
        sync.petChanged(pet("Pikachu", level: 6))
        try await Task.sleep(for: settle)
        sync.setGitHubAutoPublish(false)
        sync.removeFromGitHub()
        try await Task.sleep(for: settle)
        sync.disconnectGitHub(removingPet: false)
        #expect(events.map(\.name) == ["github_pet_published", "github_pet_published", "github_pet_auto_publish_changed",
                                       "github_pet_removed", "github_pet_disconnected"])
        #expect(states == ["published", "published", "paused", "connected", "none"])
        #expect(events.map(\.properties) == [
            ["trigger": .string("manual"), "newlyShown": .bool(true), "readmeMini": .bool(false), "readmeScale": .int(2)],
            ["trigger": .string("automatic"), "newlyShown": .bool(false), "readmeMini": .bool(false), "readmeScale": .int(2)],
            ["enabled": .bool(false), "autoPublishReason": .string("user")],
            ["removedFrom": .string("app")],
            ["disconnectReason": .string("user"), "petRemoved": .bool(false)],
        ])
    }

    /// The user deleted the block on GitHub: noticed once, at the next automatic publish.
    @Test func aBlockDeletedOnGitHubIsRecordedOnce() async throws {
        let publisher = FakePublisher()
        let defaults = UserDefaults(suiteName: "github-pet-\(UUID())")!
        var events: [AnalyticsEvent] = []
        let sync = coordinator(publisher, defaults: defaults) { events.append($0) }
        sync.petChanged(pet("Pikachu", level: 5))
        sync.publishGitHubNow()
        try await Task.sleep(for: settle)
        await publisher.setReadmeShowsPet(false)
        for level in [6, 7] {
            sync.petChanged(pet("Pikachu", level: level))
            try await Task.sleep(for: settle)
        }
        #expect(events.filter { $0.name == "github_pet_removed" }.map(\.properties) == [["removedFrom": .string("readme")]])
        #expect(GitHubPetCoordinator.analyticsStatus(in: defaults) == "connected")
        sync.publishGitHubNow()
        try await Task.sleep(for: settle)
        #expect(events.last?.properties["newlyShown"] == .bool(true))
        #expect(GitHubPetCoordinator.analyticsStatus(in: defaults) == "published")
    }

    /// One failure event per picture, once the retries are over; losing the app or the login on GitHub says so.
    @Test func failuresAndLossesOnGitHubAreRecorded() async throws {
        func names(_ outcome: PublishOutcome?, failures: Int = 0) async throws -> [AnalyticsEvent] {
            let publisher = FakePublisher()
            if let outcome { await publisher.setSetup([outcome]) }
            await publisher.failNext(failures)
            var events: [AnalyticsEvent] = []
            let sync = coordinator(publisher) { events.append($0) }
            sync.petChanged(pet("Pikachu", level: 5))
            try await Task.sleep(for: settle)
            return events
        }
        let failed = try await names(nil, failures: .max)
        #expect(failed.map(\.name) == ["github_pet_publish_failed"])
        #expect(failed.first?.properties == ["trigger": .string("automatic"), "publishFailure": .string("network")])
        #expect(try await names(nil, failures: 1).map(\.name) == ["github_pet_published"])
        let uninstalled = try await names(.needsInstall(login: "ash"))
        #expect(uninstalled.map(\.name) == ["github_pet_setup_needed"])
        #expect(uninstalled.first?.properties == ["trigger": .string("automatic"), "setupNeed": .string("install")])
        let expired = try await names(.needsReconnect)
        #expect(expired.map(\.name) == ["github_pet_disconnected"])
        #expect(expired.first?.properties == ["disconnectReason": .string("expired"), "petRemoved": .bool(false)])
        let taken = try await names(.takenOver)
        #expect(taken.first?.properties == ["enabled": .bool(false), "autoPublishReason": .string("anotherMac")])
    }
}
