import PetDomain
import Testing
@testable import PetPresentation

struct LocalBattleFightPolicyTests {
    @Test func fightUsesStruggleWhenNoMoveIsAvailable() {
        var player = GamePokemon(species: "Dragonite", level: 50)
        let battle = BattleState(wild: GamePokemon(species: "Snorlax", level: 50), log: "")
        player.moves = []
        #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == .move(slot: -1))
        player.moves = [.init(name: "Splash", power: 0, pp: 0, maxPP: 40, moveId: 150, damageClass: "status")]
        #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == .move(slot: -1))
        player.moves[0].pp = 1
        #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == nil)
        var taunted = battle
        taunted.playerConditions = ["taunt": 2]
        #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: taunted) == .move(slot: -1))
    }

    @Test(arguments: [37, 80, 200]) func activeRampageContinuesEvenWithZeroPP(moveID: Int) {
        var player = GamePokemon(species: "Dragonite", level: 50)
        player.moves = [.init(name: "Splash", power: 0, pp: 40, maxPP: 40, moveId: 150),
                        .init(name: "Rampage", power: 90, pp: 0, maxPP: 10, moveId: moveID)]
        var battle = BattleState(wild: GamePokemon(species: "Snorlax", level: 100), log: "")
        battle.playerConditions = ["rampage-turns": 1, "locked-slot": 1, "locked-move": moveID]
        #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == .move(slot: 1))
        battle.playerConditions?["rampage-turns"] = 0
        #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == nil)
    }
    @Test func staleLocksFaintsAndForcedReplacementReturnToNormalSelection() {
        var player = GamePokemon(species: "Dragonite", level: 50)
        player.moves = [.init(name: "Outrage", power: 120, pp: 1, maxPP: 10, moveId: 200)]
        var battle = BattleState(wild: GamePokemon(species: "Snorlax", level: 100), log: "")
        for conditions in [["locked-slot": 0, "locked-move": 200],
                           ["rampage-turns": 1, "locked-slot": -1, "locked-move": 200],
                           ["rampage-turns": 1, "locked-slot": 0, "locked-move": 37]] {
            battle.playerConditions = conditions
            #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == nil)
        }
        battle.playerConditions = ["rampage-turns": 1, "locked-slot": 0, "locked-move": 200]
        battle.pendingPlayerSwitch = "faint"
        #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == nil)
        battle.pendingPlayerSwitch = nil; battle.wild.hp = 0
        #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == nil)
        battle.wild.hp = 100; player.hp = 0
        #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == nil)
        #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: nil) == nil)
    }
    @Test func otherForcedActionsBypassSelectionAndValidateStoredSlots() {
        var player = GamePokemon(species: "Charizard", level: 30)
        player.moves = [.init(name: "Dig", power: 80, pp: 0, maxPP: 10, moveId: 91)]
        var battle = BattleState(wild: GamePokemon(species: "Snorlax", level: 100), log: "")
        battle.playerConditions = ["charging-slot": 1, "charging-move": 91]
        #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == .move(slot: 0))
        for conditions in [["charging-slot": 0, "charging-move": 91], ["charging-slot": 1, "charging-move": 76], ["charging-slot": 2, "charging-move": 91]] {
            battle.playerConditions = conditions
            #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == .move(slot: -1))
        }
        for (key, id) in [("rollout-count", 205), ("uproar-turns", 253)] {
            player.moves = [.init(name: "Continuation", power: 30, pp: 0, maxPP: 10, moveId: id)]
            battle.playerConditions = [key: 1, "locked-slot": 0, "locked-move": id]
            #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == .move(slot: 0))
        }
        battle.playerConditions = ["recharge": 1]
        #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == .recharge)
        battle.playerConditions = ["recharge": 0]
        #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == .move(slot: -1))
    }

    /// Battler_CanSelectAction (overlay_12_0224E4FC.c): recharge, rampage, Uproar and LOCKED_INTO_MOVE (Rollout, a
    /// two-turn charge) skip the command menu; Struggle is not a lock and still waits for FIGHT.
    @Test func onlyMoveLocksSkipTheCommandMenu() {
        var player = GamePokemon(species: "Charizard", level: 30)
        player.moves = [.init(name: "Dig", power: 80, pp: 10, maxPP: 10, moveId: 91)]
        var battle = BattleState(wild: GamePokemon(species: "Snorlax", level: 100), log: "")
        #expect(!LocalBattleFightPolicy.skipsCommandMenu(player: player, battle: battle))
        for conditions in [["charging-slot": 1, "charging-move": 91], ["recharge": 1],
                           ["rollout-count": 1, "locked-slot": 0, "locked-move": 91]] {
            battle.playerConditions = conditions
            #expect(LocalBattleFightPolicy.skipsCommandMenu(player: player, battle: battle))
        }
        player.hp = 0
        #expect(!LocalBattleFightPolicy.skipsCommandMenu(player: player, battle: battle))
        player.hp = 50; player.moves[0].pp = 0; battle.playerConditions = [:]
        #expect(LocalBattleFightPolicy.forcedAction(player: player, battle: battle) == .move(slot: -1))
        #expect(!LocalBattleFightPolicy.skipsCommandMenu(player: player, battle: battle))
    }
}
