import Foundation
import GameNotifications
import PetDomain
import Testing
import TokenUsageTracking

@MainActor
struct LocalBattleExitRuntimeTests {
    @Test func exitFollowsXPAndResultsOnceButNotAnIntermediateGymKO() throws {
        for (continuesGym, chargesFirst) in [(false, false), (true, false), (false, true)] {
            let suite = "xp-exit-\(UUID())", folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let defaults = try #require(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
            var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
            var player = try #require(game.active)
            player.moves = [
                chargesFirst
                    ? .init(name: "Solar Beam", power: 120, pp: 10, maxPP: 10, moveId: 76, type: "grass", damageClass: "special")
                    : .init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")
            ]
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
            func loadStore() -> TokenUsageStore {
                TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: ExitTestNotificationTransport(),
                    reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
            }
            var store = loadStore()
            if chargesFirst {
                store.useMove(at: 0)
                let charge = try #require(store.localBattleSteps.first { $0.playerActs && $0.move?.moveId == 76 })
                #expect(charge.playsMoveAnimation && charge.animationVariant == 0)
                #expect(store.game.battle?.wild.hp == 1)
                #expect(store.game.active?.moves[0].pp == 9)
                #expect(store.game.battle?.playerConditions?["charging-move"] == 76)
                for _ in 0..<20 where !store.localBattleSteps.isEmpty { advanceLocalBattleTestReceipt(store) }
                #expect(store.localBattleSteps.isEmpty)
                store = loadStore()
                #expect(store.game.battle?.playerConditions?["charging-move"] == 76)
            }
            store.useMove(at: 0)
            if chargesFirst {
                let release = try #require(store.localBattleSteps.first { $0.playerActs && $0.move?.moveId == 76 })
                #expect(release.playsMoveAnimation && release.animationVariant == 1)
                #expect(release.initialOpponentHP == 1 && release.opponent.hp == 0)
                #expect(store.game.active?.moves[0].pp == 9)
            }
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
