import Foundation
import PetDomain
import GameNotifications
import Testing
import TokenUsageTracking

@MainActor
struct LocalGameRuntimeTests {
    @Test func preparedStarterIsSavedOnceAndFinishesBusyState() async throws {
        let suite = "prepared-starter-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("game.json")
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url,
            notificationTransport: LocalTestNotificationTransport(),
            reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        await store.prepareStarter("Charmander")
        let id = store.game.activeID
        #expect(store.game.active?.name == "Charmander")
        #expect(store.game.active?.progression.profile.level == 5)
        #expect(!store.gameCommandInFlight)
        await store.prepareStarter("Squirtle")
        #expect(store.game.activeID == id)
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test func gymVictoryAndBadgeAreSeparateDialoguePages() throws {
        let suite = "local-gym-dialogue-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame()
        game.chooseLocalStarter("Squirtle", seed: 9)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        var pets = try #require(json["pokemon"] as? [[String: Any]])
        var progression = try #require(pets[0]["progression"] as? [String: Any])
        progression["profile"] = ["speciesName": "Squirtle", "level": 100, "experience": 10_000]
        pets[0]["progression"] = progression
        var stats = try #require(pets[0]["serverStats"] as? [String: Any])
        stats["values"] = [500, 500, 500, 500, 500, 500]
        pets[0]["serverStats"] = stats; pets[0]["hp"] = 500; json["pokemon"] = pets
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(game)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: LocalTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        store.startGym(.boulder)
        var pages: [String] = []
        for _ in 0..<20 where store.game.battle != nil {
            store.useMove(at: 0)
            while let step = store.localBattleSteps.first {
                pages.append(step.message)
                store.advanceLocalBattleDialogue()
            }
        }
        #expect(store.game.battle == nil)
        #expect(Array(pages.suffix(3)) == ["웅에게 승리했다!", GymBadge.boulder.victoryDialogue, "그레이배지를 받았다!"])
        #expect(store.game.gymBadgeTier == 1)
        #expect(store.battleFeedback == nil)
    }

    @Test func battleDialogueLocksAdditionalActionsUntilRead() throws {
        let suite = "local-dialogue-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let store = TokenUsageStore(defaults: defaults, localSaveURL: folder.appendingPathComponent("game.json"), notificationTransport: LocalTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        store.chooseStarter("Squirtle")
        store.startGym(.boulder)
        store.useMove(at: 0)
        #expect(!store.localBattleSteps.isEmpty)
        let committed = store.game
        store.useMove(at: 0)
        store.purchase(.potion)
        #expect(store.game == committed)
        while !store.localBattleSteps.isEmpty { store.advanceLocalBattleDialogue() }
        #expect(store.battleFeedback == nil)
    }
    @Test func separateProfileKeepsOnlineDataAndRestarts() async throws {
        let suite = "local-runtime-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let online = Data("preserve-online-state".utf8)
        defaults.set(online, forKey: "trainer-game")
        let url = folder.appendingPathComponent("game.json")
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: LocalTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        #expect(store.isLocalOnly)
        #expect(!store.isSignedIn)
        #expect(store.game.pokemon.isEmpty)
        store.chooseStarter("Bulbasaur")
        store.purchase(.potion)
        #expect(store.game.money == 2_700)
        #expect(store.game.potions == 3)
        #expect(defaults.data(forKey: "trainer-game") == online)
        await store.signInAndSync()
        await store.restoreAdventure()
        await store.refreshBattleInvitations(force: true)
        #expect(!store.isSignedIn)
        let restarted = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: LocalTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        #expect(restarted.game == store.game)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("activity-outbox.json").path))
    }

    @Test func failedSaveDoesNotConsumeMoneyOrPublishStarter() throws {
        let suite = "local-failed-save-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let store = TokenUsageStore(defaults: defaults, localSaveURL: folder.appendingPathComponent("game.json"), notificationTransport: LocalTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        // A file where a directory is needed deterministically fails on any permission setup.
        try Data("not-a-directory".utf8).write(to: folder)
        store.chooseStarter("Squirtle")
        #expect(store.game.pokemon.isEmpty)
        #expect(store.connectionIssue != nil)
        #expect(store.game.money == 3_000)
        try FileManager.default.removeItem(at: folder)
        store.retryLocalSave()
        #expect(store.connectionIssue == nil)
        #expect(store.game.pokemon.isEmpty)
        #expect(store.game.money == 3_000)
        store.chooseStarter("Squirtle")
        #expect(store.game.active?.name == "Squirtle")
    }




}

@MainActor
private final class LocalTestNotificationTransport: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}
