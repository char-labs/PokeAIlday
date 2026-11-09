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
