import Foundation
import GameNotifications
import TokenUsageTracking
import PetDomain
import Testing

/// Old battle tests must explicitly resolve learning decisions instead of skipping them.
@MainActor
func advanceLocalBattleTestReceipt(_ store: TokenUsageStore) {
    if let step = store.localBattleSteps.first, let moveID = step.learningMove?.moveId, let recipient = step.experienceRecipient {
        store.chooseBattleLearnedMove(pokemonID: recipient.id, moveID: moveID, replacing: -1)
    } else { store.advanceLocalBattleDialogue() }
}

@MainActor
struct BattleLearningRuntimeTests {
    @Test func learningBlocksExitAndCommitsEachChoiceBeforeSuccessDialogue() throws {
        for (continuesGym, fullMoves) in [(false, false), (false, true), (true, false), (true, true)] {
            let suite = "battle-learning-\(UUID())"
            let defaults = try #require(UserDefaults(suiteName: suite))
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
            defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
            var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
            var player = try #require(game.active)
            player.moves = [.init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special"),
                .init(name: "Growl", power: 0, pp: 12, maxPP: 40, moveId: 45),
                .init(name: "Tackle", power: 40, pp: 15, maxPP: 35, moveId: 33),
                .init(name: "Splash", power: 0, pp: 11, maxPP: 40, moveId: 150)]
            if !fullMoves { player.moves = Array(player.moves.prefix(1)) }
            var foe = GamePokemon(species: "Rattata", level: 100); foe.hp = 1
            foe.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150)]
            var battle = BattleState(wild: foe, log: "")
            battle.localRandomState = 1; battle.playerStages = ["speed": 6]; battle.opponentStages = ["speed": -6]
            battle.playerConditions = ["ability-entered": 1]; battle.opponentConditions = ["ability-entered": 1]
            if continuesGym { battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [GamePokemon(species: "Geodude", level: 12)], opponentCount: 2) }
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
            json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
            json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
            game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
            let url = folder.appendingPathComponent("game.json")
            try LocalGameSaveStore(url: url).save(game)
            if !continuesGym && fullMoves {
                let fixture = URL(fileURLWithPath: "/tmp/pokeailday-battle-learning-qa-game.json")
                try Data(contentsOf: url).write(to: fixture)
            }
            let store = TokenUsageStore(defaults: defaults, localSaveURL: url, notificationTransport: LearningNotificationTransport(),
                reader: LocalTokenUsageReader(claudeRoot: folder.appendingPathComponent("claude"), codexRoot: folder.appendingPathComponent("codex")))
            store.useMove(at: 0)
            #expect(store.localBattleSteps.contains { $0.learningMove != nil })
            for _ in 0..<300 where store.localBattleSteps.first?.learningMove == nil && !store.localBattleSteps.isEmpty { store.advanceLocalBattleDialogue() }
            let prompt = try #require(store.localBattleSteps.first)
            let moveID = try #require(prompt.learningMove?.moveId)
            #expect(!store.canPresentMoveLearning)
            store.advanceLocalBattleDialogue()
            #expect(store.localBattleSteps.first?.id == prompt.id)
            let before = store.game
            store.chooseBattleLearnedMove(pokemonID: UUID(), moveID: moveID, replacing: 0)
            store.useMove(at: 0)
            #expect(store.game == before)
            try FileManager.default.removeItem(at: url)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            store.chooseBattleLearnedMove(pokemonID: player.id, moveID: moveID, replacing: 0)
            #expect(store.game == before && store.connectionIssue != nil)
            #expect(store.localBattleSteps.first?.id == prompt.id)
            try FileManager.default.removeItem(at: url)
            store.chooseBattleLearnedMove(pokemonID: player.id, moveID: moveID, replacing: 0)
            #expect(store.game.active?.moves.contains { $0.moveId == moveID } == true)
            if fullMoves {
                #expect(store.game.active?.moves[1].pp == 12)
                #expect(store.localBattleSteps.first?.message == "1, 2, ... 짠!")
            } else {
                #expect(store.game.active?.moves.count == 2)
                #expect(store.localBattleSteps.first?.message.contains("배웠다!") == true)
            }
            #expect(store.localBattleSteps.first?.experienceRecipient?.progression.profile.level == prompt.experienceDisplayLevel)
            #expect(store.localBattleSteps.first?.experienceRecipient?.hp == prompt.experienceRecipient?.hp)
            #expect(try LocalGameSaveStore(url: url).load()?.snapshot.game == store.game)
            let after = store.game
            store.chooseBattleLearnedMove(pokemonID: player.id, moveID: moveID, replacing: 1)
            #expect(store.game == after)
            for _ in 0..<500 where !store.localBattleSteps.isEmpty { advanceLocalBattleTestReceipt(store) }
            #expect(store.localBattleSteps.isEmpty)
            #expect(store.game.active?.learning?.pending.isEmpty == true)
            #expect((store.game.battle != nil) == continuesGym)
        }
    }
}

@MainActor
private final class LearningNotificationTransport: GameNotificationTransport {
    func permission() async -> GameNotificationPermission { .denied }
    func requestPermission() async throws -> Bool { false }
    func deliver(_ notice: GameNotice) async throws {}
    func remove(ids: [String]) {}
}
