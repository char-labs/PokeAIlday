import Foundation
import GameNotifications
import PetDomain
import Testing
import TokenUsageTracking

@MainActor
struct LocalSwitchRuntimeTests {
    @Test func switchPlaybackUsesCommittedSnapshotsAndRejectsRepeatedInput() throws {
        let suite = "switch-runtime-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        let outgoing = try #require(game.active)
        var incoming = GamePokemon(species: "Squirtle", level: 30)
        var foe = GamePokemon(species: "Snorlax", level: 30)
        let splash = GameMove(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")
        incoming.moves = [splash]; foe.moves = [splash]
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([outgoing, incoming]))
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(BattleState(wild: foe, log: "")))
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(game)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: SwitchTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        store.switchGym(to: incoming.id)
        let committed = store.game
        #expect(committed.activeID == incoming.id)
        let transitions = store.localBattleSteps.filter { $0.pokemonTransition != nil }
        #expect(transitions.map { $0.player.id } == [outgoing.id, incoming.id])
        #expect(transitions.compactMap(\.pokemonTransition).map(\.kind) == [.recall, .sendOut])
        store.switchGym(to: outgoing.id)
        #expect(store.game == committed)
        for _ in 0..<500 where !store.localBattleSteps.isEmpty { advanceLocalBattleTestReceipt(store) }
        #expect(store.game == committed)
        #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game == committed)
    }
}

@MainActor
private final class SwitchTestNotificationTransport: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}
