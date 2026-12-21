import Foundation
import GameNotifications
import PetDomain
import Testing
import TokenUsageTracking

@MainActor
struct LocalDefeatRuntimeTests {
    @Test func defeatQueueAndSaveAreAtomicAndPlaybackCannotChargeAgain() throws {
        for failsInitially in [false, true] {
            let suite = "defeat-runtime-\(UUID())"
            let defaults = try #require(UserDefaults(suiteName: suite))
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
            defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
            var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
            var pet = try #require(game.active); pet.hp = 1
            pet.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")]
            var foe = GamePokemon(species: "Mewtwo", level: 100)
            foe.moves = [.init(name: "Swift", power: 10000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
            var battle = BattleState(wild: foe, log: ""); battle.localRandomState = 1
            battle.playerStages = ["speed": -6]; battle.opponentStages = ["speed": 6]
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
            json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([pet]))
            json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
            game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
            let url = folder.appendingPathComponent("game.json")
            try LocalGameSaveStore(url: url).save(game)
            let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: DefeatTestNotificationTransport(), reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
            let before = store.game
            if failsInitially {
                try FileManager.default.removeItem(at: folder)
                try Data("not-a-directory".utf8).write(to: folder)
                store.useMove(at: 0)
                #expect(store.game == before && store.localBattleSteps.isEmpty)
                #expect(store.connectionIssue != nil)
                try FileManager.default.removeItem(at: folder)
                store.retryLocalSave()
                #expect(store.game == before)
            }
            store.useMove(at: 0)
            let committed = store.game
            #expect(committed.battle == nil && committed.active?.hp == committed.active?.maxHP)
            #expect(committed.money == before.money - 40) // Lv.5 × 4 × 2 (CalcMoneyLoss, restored 7498659c)
            #expect(store.localBattleSteps.compactMap(\.defeatStage) == [.sceneFade, .blackout, .exitFade, .rescue, .rescueExit, .recovered])
            #expect(store.localBattleSteps.last?.defeatStage == .recovered)
            #expect(!store.localBattleSteps.contains { $0.message == "모두 회복되었다!" })
            store.useMove(at: 0)
            #expect(store.game == committed)
            for _ in 0..<500 where !store.localBattleSteps.isEmpty { advanceLocalBattleTestReceipt(store) }
            #expect(store.game == committed)
            #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game == committed)
        }
    }
}

@MainActor
private final class DefeatTestNotificationTransport: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}
