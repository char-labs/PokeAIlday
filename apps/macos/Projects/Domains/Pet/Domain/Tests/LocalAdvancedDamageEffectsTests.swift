import Foundation
import Testing
@testable import PetDomain

struct LocalAdvancedDamageEffectsTests {
    private func pokemon(_ species: String = "Bulbasaur", move id: Int, level: Int = 30) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id })]
        return pet
    }
    private func power(_ id: Int, target: String = "Bulbasaur", own: [String: Int] = [:], other: [String: Int] = [:], ownSpeed: Int = 100, targetSpeed: Int = 100, item: String? = nil) throws -> Int {
        var user = try pokemon(move: id), random = LocalBattleRandom(state: 1), logs: [String] = []
        user.heldItem = item
        return LocalAdvancedDamageEffects.power(move: user.moves[0], user: user, target: try pokemon(target, move: 150), own: own, other: other, ownSpeed: ownSpeed, targetSpeed: targetSpeed, random: &random, logs: &logs)
    }

    @Test func originalWeightGyroAndConditionalPowerBoundaries() throws {
        #expect(try power(67) == 20)
        #expect(try power(67, target: "Charizard") == 80)
        #expect(try power(67, target: "Snorlax") == 120)
        #expect(try power(360, ownSpeed: 100, targetSpeed: 1) == 1)
        #expect(try power(360, ownSpeed: 1, targetSpeed: 100) == 150)
        #expect(try power(372) == 50)
        #expect(try power(372, other: ["damage-this-turn": 1]) == 100)
        #expect(try power(228) == 40)
        #expect(try power(228, other: ["switching-out": 1]) == 80)
    }

    @Test func originalBerryAndFlingDataAreNotGenericDamageFallbacks() throws {
        #expect(try power(363, item: "oran-berry") == 60)
        #expect(try power(374, item: "iron-ball") == 130)
        #expect(try power(374, item: "flame-orb") == 30)
        #expect(try power(374, item: "poke-ball") == 0)
        #expect(LocalAdvancedDamageEffects.item("oran-berry")?.naturalGiftType == "poison")
        let item = try #require(LocalAdvancedDamageEffects.item("oran-berry"))
        #expect(LocalAdvancedDamageEffects.itemIdentifier(item.id) == "oran-berry")
        for identifier in ["silver-powder", "never-melt-ice", "deep-sea-tooth", "thunder-stone", "paralyze-heal", "stick", "x-sp-atk"] {
            let original = try #require(LocalAdvancedDamageEffects.item(identifier))
            #expect(LocalAdvancedDamageEffects.itemIdentifier(original.id) == identifier)
        }
    }

    @Test func counterAndMirrorCoatReturnTwiceTheActualCategoryDamage() throws {
        for (attack, retaliation) in [(33, 68), (55, 243)] {
            var player = try pokemon("Squirtle", move: attack)
            var battle = BattleState(wild: try pokemon("Snorlax", move: retaliation), log: "")
            battle.localRandomState = 1
            let ownHP = player.hp, targetHP = battle.wild.hp
            LocalCombat.turn(player: &player, battle: &battle, slot: 0)
            let dealt = targetHP - battle.wild.hp
            #expect(dealt > 0)
            #expect(ownHP - player.hp == dealt * 2)
        }
        var player = try pokemon(move: 150)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 68), log: "")
        battle.localRandomState = 1
        let hp = player.hp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(player.hp == hp)
        #expect(battle.log.contains("그러나 실패했다!"))
    }

    @Test func fakeOutFailsAfterFirstActiveTurnAndFlinchesOnlyOnFirst() throws {
        var player = try pokemon("Meowth", move: 252)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
        battle.localRandomState = 1
        let pp = battle.wild.moves[0].pp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.moves[0].pp == pp)
        let hp = battle.wild.hp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.hp == hp)
        #expect(battle.log.contains("그러나 실패했다!"))
    }

    @Test func lastResortAndSuckerPunchCheckActualMoveHistoryAndPlannedAction() throws {
        var user = try pokemon(move: 387)
        user.moves.append(try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 33 }))
        #expect(LocalAdvancedDamageEffects.failure(move: user.moves[0], user: user, own: [:], other: [:]))
        #expect(!LocalAdvancedDamageEffects.failure(move: user.moves[0], user: user, own: ["used-move-33": 1], other: [:]))
        let sucker = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 389 })
        #expect(LocalAdvancedDamageEffects.failure(move: sucker, user: user, own: [:], other: ["planned-damaging": 0]))
        #expect(LocalAdvancedDamageEffects.failure(move: sucker, user: user, own: [:], other: ["planned-damaging": 1, "acted": 1]))
        #expect(!LocalAdvancedDamageEffects.failure(move: sucker, user: user, own: [:], other: ["planned-damaging": 1]))
    }

    @Test func snoreWorksOnlyWhileAsleepWithoutWakingItsUser() throws {
        var player = try pokemon("Snorlax", move: 173)
        player.status = .sleep
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
        battle.localRandomState = 1; battle.playerConditions = ["sleep": 3]
        let hp = battle.wild.hp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(player.status == .sleep)
        #expect(battle.wild.hp < hp)
        player.status = nil
        let before = battle.wild.hp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.hp == before)
    }

    @Test func rolloutAndFuryCutterEscalateAndResetAtOriginalLimits() throws {
        let rollout = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 205 })
        let fury = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 210 })
        let user = try pokemon(move: 205)
        var random = LocalBattleRandom(state: 1), own: [String: Int] = [:], logs: [String] = []
        for expected in [30, 60, 120, 240, 480] {
            LocalAdvancedDamageEffects.begin(move: rollout, slot: 0, own: &own, random: &random)
            #expect(try power(205, own: own) == expected)
            LocalAdvancedDamageEffects.finish(move: rollout, successful: true, user: user, own: &own, random: &random, logs: &logs)
        }
        #expect(own["locked-slot"] == nil)
        #expect(try power(205, own: ["rollout-count": 1, "defense-curl": 1]) == 60)
        for expected in [10, 20, 40, 80, 160, 160] {
            LocalAdvancedDamageEffects.begin(move: fury, slot: 0, own: &own, random: &random)
            #expect(try power(210, own: own) == expected)
            LocalAdvancedDamageEffects.finish(move: fury, successful: true, user: user, own: &own, random: &random, logs: &logs)
        }
        LocalAdvancedDamageEffects.finish(move: fury, successful: false, user: user, own: &own, random: &random, logs: &logs)
        #expect(own["fury-cutter-chain"] == nil)
    }

    @Test(arguments: [37, 200]) func rampageLocksMoveAndPPThenConfusesAtCompletion(moveID: Int) throws {
        var player = try pokemon("Dragonite", move: moveID, level: 20)
        player.moves.append(try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 }))
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150, level: 100), log: "")
        battle.localRandomState = 1
        let pp = player.moves[0].pp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.playerConditions?["locked-move"] == moveID)
        for _ in 0..<2 where battle.playerConditions?["locked-move"] != nil {
            LocalCombat.turn(player: &player, battle: &battle, slot: 1)
            #expect(battle.playerConditions?["last-used-move"] == moveID)
            #expect(player.moves[1].pp == player.moves[1].maxPP)
        }
        #expect(player.moves[0].pp == pp - 1)
        #expect(battle.playerConditions?["locked-move"] == nil)
        #expect(battle.playerConditions?["confusion"] != nil)
    }

    @Test func futureSightIsDelayedAndTypelessAndSurvivesSerialization() throws {
        var player = try pokemon("Alakazam", move: 248)
        let noGuard = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == "no-guard" })
        player.ability = .init(catalogVersion: "local-abilities-v1", dexNumber: 65, slot: 1, abilityId: noGuard.id, identifier: noGuard.identifier, displayName: noGuard.displayName, supported: true)
        var target = try pokemon("Snorlax", move: 150)
        target.battleTypes = ["dark"]
        var battle = BattleState(wild: target, log: "")
        battle.localRandomState = 1
        let hp = battle.wild.hp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.hp == hp)
        #expect(battle.opponentConditions?["future-turns"] == 2)
        battle = try JSONDecoder().decode(BattleState.self, from: JSONEncoder().encode(battle))
        player.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 })]
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.hp == hp)
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.hp < hp)
        #expect(battle.log.contains("미래예지의 공격을 받았다!"))
        #expect(battle.opponentConditions?["future-turns"] == nil)
    }

    @Test func naturalGiftAndFlingConsumeRealHeldItemsAndApplyEffects() throws {
        for (id, item) in [(363, "oran-berry"), (374, "flame-orb")] {
            var player = try pokemon("Snorlax", move: id)
            player.heldItem = item
            var battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
            battle.localRandomState = 1
            LocalCombat.turn(player: &player, battle: &battle, slot: 0)
            #expect(player.heldItem == nil)
            #expect(battle.playerConditions?["recycle-item"] == LocalAdvancedDamageEffects.item(item)?.id)
            if id == 374 { #expect(battle.wild.status == .burn) }
        }
    }

    @Test func pluckAndBugBiteEatBerryAndPayDayBanksOriginalLevelTimesFive() throws {
        for id in [365, 450] {
            var player = try pokemon("Pidgey", move: id)
            player.hp -= 15
            let hp = player.hp
            var target = try pokemon("Snorlax", move: 150)
            target.heldItem = "oran-berry"
            var battle = BattleState(wild: target, log: "")
            battle.localRandomState = 1
            LocalCombat.turn(player: &player, battle: &battle, slot: 0)
            #expect(battle.wild.heldItem == nil)
            #expect(player.hp == hp + 10)
        }
        var klutz = try pokemon("Pidgey", move: 365)
        klutz.ability = .init(catalogVersion: "local-abilities-v1", dexNumber: 16, slot: 1, abilityId: 103, identifier: "klutz", displayName: "서투름", supported: true)
        klutz.hp -= 15
        let klutzHP = klutz.hp
        var berryHolder = try pokemon("Snorlax", move: 150)
        berryHolder.heldItem = "oran-berry"
        var klutzBattle = BattleState(wild: berryHolder, log: "")
        klutzBattle.localRandomState = 1
        LocalCombat.turn(player: &klutz, battle: &klutzBattle, slot: 0)
        #expect(klutzBattle.wild.heldItem == nil)
        #expect(klutz.hp == klutzHP)
        var player = try pokemon("Meowth", move: 6)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
        battle.localRandomState = 1
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(LocalAdvancedDamageEffects.payDayMoney(battle) == 150)
    }

    @Test func pursuitInterceptionHitsOutgoingAndDoesNotRepeatAction() throws {
        var outgoing = try pokemon("Snorlax", move: 150)
        var incoming = try pokemon("Snorlax", move: 150)
        let previousTurn = "꼬렛의 전광석화!\n구구의 전광석화!"
        var battle = BattleState(wild: try pokemon("Rattata", move: 228), log: previousTurn)
        battle.localRandomState = 1
        let hp = outgoing.hp, pp = battle.wild.moves[0].pp
        var steps: [LocalBattleStep] = []
        #expect(LocalCombat.pursuitBeforeSwitch(player: &outgoing, battle: &battle) { steps.append($0) })
        #expect(!steps.contains { $0.message == previousTurn })
        #expect(steps.compactMap { $0.move?.moveId } == [228])
        #expect(outgoing.hp < hp)
        #expect(battle.wild.moves[0].pp == pp - 1)
        let incomingHP = incoming.hp
        battle.playerConditions = LocalMoveEffects.afterSwitch(battle.playerConditions)
        LocalCombat.finishSwitchTurn(player: &incoming, battle: &battle)
        #expect(incoming.hp == incomingHP)
        #expect(battle.wild.moves[0].pp == pp - 1)
    }

    @Test func brickBreakRemovesBothScreensAndFeintBreaksProtect() throws {
        var player = try pokemon("Machamp", move: 280)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
        battle.localRandomState = 1; battle.opponentConditions = ["light-screen": 5, "reflect": 5]
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.opponentConditions?["light-screen"] == nil)
        #expect(battle.opponentConditions?["reflect"] == nil)
        player = try pokemon("Pikachu", move: 364)
        battle = BattleState(wild: try pokemon("Snorlax", move: 182), log: "")
        battle.localRandomState = 1
        let hp = battle.wild.hp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.hp < hp)
        #expect(battle.opponentConditions?["protect"] == nil)
    }

    @Test func jumpKicksCrashOnMissAndRespectMagicGuard() throws {
        for move in [26, 136] {
            var observedMiss = false
            for seed in UInt64(1)...40 {
                var player = try pokemon("Hitmonlee", move: move)
                var battle = BattleState(wild: try pokemon("Snorlax", move: 150), log: "")
                battle.localRandomState = seed; battle.playerStages = ["accuracy": -6]; battle.opponentStages = ["evasion": 6]
                let hp = player.hp
                LocalCombat.turn(player: &player, battle: &battle, slot: 0)
                if battle.log.contains("빗나간 공격의 반동") { observedMiss = true; #expect(player.hp < hp) }
            }
            #expect(observedMiss)
        }
        var player = try pokemon("Hitmonlee", move: 136)
        let ability = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == "magic-guard" })
        player.ability = .init(catalogVersion: "local-abilities-v1", dexNumber: 106, slot: 1, abilityId: ability.id, identifier: ability.identifier, displayName: ability.displayName, supported: true)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 182), log: "")
        battle.localRandomState = 1
        let hp = player.hp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(player.hp == hp)
        #expect(battle.log.contains("몸을 지켰다!"))
    }

    @Test func twisterAndWhirlpoolDoubleAgainstTheirSemiInvulnerableTargets() throws {
        for (id, charge) in [(239, 340), (250, 291)] {
            var losses: [Int] = []
            for charging in [false, true] {
                var player = try pokemon("Dragonite", move: id, level: 60)
                let ability = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == "no-guard" })
                player.ability = .init(catalogVersion: "local-abilities-v1", dexNumber: 149, slot: 1, abilityId: ability.id, identifier: ability.identifier, displayName: ability.displayName, supported: true)
                var battle = BattleState(wild: try pokemon("Snorlax", move: 150, level: 100), log: "")
                battle.localRandomState = 1
                if charging { battle.opponentConditions = ["charging-move": charge] }
                let hp = battle.wild.hp
                LocalCombat.turn(player: &player, battle: &battle, slot: 0)
                losses.append(hp - battle.wild.hp)
            }
            #expect(losses[1] > losses[0])
        }
    }

    @Test func rageRaisesAttackOnDamageAndUproarWakesSleepingOpponent() throws {
        var player = try pokemon("Dragonite", move: 99, level: 60)
        var battle = BattleState(wild: try pokemon("Snorlax", move: 33, level: 50), log: "")
        battle.localRandomState = 1
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.playerStages?["attack"] == 1)
        player = try pokemon("Dragonite", move: 253, level: 60)
        var target = try pokemon("Snorlax", move: 150, level: 100)
        target.status = .sleep
        battle = BattleState(wild: target, log: "")
        battle.localRandomState = 1; battle.opponentConditions = ["sleep": 3]
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.wild.status == nil)
        #expect(battle.playerConditions?["locked-move"] == 253)
    }

    @Test func futureSightUsesArrivalAccuracyAndOriginalMoveReceiptAndSubstitute() throws {
        var observedHit = false, observedMiss = false
        for seed in UInt64(1)...30 {
            var player = try pokemon("Alakazam", move: 150)
            var target = try pokemon("Snorlax", move: 150)
            var own: [String: Int] = [:], other = ["future-turns": 1, "future-damage": 25]
            var random = LocalBattleRandom(state: seed), logs: [String] = [], steps: [LocalBattleStep] = []
            let hp = target.hp
            LocalAdvancedDamageEffects.delayedDamage(player: &player, opponent: &target, playerConditions: &own, opponentConditions: &other, playerStages: ["accuracy": -6], opponentStages: ["evasion": 6], weather: nil, random: &random, gymID: nil, logs: &logs) { steps.append($0) }
            if target.hp == hp {
                observedMiss = true
                #expect(steps.first?.move == nil)
            } else {
                observedHit = true
                #expect(target.hp == hp - 25)
                #expect(steps.first?.move?.moveId == 248)
                #expect(steps.first?.playerActs == true)
            }
            #expect(other["future-turns"] == nil)
        }
        #expect(observedHit && observedMiss)
        var player = try pokemon("Alakazam", move: 150), target = try pokemon("Snorlax", move: 150)
        var own: [String: Int] = [:], other = ["future-turns": 1, "future-damage": 25, "substitute-hp": 10]
        var random = LocalBattleRandom(state: 1), logs: [String] = []
        let hp = target.hp
        LocalAdvancedDamageEffects.delayedDamage(player: &player, opponent: &target, playerConditions: &own, opponentConditions: &other, playerStages: ["accuracy": 6], opponentStages: [:], weather: nil, random: &random, gymID: nil, logs: &logs) { _ in }
        #expect(target.hp == hp)
        #expect(other["substitute-hp"] == nil)
    }

    @Test func magnitudeUsesEveryOriginalProbabilityBoundary() {
        for (roll, level, power) in [(0,4,10),(4,4,10),(5,5,30),(14,5,30),(15,6,50),(34,6,50),(35,7,70),(64,7,70),(65,8,90),(84,8,90),(85,9,110),(94,9,110),(95,10,150),(99,10,150)] {
            let result = LocalAdvancedDamageEffects.magnitude(roll)
            #expect(result.level == level)
            #expect(result.power == power)
        }
    }
}
