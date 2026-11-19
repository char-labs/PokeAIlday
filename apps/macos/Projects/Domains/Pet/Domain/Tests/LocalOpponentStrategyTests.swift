import Foundation
import Testing
@testable import PetDomain

struct LocalOpponentStrategyTests {
    private func pet(_ species: String, level: Int, moves: [Int]) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random, initialIVs: Array(repeating: 15, count: 6), initialNature: "hardy")
        pet.ability = nil
        pet.moves = try moves.map { id in try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id }) }
        return pet
    }

    @Test func planningPreservesStatsPPAndCombatRNGAndSurvivesRoundTrip() throws {
        let player = try pet("Gastly", level: 30, moves: [150])
        let opponent = try pet("Pikachu", level: 35, moves: [33, 85])
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = 17
        LocalCombat.planOpponent(in: &battle, lead: player, party: [player], seed: 17)
        #expect(battle.wild == opponent && battle.localRandomState == 17)
        #expect(battle.opponentStrategy != nil)
        let restored = try JSONDecoder().decode(BattleState.self, from: JSONEncoder().encode(battle))
        #expect(restored == battle)
        var first = battle, second = restored, explicit = restored
        var one = player, two = player, three = player
        var steps: [LocalBattleStep] = []
        LocalCombat.opponentTurn(player: &one, battle: &first) { steps.append($0) }
        LocalCombat.opponentTurn(player: &two, battle: &second)
        #expect(steps.first { $0.move != nil }?.move?.moveId == 85)
        #expect(first == second && one == two)
        LocalCombat.opponentTurn(player: &three, battle: &explicit, selectedSlotOverride: 1)
        #expect(first.localRandomState == explicit.localRandomState && one == three)
        #expect(first.wild.moves[0].pp == opponent.moves[0].pp)
        #expect(first.wild.moves[1].pp == opponent.moves[1].pp - 1)
    }

    @Test func strongerPlayerCanWinInBothModesWithoutStatScaling() throws {
        let strong = try pet("Mewtwo", level: 100, moves: [94])
        let opponent = try pet("Pikachu", level: 5, moves: [33, 85])
        for gym in [false, true] {
            for seed in UInt64(0)..<8 {
                var player = strong
                var battle = BattleState(wild: opponent, log: "")
                if gym { battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [], opponentCount: 1) }
                battle.localRandomState = seed
                LocalCombat.planOpponent(in: &battle, lead: player, party: [player], seed: seed)
                LocalCombat.turn(player: &player, battle: &battle, slot: 0)
                #expect(battle.wild.hp == 0)
                #expect(player.hp == strong.hp && player.serverStats == strong.serverStats)
                #expect(battle.wild.serverStats == opponent.serverStats)
            }
        }
    }

    @Test func gymSwitchesBeforePlayerAttackAndPreservesItsBenchAndCooldown() throws {
        let player = try pet("Squirtle", level: 22, moves: [55, 33])
        var outgoing = try pet("Geodude", level: 25, moves: [33])
        outgoing.hp -= 7
        outgoing.moves[0].pp -= 3
        outgoing.status = .sleep
        let weakReserve = try pet("Onix", level: 25, moves: [33])
        let incoming = try pet("Bulbasaur", level: 25, moves: [22])
        var battle = BattleState(wild: outgoing, log: "")
        battle.gym = .init(gymId: "boulder", remainingOpponents: [weakReserve, incoming], opponentCount: 3)
        battle.opponentStages = ["defense": 2]
        battle.opponentConditions = ["confusion": 2, "sleep": 1]
        LocalCombat.planOpponent(in: &battle, lead: player, party: [player], seed: 91)

        for slot in [0, 1] {
            var game = try trainer(party: [player], battle: battle)
            var steps: [LocalBattleStep] = []
            game.performLocalCommand("strike", item: String(slot)) { steps.append($0) }
            let transitions = steps.filter { $0.pokemonTransition != nil }
            #expect(transitions.map { $0.pokemonTransition?.kind } == [.recall, .sendOut])
            #expect(transitions.map { $0.opponent.id } == [outgoing.id, incoming.id])
            #expect(transitions.allSatisfy { $0.pokemonTransition?.isPlayer == false })
            let attack = try #require(steps.firstIndex { $0.move != nil })
            let entry = try #require(steps.firstIndex { $0.pokemonTransition?.kind == .sendOut })
            #expect(entry < attack)
            #expect(steps[attack].playerActs && steps[attack].opponent.id == incoming.id)
            #expect(steps.filter { $0.move != nil }.count == 1)
            let result = try #require(game.battle)
            #expect(result.wild.id == incoming.id && result.wild.hp < incoming.hp)
            #expect(result.wild.moves == incoming.moves && game.active?.hp == player.hp)
            #expect(game.active?.moves[slot].pp == player.moves[slot].pp - 1)
            #expect(result.gym?.remainingOpponents == [weakReserve, outgoing])
            #expect(result.gym?.opponentSleepTurns?[outgoing.id] == 1)
            #expect(result.opponentStages?.isEmpty == true && result.opponentConditions?["confusion"] == nil)
            #expect(result.opponentConditions?["active-turns", default: 0] == 0)
            #expect(result.experienceParticipantsByOpponent?[outgoing.id] == [player.id])
            #expect(result.experienceParticipantsByOpponent?[incoming.id] == [player.id])
            let data = try JSONEncoder().encode(result)
            var restored = try JSONDecoder().decode(BattleState.self, from: data)
            #expect(restored.opponentStrategy?.switchCooldown == 2)
            let fireType = try pet("Charmander", level: 22, moves: [52])
            #expect(LocalCombat.opponentSwitchIndex(in: &restored, facing: fireType) == nil)
            #expect(LocalCombat.opponentSwitchIndex(in: &restored, facing: fireType) == nil)
            #expect(LocalCombat.opponentSwitchIndex(in: &restored, facing: fireType) == 0)
        }
    }

    @Test func gymStaysInWhenTrappedCommittedOrWithoutASafeReserve() throws {
        let player = try pet("Squirtle", level: 20, moves: [55])
        let outgoing = try pet("Geodude", level: 25, moves: [33])
        let incoming = try pet("Bulbasaur", level: 25, moves: [22])
        var battle = BattleState(wild: outgoing, log: "")
        LocalCombat.planOpponent(in: &battle, lead: player, party: [player], seed: 91)
        #expect(LocalCombat.opponentSwitchIndex(in: &battle, facing: player) == nil)
        battle.gym = .init(gymId: "boulder", remainingOpponents: [incoming], opponentCount: 2)
        for conditions in [["trap": 2], ["mean-look": 1], ["ingrain": 1], ["recharge": 1], ["charging-slot": 1, "charging-move": 33]] {
            battle.opponentConditions = conditions
            #expect(LocalCombat.opponentSwitchIndex(in: &battle, facing: player) == nil)
        }
        battle.opponentConditions = [:]
        #expect(LocalCombat.opponentSwitchIndex(in: &battle, facing: player) == 0)
        battle.gym?.remainingOpponents[0].hp = 1
        battle.opponentConditions = ["spikes": 1]
        #expect(LocalCombat.opponentSwitchIndex(in: &battle, facing: player) == nil)
        battle.gym?.remainingOpponents[0].hp = 0
        #expect(LocalCombat.opponentSwitchIndex(in: &battle, facing: player) == nil)
        battle.gym?.remainingOpponents = [try pet("Onix", level: 25, moves: [33])]
        #expect(LocalCombat.opponentSwitchIndex(in: &battle, facing: player) == nil)
    }

    @Test func erikaUsesHerActualReserveWhenVictreebelFacesPsychic() throws {
        let player = try pet("Kadabra", level: 18, moves: [94])
        var game = try trainer(party: [player], badges: [.boulder, .cascade, .thunder])
        game.performLocalCommand("startGym", item: "rainbow", seed: 91)
        let before = try #require(game.battle)
        #expect(before.wild.name == "Victreebel")
        var steps: [LocalBattleStep] = []
        game.performLocalCommand("strike", item: "0") { steps.append($0) }
        #expect(steps.filter { $0.pokemonTransition != nil }.prefix(2).map { $0.opponent.name } == ["Victreebel", "Tangela"])
        #expect(steps.first { $0.move != nil }?.opponent.name == "Tangela")
        #expect(game.battle?.gym?.remainingOpponents.contains(before.wild) == true)

        let strong = try pet("Mewtwo", level: 100, moves: [94])
        var rematch = try trainer(party: [strong], badges: [.boulder, .cascade, .thunder])
        rematch.performLocalCommand("startGym", item: "rainbow", seed: 91)
        var switched = false
        for _ in 0..<3 {
            rematch.performLocalCommand("strike", item: "0") { step in
                if step.pokemonTransition?.kind == .recall { switched = true }
            }
        }
        #expect(switched && rematch.battle == nil)
        #expect(rematch.active?.hp == strong.hp && rematch.earnedGymBadges.last?.badge == .rainbow)
    }

    @Test func pursuitHitsTheOutgoingOpponentOnceBeforeItsRecall() throws {
        let player = try pet("Squirtle", level: 22, moves: [55, 228])
        let outgoing = try pet("Geodude", level: 25, moves: [33])
        let incoming = try pet("Bulbasaur", level: 25, moves: [22])
        var battle = BattleState(wild: outgoing, log: "")
        battle.gym = .init(gymId: "boulder", remainingOpponents: [incoming], opponentCount: 2)
        LocalCombat.planOpponent(in: &battle, lead: player, party: [player], seed: 91)
        var game = try trainer(party: [player], battle: battle)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand("strike", item: "1") { steps.append($0) }
        #expect(steps.first { $0.move != nil || $0.pokemonTransition != nil }?.move?.moveId == 228)
        #expect(steps.filter { $0.move != nil }.map { $0.opponent.id } == [outgoing.id])
        #expect(game.battle?.wild.hp == incoming.hp)
        #expect((game.battle?.gym?.remainingOpponents.first?.hp ?? outgoing.hp) < outgoing.hp)
        #expect(game.active?.moves[1].pp == player.moves[1].pp - 1)
    }

    @Test func viableStatusIsChosenAndChargingKeepsItsSlotAfterPPReachesZero() throws {
        var ghost = try pet("Gastly", level: 30, moves: [150])
        let statusUser = try pet("Poliwag", level: 35, moves: [33, 95])
        var statusBattle = BattleState(wild: statusUser, log: "")
        LocalCombat.planOpponent(in: &statusBattle, lead: ghost, party: [ghost], seed: 8)
        var steps: [LocalBattleStep] = []
        LocalCombat.opponentTurn(player: &ghost, battle: &statusBattle) { steps.append($0) }
        #expect(steps.first { $0.move != nil }?.move?.moveId == 95)

        var target = try pet("Squirtle", level: 30, moves: [150])
        var charged = try pet("Bulbasaur", level: 35, moves: [76, 150])
        charged.moves[0].pp = 1
        var chargeBattle = BattleState(wild: charged, log: "")
        LocalCombat.planOpponent(in: &chargeBattle, lead: target, party: [target], seed: 8)
        LocalCombat.opponentTurn(player: &target, battle: &chargeBattle)
        #expect(chargeBattle.opponentConditions?["charging-move"] == 76 && chargeBattle.wild.moves[0].pp == 0)
        let chargingDialogue = chargeBattle.log
        let originalHP = target.hp
        steps.removeAll()
        LocalCombat.opponentTurn(player: &target, battle: &chargeBattle) { steps.append($0) }
        let release = try #require(steps.first { $0.move != nil })
        #expect(release.move?.moveId == 76 && release.animationVariant == 1)
        #expect(!steps.contains { $0.message == chargingDialogue })
        #expect(steps.filter { $0.move != nil }.count == 1)
        #expect(target.hp < originalHP && chargeBattle.wild.moves[0].pp == 0)
    }

    private func trainer(party: [GamePokemon], encounter: GamePokemon? = nil, battle: BattleState? = nil, badges: [GymBadge] = []) throws -> TrainerGame {
        let encoder = JSONEncoder()
        var json = try #require(JSONSerialization.jsonObject(with: encoder.encode(TrainerGame())) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: encoder.encode(party))
        json["activeID"] = party.first?.id.uuidString
        json["earnedGymBadges"] = try JSONSerialization.jsonObject(with: encoder.encode(badges.map {
            EarnedGymBadge(badge: $0, earnedAt: Date(timeIntervalSince1970: 0))
        }))
        if let battle { json["battle"] = try JSONSerialization.jsonObject(with: encoder.encode(battle)) }
        if let encounter {
            let value = WildEncounter(pokemon: encounter, createdAt: Date(timeIntervalSince1970: 0))
            json["pendingEncounter"] = try JSONSerialization.jsonObject(with: encoder.encode(value))
        }
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func newWildAndGymBattlesPlanBeforeTheFirstTurn() throws {
        let player = try pet("Mewtwo", level: 100, moves: [94])
        let opponent = try pet("Pikachu", level: 5, moves: [33, 85])
        for gym in [false, true] {
            var game = try trainer(party: [player], encounter: gym ? nil : opponent)
            game.performLocalCommand(gym ? "startGym" : "startBattle", item: gym ? "boulder" : nil, seed: 77)
            let battle = try #require(game.battle)
            #expect(battle.opponentPolicy == "local-adaptive-v1")
            #expect(battle.opponentStrategy != nil && game.active?.serverStats == player.serverStats)
            if gym {
                #expect(([battle.wild] + (battle.gym?.remainingOpponents ?? [])).map(\.name) == ["Geodude", "Onix"])
                #expect(battle.wild.serverStats?.ivs == Array(repeating: 15, count: 6))
            } else {
                #expect(battle.wild == opponent && battle.localRandomState == 77)
            }
            for _ in 0..<4 where game.battle != nil { game.performLocalCommand("strike", item: "0") }
            #expect(game.battle == nil && game.active?.hp == player.hp)
            #expect(game.earnedGymBadges.count == (gym ? 1 : 0))
        }
    }

    @Test func pairedWildAndGymBattlesIncreaseOpponentWinsAcrossFixedScenarios() throws {
        let wildCases = [
            (try [pet("Squirtle", level: 17, moves: [55])], try pet("Pikachu", level: 15, moves: [33, 39, 85])),
            (try [pet("Pidgey", level: 16, moves: [98])], try pet("Poliwag", level: 16, moves: [145, 55, 95])),
            (try [pet("Bulbasaur", level: 16, moves: [22]), pet("Pidgey", level: 9, moves: [16])],
             try pet("Vulpix", level: 16, moves: [39, 52, 98])),
            (try [pet("Gastly", level: 17, moves: [93])], try pet("Rattata", level: 17, moves: [33, 44, 39]))
        ]
        let gymCases = [
            try [pet("Charmander", level: 16, moves: [52])],
            try [pet("Squirtle", level: 10, moves: [55])],
            try [pet("Charmander", level: 13, moves: [52]), pet("Pikachu", level: 13, moves: [98])],
            try [pet("Pidgeotto", level: 18, moves: [16]), pet("Bulbasaur", level: 8, moves: [22])]
        ]

        for gym in [false, true] {
            let scenarios: [([GamePokemon], GamePokemon?)] = gym ? gymCases.map { ($0, nil) } : wildCases.map { ($0.0, $0.1) }
            var totalLegacy = 0, totalAdaptive = 0
            for (number, scenario) in scenarios.enumerated() {
                var legacy = 0, adaptive = 0
                var legacyKOs = 0, adaptiveKOs = 0
                var legacyImmune = 0, adaptiveImmune = 0
                var legacyAttacks = 0, adaptiveAttacks = 0
                for seed in UInt64(0)..<16 {
                    var game = try trainer(party: scenario.0, encounter: scenario.1)
                    game.performLocalCommand(gym ? "startGym" : "startBattle", item: gym ? "boulder" : nil, seed: seed)
                    var initial = try #require(game.battle)
                    let old = try { () throws -> TrainerGame in
                        initial.opponentPolicy = nil
                        initial.opponentStrategy = nil
                        return try trainer(party: scenario.0, battle: initial)
                    }()
                    for (isAdaptive, initialGame) in [(false, old), (true, game)] {
                        var playing = initialGame
                        var lost = false, knockouts: Set<UUID> = []
                        for _ in 0..<40 {
                            guard let current = playing.battle else { break }
                            let onStep: (LocalBattleStep) -> Void = { step in
                                if !step.playerActs, let move = step.move, move.power > 0, let type = move.type {
                                    let immune = LocalBattleCatalog.effectiveness(type: type, against: step.player) == 0
                                    if isAdaptive { adaptiveAttacks += 1; adaptiveImmune += immune ? 1 : 0 }
                                    else { legacyAttacks += 1; legacyImmune += immune ? 1 : 0 }
                                }
                                if step.faintedSideIsPlayer == true { knockouts.insert(step.player.id) }
                                if step.defeatStage == .blackout { lost = true }
                            }
                            if current.awaitsPlayerSwitch {
                                let replacement = try #require(playing.pokemon.first { $0.hp > 0 && $0.id != playing.activeID })
                                playing.performLocalCommand("switchGym", pokemonID: replacement.id, onStep: onStep)
                            } else {
                                playing.performLocalCommand("strike", item: "0", onStep: onStep)
                            }
                        }
                        #expect(playing.battle == nil, "Unresolved benchmark: gym \(gym), case \(number), seed \(seed)")
                        if isAdaptive { adaptive += lost ? 1 : 0; adaptiveKOs += knockouts.count }
                        else { legacy += lost ? 1 : 0; legacyKOs += knockouts.count }
                    }
                }
                print("Opponent benchmark gym=\(gym) case=\(number): wins \(legacy)→\(adaptive)/16, player KOs \(legacyKOs)→\(adaptiveKOs)")
                print("Type-immune attacks: \(legacyImmune)/\(legacyAttacks)→\(adaptiveImmune)/\(adaptiveAttacks)")
                if !gym && number == 3 { #expect(legacyImmune > 0 && adaptiveImmune == 0) }
                totalLegacy += legacy
                totalAdaptive += adaptive
            }
            #expect(totalAdaptive > totalLegacy, "Opponent wins gym=\(gym): \(totalLegacy)→\(totalAdaptive)")
        }
    }

}
