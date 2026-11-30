import Foundation
import Testing
@testable import PetDomain

/// HGSS base points (effort values) and vitamins (docs/specs/2026-11-30-lounge-frontier-bp.md).
struct EffortValueTests {
    private func pokemon(_ name: String, level: Int = 5, hp: Int? = nil) -> GamePokemon {
        var pet = GamePokemon(species: name, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [.init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
        if let hp { pet.hp = hp }
        return pet
    }

    private func game(roster: [GamePokemon], battle: BattleState?) throws -> TrainerGame {
        var base = TrainerGame()
        base.chooseStarter("Bulbasaur")
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(roster))
        json["activeID"] = roster[0].id.uuidString
        json["battle"] = try battle.map { try JSONSerialization.jsonObject(with: JSONEncoder().encode($0)) }
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// `TryModEV`: +10 up to 100 in the stat, and never past 510 in total.
    @Test func vitaminFollowsTryModEV() {
        #expect(GamePokemon.vitaminEffort(nil, stat: 1) == [0, 10, 0, 0, 0, 0])
        #expect(GamePokemon.vitaminEffort([0, 95, 0, 0, 0, 0], stat: 1) == [0, 100, 0, 0, 0, 0])
        #expect(GamePokemon.vitaminEffort([0, 100, 0, 0, 0, 0], stat: 1) == nil)
        #expect(GamePokemon.vitaminEffort([255, 0, 250, 0, 0, 0], stat: 1) == [255, 5, 250, 0, 0, 0])
        #expect(GamePokemon.vitaminEffort([255, 0, 255, 0, 0, 0], stat: 1) == nil)
    }

    /// `BattleScript_CalcEffortValues`: HGSS stat order (Speed before Sp. Atk), 510 total, 255 per stat.
    @Test func knockoutGainFollowsHGSSOrderAndCaps() {
        var pet = pokemon("Bulbasaur")
        pet.effortValues = [255, 0, 0, 0, 0, 253]
        pet.gainEffort([0, 0, 0, 2, 1, 3]) // Spe first: +2 (255 cap), then SpA +0 (510 reached)
        #expect(pet.effortValues == [255, 0, 0, 0, 0, 255])
        pet.effortValues = [0, 0, 0, 0, 0, 0]
        pet.gainEffort([0, 0, 0, 2, 1, 0])
        #expect(pet.effortValues == [0, 0, 0, 2, 1, 0])
    }

    /// `CalcMonLevelAndStats`: (2 × base + IV + EV / 4) × level / 100 + 5, then the nature.
    @Test func statsUseAQuarterOfTheEffortValues() throws {
        var pet = pokemon("Machamp", level: 100)
        let hp = pet.serverStats!.values[0]
        pet.effortValues = [0, 252, 0, 0, 0, 0]
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        let stats = try #require(pet.serverStats)
        let nature = try #require(LocalBattleCatalog.stats.natures.first { $0.name == stats.nature })
        let factor = nature.increasedStat == nature.decreasedStat ? 100 : nature.increasedStat == 1 ? 110 : nature.decreasedStat == 1 ? 90 : 100
        #expect(stats.values[1] == ((2 * 130 + stats.ivs[1] + 63) * 100 / 100 + 5) * factor / 100)
        #expect(stats.values[0] == hp)
    }

    /// The faint EXP flow gives base points; a capture gives none.
    @Test func wildKnockoutGivesBasePointsButCaptureDoesNot() throws {
        let active = pokemon("Bulbasaur")
        var foe = pokemon("Pidgey", hp: 1)
        foe.moves = [LocalMoveCatalog.data.moves.first { $0.moveId == 150 }!]
        var battle = BattleState(wild: foe, log: "")
        battle.localRandomState = 1
        var game = try game(roster: [active], battle: battle)
        game.performLocalCommand(.strike(slot: 0)) { _ in }
        #expect(game.pokemon[0].effortValues == [0, 0, 0, 0, 0, 1])

        var captured = try self.game(roster: [active], battle: battle)
        var copy = try #require(captured.battle)
        captured.awardOpponentExperience(in: &copy, captured: true) { _ in }
        #expect(captured.pokemon[0].effortValues == nil)
    }

    /// Field use only: `UseItemOnPokemon` raises the base points and recalculates the stats right away.
    @Test func proteinRaisesAttackOutsideBattleOnly() throws {
        let active = pokemon("Machamp", level: 50)
        var field = try game(roster: [active], battle: nil)
        field.inventory = Inventory(stacks: [.protein: 2])
        field.performLocalCommand(.useItem(.protein, on: active.id, moveSlot: nil)) { _ in }
        #expect(field.pokemon[0].effortValues == [0, 10, 0, 0, 0, 0])
        #expect(field.pokemon[0].serverStats!.values[1] >= active.serverStats!.values[1])
        #expect(field.inventory.quantity(of: .protein) == 1)
        #expect(field.message.contains("기초 포인트"))

        var inBattle = try game(roster: [active], battle: BattleState(wild: pokemon("Pidgey"), log: ""))
        inBattle.inventory = Inventory(stacks: [.protein: 1])
        inBattle.performLocalCommand(.useItem(.protein, on: active.id, moveSlot: nil)) { _ in }
        #expect(inBattle.pokemon[0].effortValues == nil)
        #expect(inBattle.inventory.quantity(of: .protein) == 1)
    }

    /// Nearby trade rebuilds a Pokémon with its base points only when they are within HGSS limits.
    @Test func tradeKeepsLegalBasePointsAndRefusesOthers() throws {
        var pet = GamePokemon(species: "Machamp", level: 50), random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.effortValues = [0, 252, 0, 0, 0, 0]
        pet.heldItem = "focus-sash"
        let rebuilt = try #require(PokemonLegality.verified(pet))
        #expect(rebuilt.effortValues == pet.effortValues && rebuilt.heldItem == "focus-sash")
        pet.effortValues = [255, 255, 1, 0, 0, 0]
        #expect(PokemonLegality.verified(pet) == nil)
    }
}
