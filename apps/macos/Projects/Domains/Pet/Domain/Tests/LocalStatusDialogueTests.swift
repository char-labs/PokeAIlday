import Testing
@testable import PetDomain

struct LocalStatusDialogueTests {
    private func pokemon(_ species: String, _ move: Int) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: 30)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return pet
    }
    private func turn(_ move: Int, target: String = "Snorlax", status: BattleStatus? = nil,
                      conditions: [String: Int] = [:], stages: [String: Int] = [:], ability: String? = nil, seed: UInt64 = 1) throws -> (GamePokemon, BattleState, [LocalBattleStep]) {
        var user = try pokemon("Meowth", move)
        var foe = try pokemon(target, 150)
        foe.status = status
        if let ability {
            let value = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == ability })
            foe.ability = .init(catalogVersion: "local-abilities-v1", dexNumber: foe.serverStats!.dexNumber, slot: 1, abilityId: value.id, identifier: ability, displayName: value.displayName, supported: true)
        }
        var battle = BattleState(wild: foe, log: "")
        battle.localRandomState = seed
        battle.playerStages = ["accuracy": 6]
        battle.opponentConditions = conditions
        battle.opponentStages = stages
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &user, battle: &battle, slot: 0) { steps.append($0) }
        return (user, battle, steps)
    }

    @Test func repeatedPoisonAnnouncesReasonWithoutReapplyingAndStillSpendsTurn() throws {
        let (user, battle, steps) = try turn(77, status: .poison, conditions: ["toxic": 4])
        let attempt = try #require(steps.firstIndex { $0.move?.moveId == 77 })
        #expect(steps[attempt + 1].message == "야생 잠만보는\n이미 독에 걸려 있다!")
        #expect(!steps[attempt].playsMoveAnimation)
        #expect(user.moves[0].pp == user.moves[0].maxPP - 1)
        #expect(battle.opponentConditions?["toxic"] == 5) // End-turn tick, not reset to1.
        #expect(steps.filter { $0.move?.moveId == 150 }.count == 1)
        #expect(steps.contains { $0.message.contains("독에 의해") })
    }

    @Test func allDirectMajorStatusesHaveSeparateSuccessAndRepeatedReasonPages() throws {
        for (id, status, word) in [(77, BattleStatus.poison, "독"), (78, .paralysis, "마비"), (79, .sleep, "잠"), (261, .burn, "화상")] {
            let (_, _, repeated) = try turn(id, status: status, conditions: status == .sleep ? ["sleep": 4] : [:])
            let repeatIndex = try #require(repeated.firstIndex { $0.move?.moveId == id })
            #expect(repeated[repeatIndex + 1].message.contains("이미"))
            #expect(!repeated[repeatIndex].playsMoveAnimation)
            let (_, _, success) = try turn(id)
            let attempt = try #require(success.firstIndex { $0.move?.moveId == id })
            #expect(success[attempt].playsMoveAnimation)
            #expect(success[attempt].opponent.status == nil)
            #expect(success[attempt + 1].message.contains(word))
            #expect(success[attempt + 1].opponent.status == status)
        }
    }

    @Test func existingDifferentStatusImmunityAndSafeguardHaveReasons() throws {
        for (target, status, conditions, ability, expected) in ([
            ("Snorlax", BattleStatus.burn, [:], nil, "그러나 실패했다!"),
            ("Bulbasaur", nil, [:], nil, "효과가 없는"),
            ("Snorlax", nil, ["safeguard": 5], nil, "신비의부적"),
            ("Snorlax", .poison, ["safeguard": 5], nil, "이미"),
            ("Snorlax", .poison, [:], "immunity", "면역"),
            ("Snorlax", nil, ["substitute-hp": 10], nil, "그러나 실패했다!")
        ] as [(String, BattleStatus?, [String: Int], String?, String)]) {
            let (_, _, steps) = try turn(77, target: target, status: status, conditions: conditions, ability: ability)
            let index = try #require(steps.firstIndex { $0.move?.moveId == 77 })
            #expect(steps[index + 1].message.contains(expected))
            #expect(!steps[index].playsMoveAnimation)
        }
    }

    @Test func zeroPowerMovesIgnoreChartExceptThunderWaveAndGen4HasNoGrassPowderImmunity() throws {
        for (id, target) in [(109, "Snorlax"), (137, "Gastly"), (47, "Gastly"), (77, "Tangela"), (78, "Pikachu")] {
            let (_, _, steps) = try turn(id, target: target)
            #expect(try #require(steps.first { $0.move?.moveId == id }).playsMoveAnimation)
        }
        let (_, _, steps) = try turn(86, target: "Geodude")
        let index = try #require(steps.firstIndex { $0.move?.moveId == 86 })
        #expect(!steps[index].playsMoveAnimation)
        #expect(steps[index + 1].message.contains("효과가 없는"))
        let (_, _, growl) = try turn(45, target: "Gastly")
        #expect(growl.contains { $0.statChange?.stat == "attack" })
        let (_, _, sand) = try turn(28, target: "Gastly", ability: "levitate")
        #expect(sand.contains { $0.statChange?.stat == "accuracy" })
    }

    /// MOVE_STATUS_NO_EFFECT is part of MOVE_STATUS_DID_NOT_HIT: the original never reaches the critical hit, the
    /// substitute or a secondary effect, so the reason is the only line after the announcement.
    @Test @MainActor func aMoveWithoutEffectShowsOnlyTheReason() throws {
        let types = ["ground": "Pidgey", "normal": "Gastly", "fighting": "Gastly", "electric": "Geodude", "psychic": "Umbreon", "poison": "Steelix", "ghost": "Snorlax"]
        var reached = Set<Int>(), wrong = Set<String>()
        for move in LocalMoveCatalog.data.moves where move.damageClass != "status" {
            guard let id = move.moveId, let type = move.type, let species = types[type] else { continue }
            for conditions in [[:], ["substitute-hp": 30]] as [[String: Int]] {
                for seed in UInt64(1)...40 {
                    let (_, _, steps) = try turn(id, target: species, conditions: conditions, seed: seed * 7919)
                    let action: [String] = Array(steps.drop { $0.move?.moveId != id }.dropFirst().prefix { $0.move == nil }).map(\.message)
                    guard let reason = action.firstIndex(where: { $0.contains("효과가 없는") }) else { continue }
                    reached.insert(id)
                    // Magnitude announces its strength first.
                    if action.prefix(reason).contains(where: { !$0.contains("매그니튜드") }) || action.count > reason + 1 {
                        wrong.insert("\(id) \(move.name): \(action)")
                    }
                }
            }
        }
        #expect(reached.count > 50)
        #expect(wrong.isEmpty, "\(wrong.sorted().joined(separator: "\n"))")
    }

    @Test func swaggerAnnouncesStatBeforeConfusion() throws {
        let (_, _, steps) = try turn(207)
        let stat = try #require(steps.firstIndex { $0.statChange != nil })
        let confused = try #require(steps.firstIndex { $0.message.contains("혼란에 빠졌다") })
        #expect(stat < confused)
        let (_, _, capped) = try turn(207, stages: ["attack": 6])
        #expect(!capped.contains { $0.statChange != nil })
        #expect(capped.contains { $0.message.contains("혼란에 빠졌다") })
        let (_, _, both) = try turn(207, conditions: ["confusion": 4], stages: ["attack": 6])
        #expect(both.contains { $0.message == "그러나 실패했다!" })
        let (_, _, repeated) = try turn(109, conditions: ["confusion": 4])
        let index = try #require(repeated.firstIndex { $0.move?.moveId == 109 })
        #expect(repeated[index + 1].message.contains("이미 혼란"))
    }

    @Test func soundproofBlocksSoundMovesAndBypassesUproarForSleepPowder() throws {
        let (_, _, sound) = try turn(47, ability: "soundproof")
        #expect(sound.contains { $0.message.contains("방음") })
        #expect(!sound.contains { $0.message.contains("잠들어 버렸다") })
        let (_, _, powder) = try turn(79, conditions: ["uproar-turns": 3], ability: "soundproof")
        #expect(powder.contains { $0.message.contains("잠들어 버렸다") })
        let (_, _, ordinary) = try turn(79, conditions: ["uproar-turns": 3])
        #expect(ordinary.contains { $0.message.contains("소란스러워 잠들 수 없다") })
    }

    @Test func synchronizeReflectsContactInflictionOnItsOwnResultPage() throws {
        var observed = false
        for seed in 1...40 {
            var user = try pokemon("Meowth", 10)
            var foe = try pokemon("Snorlax", 150)
            for (own, identifier) in [(true, "synchronize"), (false, "static")] {
                let value = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == identifier })
                let ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: own ? 52 : 143, slot: 1, abilityId: value.id, identifier: identifier, displayName: value.displayName, supported: true)
                if own { user.ability = ability } else { foe.ability = ability }
            }
            var battle = BattleState(wild: foe, log: "")
            battle.localRandomState = UInt64(seed)
            var steps: [LocalBattleStep] = []
            LocalCombat.turn(player: &user, battle: &battle, slot: 0) { steps.append($0) }
            if user.status == .paralysis {
                observed = true
                #expect(battle.wild.status == .paralysis)
                let contact = try #require(steps.firstIndex { $0.message.contains("정전기 때문에") })
                let reflect = try #require(steps.firstIndex { $0.message.contains("싱크로로") })
                #expect(contact < reflect)
                #expect(steps[contact].opponent.status == nil)
                #expect(steps[reflect].opponent.status == .paralysis)
                break
            }
        }
        #expect(observed)
    }

    @Test func damagingSecondaryRejectionIsSilentAndDoesNotCancelDamage() throws {
        let (_, battle, steps) = try turn(40, status: .poison)
        let attempt = try #require(steps.first { $0.move?.moveId == 40 })
        #expect(attempt.playsMoveAnimation)
        #expect(battle.wild.hp < attempt.initialOpponentHP!)
        #expect(!steps.contains { $0.message.contains("이미") || $0.message == "그러나 실패했다!" })
    }
}
