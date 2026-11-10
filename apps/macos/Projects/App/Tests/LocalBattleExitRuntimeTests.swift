import Foundation
import GameNotifications
import PetDomain
import Testing
import TokenUsageTracking

@MainActor
struct LocalBattleExitRuntimeTests {
    @Test func exitFollowsXPAndResultsOnceButNotAnIntermediateGymKO() throws {
        for continuesGym in [false, true] {
            let suite = "xp-exit-\(UUID())", folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let defaults = try #require(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
            var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
            var player = try #require(game.active)
            player.moves = [.init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
            var foe = GamePokemon(species: "Rattata", level: 20); foe.hp = 1
            foe.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150, type: "normal", damageClass: "status")]
            var battle = BattleState(wild: foe, log: "")
            battle.localRandomState = 1; battle.playerStages = ["speed": 6]; battle.opponentStages = ["speed": -6]
            battle.playerConditions = ["ability-entered": 1]; battle.opponentConditions = ["ability-entered": 1]
            battle.experienceParticipantIDs = [player.id]
            if continuesGym { battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [foe], opponentCount: 2) }
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
            json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
            json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
            game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
            let url = folder.appendingPathComponent("game.json")
            try LocalGameSaveStore(url: url).save(game)
            let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: ExitTestNotificationTransport(),
                reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
            store.useMove(at: 0)
            let awardIndex = try #require(store.localBattleSteps.firstIndex { $0.experienceAward != nil })
            #expect(store.localBattleSteps[awardIndex].experienceRecipient?.id == player.id)
            #expect(store.localBattleSteps.filter(\.fadesBattleOut).count == (continuesGym ? 0 : 1))
            if !continuesGym {
                #expect(store.localBattleSteps.last?.fadesBattleOut == true)
                #expect(awardIndex < store.localBattleSteps.count - 2)
            }
            let committed = store.game
            store.useMove(at: 0)
            #expect(store.game == committed)
            var expected = committed
            for pet in committed.pokemon {
                for move in pet.learning?.pending ?? [] {
                    if let moveID = move.moveId { expected.chooseLocalMove(pokemonID: pet.id, moveID: moveID, slot: -1, afterDefeating: foe.id) }
                }
            }
            for _ in 0..<500 where !store.localBattleSteps.isEmpty { advanceLocalBattleTestReceipt(store) }
            #expect(store.game == expected)
            #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game == expected)
        }
    }
}

@MainActor
private final class ExitTestNotificationTransport: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}
