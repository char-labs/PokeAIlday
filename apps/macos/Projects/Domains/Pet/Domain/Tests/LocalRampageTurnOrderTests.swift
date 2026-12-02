import Testing
@testable import PetDomain

/// Thrash, Petal Dance and Outrage follow HGSS: effect_script_0027 sets the rampage only when the hit connects
/// (subscript_0044_Rampage, 2–3 turns); UMC_STATE_RAMPAGE (battle_controller_player.c) counts it down at the end of
/// each turn and runs subscript_0051_RampageEnd at zero unless ov12_02252218 found the move stopped or without effect.
struct LocalRampageTurnOrderTests {
    private func pokemon(_ species: String, move id: Int) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: 50)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id })]
        return pet
    }

    private func turn(player: inout GamePokemon, against opponent: GamePokemon, conditions: [String: Int], seed: UInt64 = 1)
        -> (battle: BattleState, steps: [LocalBattleStep]) {
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = seed
        battle.playerConditions = ["ability-entered": 1].merging(conditions) { $1 }
        battle.opponentConditions = ["ability-entered": 1]
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        return (battle, steps)
    }

    private func fatigue(_ steps: [LocalBattleStep]) -> Int? { steps.firstIndex { $0.message.contains("지쳐서 혼란에 빠졌다") } }

    @Test(arguments: [37, 80, 200]) func fatigueConfusionComesAtTheEndOfTheTurnAfterBothMoves(moveID: Int) throws {
        for seed: UInt64 in 1...6 {
            var player = try pokemon("Snorlax", move: moveID)
            let (battle, steps) = turn(player: &player, against: try pokemon("Snorlax", move: 150),
                                       conditions: ["rampage-turns": 1, "locked-slot": 0, "locked-move": moveID], seed: seed)
            let line = try #require(fatigue(steps))
            let lastMove = try #require(steps.lastIndex { $0.move != nil })
            #expect(line > lastMove, "seed \(seed)")
            #expect(steps[line].confusion == .init(isPlayer: true, phase: .inflicted))
            #expect(battle.playerConditions?["confusion"] != nil && battle.playerConditions?["locked-move"] == nil)
        }
    }

    @Test func theLastHitKnockingOutTheWildPokemonEndsTheBattleWithoutConfusion() throws {
        var player = try pokemon("Snorlax", move: 37)
        var foe = try pokemon("Rattata", move: 150)
        foe.hp = 1
        let (battle, steps) = turn(player: &player, against: foe, conditions: ["rampage-turns": 1, "locked-slot": 0, "locked-move": 37])
        #expect(battle.wild.hp == 0)
        #expect(fatigue(steps) == nil && battle.playerConditions?["confusion"] == nil)
    }

    @Test func aFirstThrashWithoutEffectDoesNotLock() throws {
        var player = try pokemon("Snorlax", move: 37)
        let (battle, _) = turn(player: &player, against: try pokemon("Gengar", move: 150), conditions: [:])
        #expect(battle.playerConditions?["rampage-turns"] == nil && battle.playerConditions?["locked-move"] == nil)
    }

    @Test func aRampageIntoAnImmuneTargetEndsWithoutConfusion() throws {
        var player = try pokemon("Snorlax", move: 37)
        let (battle, steps) = turn(player: &player, against: try pokemon("Gengar", move: 150),
                                   conditions: ["rampage-turns": 1, "locked-slot": 0, "locked-move": 37])
        #expect(steps.contains { $0.move?.moveId == 37 })
        #expect(fatigue(steps) == nil && battle.playerConditions?["confusion"] == nil)
        #expect(battle.playerConditions?["rampage-turns"] == nil && battle.playerConditions?["locked-move"] == nil)
    }

    @Test func anAlreadyConfusedPokemonGetsNoFatigueLine() throws {
        var acted = false
        for seed: UInt64 in 1...12 {
            var player = try pokemon("Snorlax", move: 37)
            let (battle, steps) = turn(player: &player, against: try pokemon("Snorlax", move: 150),
                                       conditions: ["rampage-turns": 1, "locked-slot": 0, "locked-move": 37, "confusion": 4], seed: seed)
            acted = acted || steps.contains { $0.move?.moveId == 37 }
            #expect(fatigue(steps) == nil, "seed \(seed)")
            #expect(battle.playerConditions?["locked-move"] == nil)
        }
        #expect(acted)
    }

    @Test func aFrozenPokemonKeepsItsRampageCounting() throws {
        var stayedFrozen = false
        for seed: UInt64 in 1...12 {
            var player = try pokemon("Snorlax", move: 37)
            player.status = .freeze
            let (battle, _) = turn(player: &player, against: try pokemon("Snorlax", move: 150),
                                   conditions: ["rampage-turns": 2, "locked-slot": 0, "locked-move": 37], seed: seed)
            guard player.status == .freeze else { continue }
            stayedFrozen = true
            #expect(battle.playerConditions?["rampage-turns"] == 1 && battle.playerConditions?["locked-move"] == 37, "seed \(seed)")
        }
        #expect(stayedFrozen)
    }
}
