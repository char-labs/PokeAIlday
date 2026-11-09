import Foundation
import Testing
@testable import PetDomain

struct HealthyRepresentativeFallbackTests {
    private func pet(_ name: String, hp: Int? = nil, move: Int = 150, level: Int = 30) throws -> GamePokemon {
        var value = GamePokemon(species: name, level: level)
        var random = LocalBattleRandom(state: 1)
        value.refreshLocalStats(random: &random); value.ability = nil
        value.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        if let hp { value.hp = hp }
        return value
    }
    private func game(_ party: [GamePokemon], active: UUID? = nil, battle: BattleState? = nil) throws -> TrainerGame {
        var base = TrainerGame(); base.chooseLocalStarter("Bulbasaur", seed: 1)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(party))
        json["activeID"] = (active ?? party[0].id).uuidString
        if let battle { json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle)) }
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }
    @Test(arguments: [false, true]) func faintWaitsForUserChoiceWithoutAnotherOpponentAction(gym: Bool) throws {
        let first = try pet("Bulbasaur", hp: 1), second = try pet("Squirtle"), third = try pet("Charmander")
        var battle = BattleState(wild: try pet("Mewtwo", move: 129, level: 100), log: "")
        if gym { battle.gym = .init(gymId: "boulder", remainingOpponents: [], opponentCount: 1) }
        battle.localRandomState = 1; battle.playerStages = ["speed": -6]; battle.opponentStages = ["speed": 6]
        battle.weather = .init(kind: "rain", remainingTurns: 5)
        var trainer = try game([first, second, third], battle: battle)
        let money = trainer.money, inventory = trainer.inventory
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand("strike", item: "0") { pages.append($0) }
        #expect(trainer.activeID == first.id && trainer.active?.hp == 0)
        #expect(trainer.battle?.awaitsPlayerSwitch == true)
        #expect(trainer.battle?.wild.moves[0].pp == 19)
        #expect(trainer.battle?.weather?.remainingTurns == 4)
        #expect(trainer.money == money && trainer.inventory == inventory)
        #expect(pages.filter { $0.faintedSideIsPlayer == true }.count == 1)
        #expect(pages.compactMap(\.pokemonTransition).isEmpty)
        let waiting = trainer
        trainer.performLocalCommand("switchGym", pokemonID: first.id)
        trainer.performLocalCommand("switchGym", pokemonID: UUID())
        trainer.performLocalCommand("strike", item: "0")
        #expect(trainer == waiting)
        trainer.performLocalCommand("switchGym", pokemonID: third.id) { pages.append($0) }
        #expect(trainer.activeID == third.id && trainer.active?.hp == third.hp)
        #expect(trainer.battle?.awaitsPlayerSwitch == false)
        #expect(trainer.battle?.wild.moves[0].pp == 19)
        #expect(trainer.battle?.weather?.remainingTurns == 4)
        #expect(pages.compactMap(\.pokemonTransition).map(\.kind) == [.sendOut])
        #expect(pages.first { $0.pokemonTransition != nil }?.player.id == third.id)
        #expect(trainer.battle?.experienceParticipantIDs?.isSuperset(of: [first.id, third.id]) == true)
        #expect(trainer.battle?.experienceParticipantIDs?.contains(second.id) == false)
    }
    @Test func resumedFaintWaitsWithoutSpendingATurnAndDesktopFallbackStillWraps() throws {
        let first = try pet("Bulbasaur", hp: 0), second = try pet("Squirtle", hp: 0), third = try pet("Charmander")
        var battle = BattleState(wild: try pet("Snorlax"), log: "")
        battle.pendingPlayerSwitch = "faint"; battle.localRandomState = 1
        var trainer = try game([first, second, third], battle: battle)
        let waiting = trainer
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand("resumeFainted") { pages.append($0) }
        #expect(trainer == waiting && pages.isEmpty)
        #expect(trainer.activeID == first.id && trainer.battle?.awaitsPlayerSwitch == true)
        #expect(trainer.battle?.wild.moves[0].pp == 40)
        let healthy = try pet("Pikachu"), last = try pet("Pidgey", hp: 0)
        trainer = try game([healthy, second, last], active: last.id)
        trainer.performLocalCommand("resumeFainted")
        #expect(trainer.activeID == healthy.id)
        trainer.chooseActive(last.id)
        #expect(trainer.activeID == healthy.id)
    }
    @Test func entryHazardsRequireAnotherUserChoiceWhenSelectedMemberFaints() throws {
        let first = try pet("Bulbasaur", hp: 0), second = try pet("Squirtle", hp: 1), third = try pet("Charmander")
        var battle = BattleState(wild: try pet("Snorlax"), log: "")
        battle.pendingPlayerSwitch = "faint"; battle.playerConditions = ["spikes": 3]; battle.localRandomState = 1
        var trainer = try game([first, second, third], battle: battle)
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand("resumeFainted") { pages.append($0) }
        #expect(pages.isEmpty && trainer.activeID == first.id)
        trainer.performLocalCommand("switchGym", pokemonID: second.id) { pages.append($0) }
        #expect(trainer.activeID == second.id && trainer.active?.hp == 0 && trainer.battle?.awaitsPlayerSwitch == true)
        trainer.performLocalCommand("switchGym", pokemonID: third.id) { pages.append($0) }
        #expect(trainer.activeID == third.id && trainer.active!.hp > 0 && trainer.active!.hp < third.hp)
        #expect(trainer.pokemon[1].hp == 0 && trainer.battle?.awaitsPlayerSwitch == false)
        #expect(trainer.battle?.wild.moves[0].pp == 40)
        #expect(pages.filter { $0.pokemonTransition?.kind == .sendOut }.map { $0.player.id } == [second.id, third.id])
        #expect(pages.filter { $0.faintedSideIsPlayer == true }.map { $0.player.id } == [second.id])
    }
    @Test func noSurvivorUsesBlackoutAndRestoresPartyInsteadOfLooping() throws {
        let first = try pet("Bulbasaur", hp: 0), second = try pet("Squirtle", hp: 1)
        var battle = BattleState(wild: try pet("Snorlax"), log: "")
        battle.pendingPlayerSwitch = "faint"; battle.playerConditions = ["spikes": 3]
        var trainer = try game([first, second], battle: battle)
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand("resumeFainted") { pages.append($0) }
        #expect(trainer.activeID == first.id && trainer.battle?.awaitsPlayerSwitch == true)
        trainer.performLocalCommand("switchGym", pokemonID: second.id) { pages.append($0) }
        #expect(trainer.battle == nil && trainer.active!.hp > 0)
        #expect(pages.filter { $0.defeatStage == .blackout }.count == 1)
        #expect(trainer.pokemon.allSatisfy { $0.hp == $0.maxHP })
    }
    @Test func simultaneousKOWithRemainingGymOpponentWaitsForTheChosenSuccessor() throws {
        let first = try pet("Snorlax", hp: 1, move: 38, level: 100), second = try pet("Squirtle")
        var foe = try pet("Magikarp", hp: 1, level: 1); foe.status = .sleep
        let next = try pet("Jynx")
        var battle = BattleState(wild: foe, log: "")
        battle.gym = .init(gymId: "boulder", remainingOpponents: [next], opponentCount: 2)
        battle.localRandomState = 1; battle.playerStages = ["accuracy": 6, "speed": 6]
        var trainer = try game([first, second], battle: battle)
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand("strike", item: "0") { pages.append($0) }
        #expect(trainer.activeID == first.id && trainer.active?.hp == 0)
        #expect(trainer.battle?.awaitsPlayerSwitch == true)
        #expect(pages.compactMap(\.pokemonTransition).map(\.isPlayer) == [false])
        trainer.performLocalCommand("switchGym", pokemonID: second.id) { pages.append($0) }
        #expect(trainer.activeID == second.id && trainer.active!.hp > 0)
        #expect(trainer.battle?.wild.id == next.id && trainer.battle?.wild.moves[0].pp == 40)
        #expect(trainer.battle?.awaitsPlayerSwitch == false)
        #expect(pages.filter { $0.faintedSideIsPlayer == true }.count == 1)
        #expect(pages.compactMap(\.pokemonTransition).map(\.isPlayer) == [false, true])
    }
    @Test func simultaneousFinalKOSelectsHealthyRepresentativeAfterVictoryWithoutSendingIntoEmptyField() throws {
        let first = try pet("Snorlax", hp: 1, move: 38, level: 100), second = try pet("Squirtle")
        var foe = try pet("Magikarp", hp: 1, level: 1); foe.status = .sleep
        var battle = BattleState(wild: foe, log: "")
        battle.localRandomState = 1; battle.playerStages = ["accuracy": 6, "speed": 6]
        var trainer = try game([first, second], battle: battle)
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand("strike", item: "0") { pages.append($0) }
        #expect(trainer.battle == nil && trainer.activeID == second.id)
        #expect(trainer.pokemon[0].hp == 0 && trainer.active?.hp == second.hp)
        #expect(pages.compactMap(\.pokemonTransition).isEmpty)
    }
}
