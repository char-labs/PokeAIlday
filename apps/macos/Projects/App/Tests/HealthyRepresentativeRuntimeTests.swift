import Foundation
import GameNotifications
import PetDomain
import Testing
import TokenUsageTracking

@MainActor
struct HealthyRepresentativeRuntimeTests {
    @Test func reopeningPendingFaintRetainsUserChoiceAndPersistsTheSelectedReplacement() throws {
        let suite = "healthy-fallback-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
        var first = try #require(game.active); first.hp = 0
        let second = GamePokemon(species: "Squirtle", level: 30)
        var foe = GamePokemon(species: "Snorlax", level: 30)
        foe.moves = [.init(name: "Splash", power: 0, pp: 39, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")]
        var battle = BattleState(wild: foe, log: ""); battle.pendingPlayerSwitch = "faint"
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([first, second]))
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(game)
        func makeStore() -> TokenUsageStore {
            TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: HealthyTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        }
        let store = makeStore()
        #expect(store.game.activeID == first.id && store.game.active?.hp == 0)
        #expect(store.game.battle?.awaitsPlayerSwitch == true)
        #expect(store.game.battle?.wild.moves[0].pp == 39)
        #expect(store.localBattleSteps.isEmpty)
        #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game.activeID == first.id)
        let reopened = makeStore()
        #expect(reopened.localBattleSteps.isEmpty && reopened.game.activeID == first.id)
        #expect(reopened.game.battle?.awaitsPlayerSwitch == true)
        #expect(reopened.game.battle?.wild.moves[0].pp == 39)
        reopened.switchGym(to: second.id)
        #expect(reopened.game.activeID == second.id && reopened.game.battle?.awaitsPlayerSwitch == false)
        #expect(reopened.game.battle?.wild.moves[0].pp == 39)
        #expect(reopened.localBattleSteps.filter { $0.pokemonTransition?.kind == .sendOut }.count == 1)
        #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game == reopened.game)
        let selected = makeStore()
        #expect(selected.game.activeID == second.id && selected.localBattleSteps.isEmpty)

        // A simultaneous final KO changes the desktop representative, but result pages
        // must retain the withdrawn battle actor rather than popping in the successor.
        first.hp = 1
        first.moves = [.init(name: "Double-Edge", power: 120, pp: 15, maxPP: 15, moveId: 38, type: "normal", damageClass: "physical")]
        foe.hp = 1; foe.status = .sleep
        battle = BattleState(wild: foe, log: "")
        battle.localRandomState = 1; battle.playerStages = ["accuracy": 6, "speed": 6]
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([first, second]))
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        let tied = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        try LocalGameSaveStore(url: url).save(tied)
        let ending = makeStore()
        ending.useMove(at: 0)
        #expect(ending.game.battle == nil && ending.game.activeID == second.id)
        #expect(ending.localBattleSteps.last?.player.id == first.id)
        #expect(ending.localBattleSteps.last?.player.hp == 0)
        #expect(ending.localBattleSteps.compactMap(\.pokemonTransition).isEmpty)

        try Data("{\"schemaVersion\":999}".utf8).write(to: url, options: .atomic)
        let blocked = makeStore()
        #expect(blocked.connectionIssue != nil)
        try JSONEncoder().encode(LocalGameSaveStore.Snapshot(game: game)).write(to: url, options: .atomic)
        blocked.retryLocalSave()
        #expect(blocked.connectionIssue == nil && blocked.game.activeID == first.id)
        #expect(blocked.game.battle?.awaitsPlayerSwitch == true)
        #expect(blocked.game.battle?.wild.moves[0].pp == 39)
        #expect(blocked.localBattleSteps.isEmpty)
    }
}

@MainActor
private final class HealthyTestNotificationTransport: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}
