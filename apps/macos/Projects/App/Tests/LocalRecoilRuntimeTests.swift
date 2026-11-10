import Foundation
import GameNotifications
import PetDomain
import Testing
import TokenUsageTracking

@MainActor
struct LocalRecoilRuntimeTests {
    @Test func recoilQueueKeepsImpactAndSelfDamageSeparateWithoutDoubleSpending() throws {
        let suite = "recoil-runtime-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        var pet = try #require(game.active)
        pet.moves = [.init(name: "Take Down", power: 90, pp: 20, maxPP: 20, moveId: 36, type: "normal", damageClass: "physical")]
        var foe = GamePokemon(species: "Snorlax", level: 30)
        foe.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")]
        var battle = BattleState(wild: foe, log: "")
        battle.playerStages = ["accuracy": 6, "speed": 6]
        battle.opponentStages = ["speed": -6]
        battle.localRandomState = 1
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([pet]))
        json["activeID"] = pet.id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let url = folder.appendingPathComponent("game.json")
        try LocalGameSaveStore(url: url).save(game)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: RecoilTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        let hp = try #require(store.game.active?.hp)
        store.useMove(at: 0)
        let committed = store.game
        #expect(committed.active!.hp < hp)
        let hit = try #require(store.localBattleSteps.first { $0.move?.moveId == 36 })
        #expect(hit.player.hp == hp)
        let recoil = try #require(store.localBattleSteps.first { $0.message.contains("공격의 반동") })
        #expect(recoil.initialPlayerHP == hp)
        #expect(recoil.player.hp == committed.active?.hp)
        #expect(store.localBattleSteps.filter { $0.message.contains("공격의 반동") }.count == 1)
        #expect(store.localBattleSteps.filter { $0.move?.moveId == 150 }.count == 1)
        store.useMove(at: 0)
        #expect(store.game == committed)
        for _ in 0..<500 where !store.localBattleSteps.isEmpty { advanceLocalBattleTestReceipt(store) }
        #expect(store.game == committed)
        #expect(store.game.active?.moves.first?.pp == 19)
        #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game == committed)
    }
    @Test(arguments: [24, 331]) func multiHitQueueRetainsResolvedHitsAndNeverSpendsPPOnAdvance(moveID: Int) throws {
        let suite = "multi-hit-runtime-\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        var game = TrainerGame(); game.chooseLocalStarter("Charmander", seed: 1)
        var pet = try #require(game.active)
        if moveID == 331 { pet = GamePokemon(species: "Cloyster", level: 30) }
        pet.moves = [.init(name: moveID == 24 ? "Double Kick" : "Bullet Seed", power: moveID == 24 ? 30 : 10, pp: 30, maxPP: 30, moveId: moveID, type: moveID == 24 ? "fighting" : "grass", damageClass: "physical")]
        if moveID == 331 {
            pet.ability = .init(catalogVersion: "local-abilities-v1", dexNumber: 91, slot: 2,
                abilityId: 92, identifier: "skill-link", displayName: "스킬링크", supported: true)
        }
        var foe = GamePokemon(species: "Snorlax", level: 100)
        foe.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")]
        var battle = BattleState(wild: foe, log: ""); battle.localRandomState = 777
        battle.playerStages = ["accuracy": 6, "speed": 6]; battle.opponentStages = ["speed": -6]
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([pet]))
        json["activeID"] = pet.id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let url = folder.appendingPathComponent("game.json"); try LocalGameSaveStore(url: url).save(game)
        let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: RecoilTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
        store.useMove(at: 0)
        let hit = try #require(store.localBattleSteps.first { $0.move?.moveId == moveID })
        #expect(hit.hitSteps.count == (moveID == 24 ? 2 : 5))
        let committed = store.game
        store.useMove(at: 0); #expect(store.game == committed)
        for _ in 0..<500 where !store.localBattleSteps.isEmpty { advanceLocalBattleTestReceipt(store) }
        #expect(store.game == committed && store.game.active?.moves.first?.pp == pet.moves[0].pp - 1)
        #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game == committed)
    }

}

@MainActor
private final class RecoilTestNotificationTransport: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}
