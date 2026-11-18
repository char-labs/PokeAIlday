import Foundation
import Testing
@testable import PetDomain

struct LocalMultiHitPlaybackTests {
    private func pokemon(_ species: String, _ move: Int, level: Int = 42) throws -> GamePokemon {
        var value = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        value.refreshLocalStats(random: &random)
        value.ability = nil
        value.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return value
    }

    @Test func doubleKickRecordsTwoContinuousHitsWithOnePPAndOneAnnouncement() throws {
        var player = try pokemon("Charizard", 24)
        var battle = BattleState(wild: try pokemon("Venusaur", 150, level: 100), log: "")
        battle.localRandomState = 777
        let pp = player.moves[0].pp, hp = battle.wild.hp
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        let announced = steps.filter { $0.playerActs && $0.move?.moveId == 24 }
        #expect(announced.count == 1)
        let hits = try #require(announced.first).hitSteps
        #expect(hits.count == 2)
        #expect(hits.first?.initialOpponentHP == hp)
        #expect(hits.last?.opponent.hp == battle.wild.hp)
        for (previous, next) in zip(hits, hits.dropFirst()) { #expect(previous.opponent.hp == next.initialOpponentHP) }
        #expect(hits.allSatisfy { $0.hitSteps.isEmpty && $0.opponent.hp < ($0.initialOpponentHP ?? 0) })
        #expect(player.moves[0].pp == pp - 1)
    }

    /// HGSS: the effectiveness line once after the last hit, then "Hit N time(s)!" with the hits made.
    @Test func everyMultiHitMoveReportsItsHitCountOnceAfterTheLastHit() throws {
        let ids = Set(LocalBattleCatalog.battle.moves.filter { $0.handler == "double" || $0.handler == "multi" }.map(\.id))
        let moves = LocalMoveCatalog.data.moves.filter { ids.contains($0.moveId ?? -1) }
        #expect(moves.count == 15)
        for move in moves {
            for seed in [UInt64(3), 777, 4242] {
                var player = try pokemon("Charizard", try #require(move.moveId))
                var battle = BattleState(wild: try pokemon("Snorlax", 150, level: 100), log: "")
                battle.localRandomState = seed
                var steps: [LocalBattleStep] = []
                LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
                let index = try #require(steps.firstIndex { $0.playerActs && $0.move?.moveId == move.moveId })
                let hits = steps[index].hitSteps.count
                let own = steps[index...].dropFirst().prefix { $0.move == nil }.map(\.message)
                let counted = own.filter { $0.hasSuffix("번 맞았다!") }
                if hits == 0 { #expect(counted.isEmpty); continue }
                #expect(counted == ["\(hits)번 맞았다!"], "\(move.name) seed \(seed): \(own)")
                let effect = own.filter { $0 == "효과가 굉장했다!" || $0 == "효과가 별로인 듯하다…" }
                #expect(effect.count <= 1, "\(move.name): \(own)")
                if let line = effect.first {
                    #expect(own.firstIndex(of: line)! + 1 == own.firstIndex(of: counted[0])!)
                }
            }
        }
    }

    @Test func multiHitFamiliesAreRecognisedByHandlerOrOriginalEffect() {
        #expect(LocalMultiHit(handler: "double", effectId: 45) == .twice)
        #expect(LocalMultiHit(handler: "double", effectId: 78) == .twice)
        #expect(LocalMultiHit(handler: "multi", effectId: 30) == .twoToFive)
        // Not in the local catalog today: Arm Thrust, Triple Kick, Beat Up.
        #expect(LocalMultiHit(handler: "damage", effectId: 30) == .twoToFive)
        #expect(LocalMultiHit(handler: "damage", effectId: 105) == .tripleKick)
        #expect(LocalMultiHit(handler: "damage", effectId: 155) == .beatUp)
        #expect(LocalMultiHit(handler: "damage", effectId: 1) == nil)
        #expect(LocalMultiHit(handler: "struggle", effectId: nil) == nil)
    }

    /// HGSS: a critical hit ignores the attacker's lowered attack rank and the target's raised defence
    /// rank, but keeps a raised attack rank and a lowered defence rank.
    @Test func criticalHitsIgnoreUnfavourableRanks() throws {
        func damage(seed: UInt64, own: [String: Int], other: [String: Int]) throws -> (Int, Bool) {
            var player = try pokemon("Charizard", 33)
            var battle = BattleState(wild: try pokemon("Snorlax", 150, level: 100), log: "")
            battle.localRandomState = seed
            battle.playerStages = own; battle.opponentStages = other
            let hp = battle.wild.hp
            var steps: [LocalBattleStep] = []
            LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
            return (hp - battle.wild.hp, steps.contains { $0.message.contains("급소에 맞았다!") })
        }
        var critical: UInt64?, normal: UInt64?
        for seed in UInt64(1)...400 where critical == nil || normal == nil {
            let (dealt, crit) = try damage(seed: seed, own: [:], other: [:])
            guard dealt > 0 else { continue }
            if crit { critical = critical ?? seed } else { normal = normal ?? seed }
        }
        let crit = try #require(critical), plain = try #require(normal)
        let base = try damage(seed: crit, own: [:], other: [:]).0
        let lowered = try damage(seed: crit, own: ["attack": -6], other: [:]), raised = try damage(seed: crit, own: [:], other: ["defense": 6])
        #expect(lowered.0 == base, "base \(base) lowered \(lowered) raised \(raised) seed \(crit)")
        #expect(try damage(seed: crit, own: [:], other: ["defense": 6]).0 == base)
        #expect(try damage(seed: crit, own: ["attack": 2], other: [:]).0 > base)
        #expect(try damage(seed: crit, own: [:], other: ["defense": -2]).0 > base)
        let ordinary = try damage(seed: plain, own: [:], other: [:]).0
        #expect(try damage(seed: plain, own: ["attack": -6], other: [:]).0 < ordinary)
        #expect(try damage(seed: plain, own: [:], other: ["defense": 6]).0 < ordinary)
    }

    /// HGSS `TryCriticalHit`: Scope Lens, Razor Claw and Super Luck add one stage, Lucky Punch on Chansey
    /// and Stick on Farfetch'd add two, on top of the move and Focus Energy, capped at four.
    @Test func criticalStageCountsHeldItemsAndSuperLuckLikeHGSS() throws {
        func stage(_ species: String, item: String? = nil, ability: String? = nil, conditions: [String: Int] = [:], moveStage: Int = 0) throws -> Int {
            var user = try pokemon(species, 33)
            user.heldItem = item
            if let ability {
                user.ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: user.serverStats!.dexNumber,
                    slot: 1, abilityId: 0, identifier: ability, displayName: ability, supported: true)
            }
            return LocalAdvancedDamageEffects.criticalStage(moveStage: moveStage, user: user, conditions: conditions)
        }
        #expect(try stage("Charizard") == 0)
        #expect(try stage("Charizard", moveStage: 1) == 1)
        #expect(try stage("Charizard", item: "scope-lens") == 1)
        #expect(try stage("Charizard", item: "razor-claw") == 1)
        #expect(try stage("Charizard", ability: "super-luck") == 1)
        #expect(try stage("Chansey", item: "lucky-punch") == 2)
        #expect(try stage("Charizard", item: "lucky-punch") == 0)
        #expect(try stage("Farfetch'd", item: "stick") == 2)
        #expect(try stage("Chansey", item: "stick") == 0)
        #expect(try stage("Charizard", item: "scope-lens", conditions: ["focus-energy": 2]) == 3)
        #expect(try stage("Chansey", item: "lucky-punch", conditions: ["focus-energy": 2], moveStage: 1) == 4)
        #expect(try stage("Charizard", item: "scope-lens", ability: "klutz") == 0)
        #expect(try stage("Charizard", item: "scope-lens", conditions: ["embargo": 3]) == 0)
    }

    @Test func aHeldLuckyPunchMakesChanseyLandMoreCriticalHits() throws {
        func criticalHits(item: String?) throws -> Int {
            try (UInt64(1)...300).filter { seed in
                var player = try pokemon("Chansey", 33)
                player.heldItem = item
                var battle = BattleState(wild: try pokemon("Snorlax", 150, level: 100), log: "")
                battle.localRandomState = seed
                var steps: [LocalBattleStep] = []
                LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
                return steps.contains { $0.message.contains("급소에 맞았다!") }
            }.count
        }
        let plain = try criticalHits(item: nil), lucky = try criticalHits(item: "lucky-punch")
        #expect(plain > 0)
        #expect(lucky > plain * 2, "plain \(plain) lucky \(lucky)")
    }

    @Test func aKnockoutMidSequenceReportsOnlyTheHitsMade() throws {
        var player = try pokemon("Cloyster", 331)
        player.ability = try ability("skill-link", pokemon: player)
        var target = try pokemon("Snorlax", 150, level: 100)
        target.hp = 1
        var battle = BattleState(wild: target, log: "")
        battle.localRandomState = 777
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(steps.map(\.message).contains("1번 맞았다!"))
    }

    private func ability(_ name: String, pokemon: GamePokemon) throws -> GameAbility {
        let entry = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == name })
        return GameAbility(catalogVersion: "local-abilities-v1", dexNumber: pokemon.serverStats!.dexNumber,
            slot: 1, abilityId: entry.id, identifier: name, displayName: entry.displayName, supported: true)
    }

