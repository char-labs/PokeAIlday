import Testing
@testable import PetDomain

struct LocalMoveAnimationOutcomeTests {
    private func pokemon(_ species: String, move: Int) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: 30)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return pet
    }
    private func announcement(_ id: Int, steps: [LocalBattleStep]) throws -> LocalBattleStep {
        try #require(steps.first { $0.move?.moveId == id })
    }

    @Test func missedMoveKeepsAttemptAndConsumesPPWithoutPlayingAnimation() throws {
        var observedMiss = false
        for seed in UInt64(1)...40 {
            var player = try pokemon("Meowth", move: 33)
            var battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
            battle.playerStages = ["accuracy": -6]; battle.opponentStages = ["evasion": 6]
            battle.localRandomState = seed
            let hp = battle.wild.hp, pp = player.moves[0].pp
            var steps: [LocalBattleStep] = []
            LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
            if battle.wild.hp == hp {
                observedMiss = true
                #expect(try !announcement(33, steps: steps).playsMoveAnimation)
                #expect(player.moves[0].pp == pp - 1)
            }
        }
        #expect(observedMiss)
    }

    @Test func protectAndTypeImmunityCancelOnlyTheAttemptAnimation() throws {
        var player = try pokemon("Meowth", move: 33)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 182), log: "")
        battle.localRandomState = 1
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(try !announcement(33, steps: steps).playsMoveAnimation)
        #expect(try announcement(182, steps: steps).playsMoveAnimation)
        player = try pokemon("Pikachu", move: 84)
        battle = BattleState(wild: try pokemon("Geodude", move: 150), log: "")
        battle.localRandomState = 1; steps = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(try !announcement(84, steps: steps).playsMoveAnimation)
    }

    @Test func cappedAndRealGrowlHaveDifferentAnimationOutcomes() throws {
        for capped in [false, true] {
            var player = try pokemon("Meowth", move: 45)
            var battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
            if capped { battle.opponentStages = ["attack": -6] }
            battle.localRandomState = 1
            var steps: [LocalBattleStep] = []
            LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
            #expect(try announcement(45, steps: steps).playsMoveAnimation == !capped)
            #expect(steps.contains { $0.statChange != nil } == !capped)
        }
    }

    @Test func helperFailureAndSuccessAreTypedWithoutInspectingTheirMessages() throws {
        for target in ["Bulbasaur", "Snorlax"] {
            var player = try pokemon("Bulbasaur", move: 73)
            var battle = BattleState(wild: try pokemon(target, move: 150), log: "")
            battle.localRandomState = 1
            var steps: [LocalBattleStep] = []
            LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
            #expect(try announcement(73, steps: steps).playsMoveAnimation == (target == "Snorlax"))
        }
        var player = try pokemon("Meowth", move: 270)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
        battle.localRandomState = 1
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(try !announcement(270, steps: steps).playsMoveAnimation)
    }

    @Test func selfDestructStillAnimatesWhenProtectedOrImmuneButDampCancelsIt() throws {
        for (target, move, damp) in [("Snorlax", 182, false), ("Gastly", 150, false), ("Snorlax", 150, true)] {
            var player = try pokemon("Snorlax", move: 153)
            var opponent = try pokemon(target, move: move)
            if damp {
                let ability = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == "damp" })
                opponent.ability = .init(catalogVersion: "local-abilities-v1", dexNumber: 60, slot: 1, abilityId: ability.id, identifier: ability.identifier, displayName: ability.displayName, supported: true)
            }
            var battle = BattleState(wild: opponent, log: "")
            battle.localRandomState = 1
            var steps: [LocalBattleStep] = []
            LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
            #expect(try announcement(153, steps: steps).playsMoveAnimation == !damp)
            #expect((player.hp == 0) == !damp)
        }
    }

    @Test func sleepTalkCallerAndCalledFailureHaveIndependentAnimationFlagsAndPP() throws {
        var player = try pokemon("Snorlax", move: 214)
        player.moves.append(try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 45 }))
        player.status = .sleep
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
        battle.playerConditions = ["sleep": 3]; battle.opponentStages = ["attack": -6]
        battle.localRandomState = 1
        let pp = player.moves.map(\.pp)
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(try announcement(214, steps: steps).playsMoveAnimation)
        #expect(try !announcement(45, steps: steps).playsMoveAnimation)
        #expect(player.moves[0].pp == pp[0] - 1)
        #expect(player.moves[1].pp == pp[1])
        player.status = nil
        steps = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(try !announcement(214, steps: steps).playsMoveAnimation)
        #expect(!steps.contains { $0.move?.moveId == 45 })
    }

    @Test func recoveryWeatherSplashAndChargingHaveExplicitValidatedOutcomes() throws {
        for injured in [false, true] {
            var player = try pokemon("Alakazam", move: 105)
            if injured { player.hp -= 10 }
            var battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
            battle.localRandomState = 1
            var steps: [LocalBattleStep] = []
            LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
            #expect(try announcement(105, steps: steps).playsMoveAnimation == injured)
        }
        var player = try pokemon("Snorlax", move: 240)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
        battle.weather = .init(kind: "rain", remainingTurns: 5); battle.localRandomState = 1
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(try !announcement(240, steps: steps).playsMoveAnimation)
        player = try pokemon("Snorlax", move: 150)
        steps = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(try announcement(150, steps: steps).playsMoveAnimation)
        player = try pokemon("Snorlax", move: 130)
        steps = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(try announcement(130, steps: steps).playsMoveAnimation)
    }
}
