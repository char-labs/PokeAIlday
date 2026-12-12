import Foundation
import Testing
@testable import PetDomain

/// Spec 2026-12-12-trainer-replacement-after-faint. Original: Gen 4 `BattleAI_PostKOSwitchIn` (pokeplatinum battle_lib.c),
/// with the app's choice to weigh the weakness first, as the voluntary switch does.
struct LocalOpponentReplacementTests {
    private func pet(_ species: String, level: Int, moves: [Int]) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random, initialIVs: Array(repeating: 15, count: 6), initialNature: "hardy")
        pet.ability = nil
        pet.moves = try moves.map { id in try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id }) }
        return pet
    }

    private func trainer(party: [GamePokemon], battle: BattleState) throws -> TrainerGame {
        let encoder = JSONEncoder()
        var json = try #require(JSONSerialization.jsonObject(with: encoder.encode(TrainerGame())) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: encoder.encode(party))
        json["activeID"] = party.first?.id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: encoder.encode(battle))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// Giovanni's bench in party order, as GymLeaderParty gives it, with Nidoking about to faint.
    private func giovanniBattle(facing player: GamePokemon) throws -> BattleState {
        var nidoking = try pet("Nidoking", level: 45, moves: [414, 247, 53, 85])
        nidoking.hp = 1
        let bench = [
            try pet("Rhyhorn", level: 45, moves: [444, 89, 92, 36]),
            try pet("Dugtrio", level: 42, moves: [89, 389, 444, 163]),
            try pet("Nidoqueen", level: 44, moves: [414, 58, 247, 85]),
            try pet("Rhydon", level: 50, moves: [89, 444, 421, 359]),
        ]
        var battle = BattleState(wild: nidoking, log: "")
        battle.gym = .init(gymId: "earth", remainingOpponents: bench, opponentCount: 5)
        LocalCombat.planOpponent(in: &battle, lead: player, party: [player], seed: 91)
        return battle
    }

    @Test func giovanniSendsAThunderboltUserInsteadOfRhyhornAgainstGyarados() throws {
        let gyarados = try pet("Gyarados", level: 60, moves: [127, 423])
        var game = try trainer(party: [gyarados], battle: try giovanniBattle(facing: gyarados))
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
        let sent = steps.filter { $0.pokemonTransition?.kind == .sendOut && $0.pokemonTransition?.isPlayer == false }
        #expect(sent.map(\.opponent.name) == ["Nidoqueen"])
        #expect(game.battle?.wild.name == "Nidoqueen")

        // The Pokémon sent out after the faint stays in: no recall on the next turn.
        steps = []
        game.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
        #expect(!steps.contains { $0.pokemonTransition?.kind == .recall && $0.pokemonTransition?.isPlayer == false })
    }

    @Test func partyOrderStaysWhenTheChoiceIsUnknownOrEveryReserveFaintsOnEntry() throws {
        let gyarados = try pet("Gyarados", level: 60, moves: [127, 423])
        var battle = try giovanniBattle(facing: gyarados)
        #expect(LocalCombat.opponentReplacementIndex(in: battle, facing: gyarados) == 2)

        var fainted = gyarados
        fainted.hp = 0
        #expect(LocalCombat.opponentReplacementIndex(in: battle, facing: fainted) == nil)

        for index in battle.gym!.remainingOpponents.indices { battle.gym!.remainingOpponents[index].hp = 1 }
        battle.opponentConditions = ["spikes": 1]
        #expect(LocalCombat.opponentReplacementIndex(in: battle, facing: gyarados) == nil)
    }
}
