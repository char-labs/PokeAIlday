import Foundation
import Testing
@testable import PetDomain

struct TrainerGameRampageTests {
    @Test(arguments: [37, 200]) func forcedContinuationAcceptsZeroPPDespiteAnotherAvailableMove(moveID: Int) throws {
        var player = GamePokemon(species: "Dragonite", level: 20), opponent = GamePokemon(species: "Snorlax", level: 100)
        var random = LocalBattleRandom(state: 1)
        player.refreshLocalStats(random: &random); opponent.refreshLocalStats(random: &random)
        player.ability = nil; opponent.ability = nil
        var rampage = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == moveID }); rampage.pp = 0
        let splash = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 })
        player.moves = [rampage, splash]; opponent.moves = [splash]
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = 1; battle.playerConditions = ["ability-entered": 1, "rampage-turns": 1, "locked-slot": 0, "locked-move": moveID]
        battle.opponentConditions = ["ability-entered": 1]
        var base = TrainerGame(); base.chooseLocalStarter("Bulbasaur", seed: 1)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
        json["activeID"] = player.id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        var trainer = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        var steps: [LocalBattleStep] = []
        trainer.performLocalCommand("strike", item: "0") { steps.append($0) }
        #expect(steps.contains { $0.playerActs && $0.move?.moveId == moveID })
        #expect(trainer.active?.moves[0].pp == 0 && trainer.active?.moves[1].pp == splash.pp)
        #expect(trainer.battle?.wild.moves[0].pp == splash.pp - 1)
        #expect(trainer.battle?.playerConditions?["rampage-turns"] == nil)
        #expect(trainer.battle?.playerConditions?["locked-slot"] == nil)
        #expect(trainer.battle?.playerConditions?["confusion"] != nil)
    }
}
