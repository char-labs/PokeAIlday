import Foundation
import Testing
@testable import PetDomain

struct LocalSwitchPlaybackTests {
    private func pokemon(_ species: String) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: 30)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 })]
        return pet
    }
    private func game(_ party: [GamePokemon], conditions: [String: Int] = [:], pending: String? = nil) throws -> TrainerGame {
        var base = TrainerGame()
        base.chooseLocalStarter("Bulbasaur", seed: 1)
        var battle = BattleState(wild: try pokemon("Snorlax"), log: "")
        battle.localRandomState = 1
        battle.playerConditions = conditions
        battle.pendingPlayerSwitch = pending
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        json["activeID"] = party[0].id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }
    @Test func voluntarySwitchSnapshotsRecallAndSendBeforeHazardsAndSingleOpponentAction() throws {
        let outgoing = try pokemon("Bulbasaur")
        var incoming = try pokemon("Squirtle")
        incoming.captureBall = .greatBall
        var trainer = try game([outgoing, incoming], conditions: ["spikes": 1])
        let inventory = trainer.inventory
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand("switchGym", pokemonID: incoming.id) { pages.append($0) }
        let transitions = pages.filter { $0.pokemonTransition != nil }
        #expect(transitions.map { $0.pokemonTransition!.kind } == [.recall, .sendOut])
        #expect(transitions.map { $0.player.id } == [outgoing.id, incoming.id])
        #expect(transitions[1].pokemonTransition?.ball == .greatBall)
        #expect(transitions[1].player.hp == incoming.hp)
        #expect(trainer.active!.hp < incoming.hp)
        #expect(pages.filter { $0.move?.moveId == 150 }.count == 1)
        #expect(trainer.inventory == inventory)
        #expect(trainer.activeID == incoming.id)
    }
    @Test func faintReplacementAndBatonPassSkipSecondRecall() throws {
        let incoming = try pokemon("Squirtle")
        for pending in ["fainted", "baton-pass"] {
            var outgoing = try pokemon("Bulbasaur")
            if pending == "fainted" { outgoing.hp = 0 }
            var trainer = try game([outgoing, incoming], pending: pending)
            var pages: [LocalBattleStep] = []
            trainer.performLocalCommand("switchGym", pokemonID: incoming.id) { pages.append($0) }
            #expect(pages.compactMap(\.pokemonTransition).map(\.kind) == [.sendOut])
            if pending == "fainted" { #expect(!pages.contains { $0.move != nil }) }
        }
    }
    @Test func invalidOrTrappedSelectionNeverEmitsTransition() throws {
        let outgoing = try pokemon("Bulbasaur")
        var incoming = try pokemon("Squirtle")
        for mode in 0..<3 {
            if mode == 1 { incoming.hp = 0 }
            var trainer = try game([outgoing, incoming], conditions: mode == 2 ? ["mean-look": 1] : [:])
            var pages: [LocalBattleStep] = []
            trainer.performLocalCommand("switchGym", pokemonID: mode == 0 ? outgoing.id : incoming.id) { pages.append($0) }
            #expect(pages.isEmpty)
            #expect(trainer.activeID == outgoing.id)
            incoming.hp = incoming.maxHP
        }
    }
    @Test func oldSaveWithoutCaptureBallStillDecodes() throws {
        let pet = try pokemon("Bulbasaur")
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(pet)) as? [String: Any])
        json.removeValue(forKey: "captureBall")
        let restored = try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(restored.captureBall == nil)
    }
}
