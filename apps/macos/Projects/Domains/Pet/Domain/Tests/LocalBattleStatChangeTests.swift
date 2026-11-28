import Testing
@testable import PetDomain

struct LocalBattleStatChangeTests {
    private func pokemon(_ species: String, move: Int) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: 30)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return pet
    }

    private func run(_ move: Int, stages: [String: Int] = [:], opponentStages: [String: Int] = [:], seed: UInt64 = 1, species: String = "Bulbasaur", ability: String? = nil) throws -> (BattleState, [LocalBattleStep]) {
        var player = try pokemon(species, move: 150)
        if let ability {
            let entry = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == ability })
            player.ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: 1, slot: 1, abilityId: entry.id, identifier: ability, displayName: entry.displayName, supported: true)
        }
        var battle = BattleState(wild: try pokemon("Ekans", move: move), log: "")
        battle.localRandomState = seed
        battle.playerStages = stages; battle.opponentStages = opponentStages
        var steps: [LocalBattleStep] = []
        LocalCombat.opponentTurn(player: &player, battle: &battle) { steps.append($0) }
        return (battle, steps)
    }

    @Test func growlAndScreechPublishSeparateActualStatPages() throws {
        for (move, stat, amount, message) in [(45, "attack", -1, "이상해씨의 공격이 떨어졌다!"), (103, "defense", -2, "이상해씨의 방어가 크게 떨어졌다!")] {
            let (battle, steps) = try run(move)
            #expect(battle.playerStages?[stat] == amount)
            let page = try #require(steps.firstIndex { $0.statChange != nil })
            #expect(page > 0)
            #expect(steps[page - 1].move?.moveId == move)
            #expect(steps[page].move == nil)
            #expect(steps[page].message == message)
            #expect(steps[page].statChange == .init(isPlayer: true, stat: stat, amount: amount))
        }
    }

    @Test func selfBuffTargetsOpponentAndUsesActualClampDelta() throws {
        let (battle, steps) = try run(106, opponentStages: ["defense": 5])
        #expect(battle.opponentStages?["defense"] == 6)
        #expect(steps.last?.message == "아보의 방어가 올라갔다!")
        #expect(steps.last?.statChange == .init(isPlayer: false, stat: "defense", amount: 1))
        let (_, clamped) = try run(103, stages: ["defense": -5])
        #expect(clamped.last?.message == "이상해씨의 방어가 떨어졌다!")
        #expect(clamped.last?.statChange?.amount == -1)
    }

    @Test func cappedStatusMoveHasFailurePageWithoutStatEffect() throws {
        let (battle, steps) = try run(45, stages: ["attack": -6])
        #expect(battle.playerStages?["attack"] == -6)
        #expect(steps.last?.message == "이상해씨의 공격이 더 이상 떨어지지 않는다!")
        #expect(steps.allSatisfy { $0.statChange == nil })
        let (_, cappedBuff) = try run(106, opponentStages: ["defense": 6])
        #expect(cappedBuff.last?.message == "아보의 방어가 더 이상 올라가지 않는다!")
        #expect(cappedBuff.allSatisfy { $0.statChange == nil })
    }

    @Test func fullTurnMapsPlayerMoveToTheOpponentStatPage() throws {
        var player = try pokemon("Bulbasaur", move: 45)
        var battle = BattleState(wild: try pokemon("Magikarp", move: 150), log: "")
        battle.localRandomState = 1
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        let page = try #require(steps.firstIndex { $0.statChange != nil })
        #expect(steps[page - 1].move?.moveId == 45)
        #expect(steps[page].statChange == .init(isPlayer: false, stat: "attack", amount: -1))
        #expect(steps[page].message == "잉어킹의 공격이 떨어졌다!")
    }

    @Test func angerPointAnnotatesExistingAbilityPageWithoutDuplicate() throws {
        var observedCritical = false
        for seed in UInt64(1)...100 {
            let (_, steps) = try run(33, seed: seed, ability: "anger-point")
            let changes = steps.filter { $0.statChange != nil }
            if let change = changes.first {
                observedCritical = true
                #expect(changes.count == 1)
                #expect(change.message.hasSuffix("분노의경혈로\n공격을 최대로 올렸다!"))
                #expect(change.statChange == .init(isPlayer: true, stat: "attack", amount: 6))
            }
        }
        #expect(observedCritical)
    }

    @Test func acidOnlyPublishesSecondaryStatEffectWhenItActuallyChanges() throws {
        var observedChange = false, observedMiss = false
        for seed in UInt64(1)...100 {
            let (_, steps) = try run(51, seed: seed)
            if let change = steps.first(where: { $0.statChange != nil }) {
                observedChange = true
                #expect(change.statChange == .init(isPlayer: true, stat: "special-defense", amount: -1))
                #expect(change.message == "이상해씨의 특수방어가 떨어졌다!")
            }
            for (species, ability) in [("Magnemite", nil), ("Bulbasaur", "shield-dust")] as [(String, String?)] {
                let (_, blocked) = try run(51, seed: seed, species: species, ability: ability)
                #expect(blocked.allSatisfy { $0.statChange == nil })
            }
            let (_, capped) = try run(51, stages: ["special-defense": -6], seed: seed)
            #expect(capped.allSatisfy { $0.statChange == nil })
            #expect(!capped.contains { $0.message.contains("더 이상") })
            let (_, missed) = try run(51, stages: ["evasion": 6], opponentStages: ["accuracy": -6], seed: seed)
            if missed.contains(where: { $0.message.hasSuffix("의 공격은 빗나갔다!") }) {
                observedMiss = true
                #expect(missed.allSatisfy { $0.statChange == nil })
            }
        }
        #expect(observedChange)
        #expect(observedMiss)
    }
}
