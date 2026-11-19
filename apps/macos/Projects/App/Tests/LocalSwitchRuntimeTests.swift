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
        var outgoing = GamePokemon(species: "Pidgey", level: 12)
        let incoming = GamePokemon(species: "Charmeleon", level: 30)
        var foe = GamePokemon(species: "Rattata", level: 12)
        let quickAttack = GameMove(name: "Quick Attack", power: 40, pp: 30, maxPP: 30, moveId: 98, type: "normal", damageClass: "physical")
        outgoing.hp = 1
        outgoing.moves = [quickAttack]; foe.moves = [quickAttack]
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([outgoing, incoming]))
        json["activeID"] = outgoing.id.uuidString
        let previousTurn = "꼬렛의 전광석화!\n구구의 전광석화!"
        var battle = BattleState(wild: foe, log: previousTurn)
        battle.localRandomState = 1
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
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
        #expect(!store.localBattleSteps.contains { $0.message == previousTurn })
        let attacks = store.localBattleSteps.filter { $0.move != nil }
        #expect(attacks.map { $0.move?.moveId } == [98])
        #expect(attacks.allSatisfy { !$0.playerActs && $0.player.id == incoming.id })
        let sendOut = try #require(store.localBattleSteps.firstIndex { $0.pokemonTransition?.kind == .sendOut })
        let quickAttackIndex = try #require(store.localBattleSteps.firstIndex { $0.move?.moveId == 98 })
        #expect(sendOut < quickAttackIndex)
        #expect(committed.pokemon.first { $0.id == outgoing.id }?.hp == 1)
        #expect(committed.pokemon.first { $0.id == outgoing.id }?.moves.first?.pp == 30)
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