    @Test func skillLinkRecordsFiveHitsAndStopsAfterAKnockout() throws {
        for fragile in [false, true] {
            var player = try pokemon("Cloyster", 331)
            player.ability = try ability("skill-link", pokemon: player)
            var target = try pokemon("Snorlax", 150, level: 100)
            if fragile { target.hp = 1 }
            var battle = BattleState(wild: target, log: "")
            battle.localRandomState = 777
            let pp = player.moves[0].pp
            var steps: [LocalBattleStep] = []
            LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
            let hits = try #require(steps.first { $0.playerActs && $0.move?.moveId == 331 }).hitSteps
            #expect(hits.count == (fragile ? 1 : 5))
            #expect(player.moves[0].pp == pp - 1)
            if fragile { #expect(hits.last?.opponent.hp == 0) }
            for (previous, next) in zip(hits, hits.dropFirst()) { #expect(previous.opponent.hp == next.initialOpponentHP) }
        }
    }

    @Test func substituteBreakOnlyAbsorbsTheBreakingHit() throws {
        var player = try pokemon("Charizard", 24)
        var target = try pokemon("Venusaur", 150, level: 100)
        target.battleSubstitute = true
        var battle = BattleState(wild: target, log: "")
        battle.opponentConditions = ["substitute-hp": 1]
        battle.localRandomState = 777
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        let hits = try #require(steps.first { $0.playerActs && $0.move?.moveId == 24 }).hitSteps
        #expect(hits.count == 2)
        let first = try #require(hits.first), last = try #require(hits.last)
        #expect(first.initialOpponentSubstitute == true && first.opponent.battleSubstitute != true)
        #expect(first.opponent.hp == target.hp)
        #expect(last.initialOpponentSubstitute == false && last.opponent.hp < target.hp)
        #expect(battle.opponentConditions?["substitute-hp"] == nil)
    }

    @Test func opponentHitsUsePlayerHPAndMissesAndImmunityHaveNoHits() throws {
        var player = try pokemon("Snorlax", 150, level: 100)
        var battle = BattleState(wild: try pokemon("Charizard", 24), log: "")
        battle.localRandomState = 777
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        let hits = try #require(steps.first { !$0.playerActs && $0.move?.moveId == 24 }).hitSteps
        #expect(hits.count == 2 && hits.allSatisfy { !$0.playerActs && $0.player.hp < ($0.initialPlayerHP ?? 0) })
        #expect(hits.last?.player.hp == player.hp)
        for immune in [false, true] {
            var attacker = try pokemon("Charizard", 24)
            var failed = BattleState(wild: try pokemon(immune ? "Gastly" : "Venusaur", 150, level: 100), log: "")
            failed.localRandomState = 777
            if !immune { failed.playerStages = ["accuracy": -6]; failed.opponentStages = ["evasion": 6] }
            let hp = failed.wild.hp, pp = attacker.moves[0].pp
            var failedSteps: [LocalBattleStep] = []
            LocalCombat.turn(player: &attacker, battle: &failed, slot: 0) { failedSteps.append($0) }
            let attempted = try #require(failedSteps.first { $0.playerActs && $0.move?.moveId == 24 })
            #expect(attempted.hitSteps.isEmpty && !attempted.playsMoveAnimation)
            #expect(failed.wild.hp == hp && attacker.moves[0].pp == pp - 1)
        }
    }

    @Test func variableHitCountAndDamageAreResolvedBeforeRendering() throws {
        var counts = Set<Int>()
        var variedDamage = false
        for seed in 1...24 {
            var player = try pokemon("Charizard", 331)
            var battle = BattleState(wild: try pokemon("Snorlax", 150, level: 100), log: "")
            battle.localRandomState = UInt64(seed)
            var steps: [LocalBattleStep] = []
            LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
            let hits = try #require(steps.first { $0.playerActs && $0.move?.moveId == 331 }).hitSteps
            #expect((2...5).contains(hits.count))
            counts.insert(hits.count)
            let damages = hits.map { ($0.initialOpponentHP ?? 0) - $0.opponent.hp }
            if Set(damages).count > 1 { variedDamage = true }
            #expect(hits.last?.opponent.hp == battle.wild.hp)
        }
        #expect(counts.count > 1 && variedDamage)
    }

    @Test func simultaneousKnockoutStopsTheRemainingHits() throws {
        var player = try pokemon("Charizard", 24)
        var target = try pokemon("Snorlax", 150, level: 100); target.hp = 1
        var battle = BattleState(wild: target, log: "")
        battle.playerStages = ["speed": 6]
        battle.opponentStages = ["speed": -6]
        battle.opponentConditions = ["destiny-bond": 1]
        battle.localRandomState = 777
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        let hits = try #require(steps.first { $0.playerActs && $0.move?.moveId == 24 }).hitSteps
        #expect(hits.count == 1 && player.hp == 0 && battle.wild.hp == 0)
    }

    @Test func contactStatusIsResolvedBetweenHits() throws {
        var observedBurn = false
        for seed in 1...32 {
            var player = try pokemon("Machop", 24)
            var target = try pokemon("Magmar", 150, level: 100)
            target.ability = try ability("flame-body", pokemon: target)
            var battle = BattleState(wild: target, log: "")
            battle.playerStages = ["speed": 6]; battle.opponentStages = ["speed": -6]
            battle.localRandomState = UInt64(seed)
            var steps: [LocalBattleStep] = []
            LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
            let hits = try #require(steps.first { $0.playerActs && $0.move?.moveId == 24 }).hitSteps
            if hits.count == 2, hits[0].player.status == .burn {
                #expect(hits[1].player.status == .burn)
                let firstDamage = try #require(hits[0].initialOpponentHP) - hits[0].opponent.hp
                let secondDamage = try #require(hits[1].initialOpponentHP) - hits[1].opponent.hp
                if secondDamage < firstDamage { observedBurn = true }
            }
        }
        #expect(observedBurn)
    }

    @Test func endureStillRecordsEachHitWhenHPIsAlreadyOne() throws {
        var player = try pokemon("Charizard", 24)
        var target = try pokemon("Snorlax", 203, level: 100); target.hp = 1
        var battle = BattleState(wild: target, log: "")
        battle.playerStages = ["speed": 6]; battle.opponentStages = ["speed": -6]
        battle.localRandomState = 777
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        let hits = try #require(steps.first { $0.playerActs && $0.move?.moveId == 24 }).hitSteps
        #expect(hits.count == 2 && hits.allSatisfy { $0.opponent.hp == 1 })
    }

    @Test func contactSleepStopsRemainingHitsLikeTheOriginalController() throws {
        var observedSleep = false
        for seed in 1...64 {
            var player = try pokemon("Machop", 24)
            var target = try pokemon("Vileplume", 150, level: 100)
            target.ability = try ability("effect-spore", pokemon: target)
            var battle = BattleState(wild: target, log: "")
            battle.playerStages = ["speed": 6]; battle.opponentStages = ["speed": -6]
            battle.localRandomState = UInt64(seed)
            var steps: [LocalBattleStep] = []
            LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
            let hits = try #require(steps.first { $0.playerActs && $0.move?.moveId == 24 }).hitSteps
            if hits.first?.player.status == .sleep {
                observedSleep = true
                #expect(hits.count == 1)
            }
        }
        #expect(observedSleep)
    }
}
