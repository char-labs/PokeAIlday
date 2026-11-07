import Testing
@testable import PetDomain

struct LocalSubstituteDamageTests {
    private func pokemon(_ species: String, move: Int) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: 30)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        let noGuard = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == "no-guard" })
        pet.ability = .init(catalogVersion: "local-abilities-v1", dexNumber: 1, slot: 1, abilityId: noGuard.id, identifier: noGuard.identifier, displayName: noGuard.displayName, supported: true)
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return pet
    }
    private func battle(substitute: Int = 30, seed: UInt64 = 1, move: Int = 150) throws -> BattleState {
        var target = try pokemon("Snorlax", move: move)
        target.hp = 1
        target.ability = nil
        var battle = BattleState(wild: target, log: "")
        battle.opponentConditions = ["substitute-hp": substitute]
        battle.localRandomState = seed
        return battle
    }

    @Test func drainingAttackUsesActualSubstituteDamageRatherThanRealTargetHP() throws {
        var player = try pokemon("Bulbasaur", move: 72)
        player.hp -= 20
        let hp = player.hp
        var battle = try battle()
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        let substituteDamage = 30 - (battle.opponentConditions?["substitute-hp"] ?? 0)
        #expect(substituteDamage > 1)
        #expect(battle.wild.hp == 1)
        #expect(player.hp == min(player.maxHP, hp + max(1, substituteDamage / 2)))
    }

    @Test func recoilAndStruggleStillApplyWhenOnlySubstituteIsHit() throws {
        var player = try pokemon("Snorlax", move: 38)
        player.moves = [.init(name: "Double-Edge", power: 10_000, pp: 15, maxPP: 15, moveId: 38, type: "normal", damageClass: "physical")]
        let hp = player.hp
        var battle = try battle()
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.opponentConditions?["substitute-hp"] == nil)
        #expect(player.hp == hp - 10)
        #expect(battle.wild.hp == 1)
        player = try pokemon("Snorlax", move: 150)
        player.moves = []
        let struggleHP = player.hp
        battle = try self.battle(substitute: 999)
        LocalCombat.turn(player: &player, battle: &battle, slot: nil)
        #expect(player.hp == struggleHP - max(1, player.maxHP / 4))
    }

    @Test func selfFaintRechargePayDayAndFalseSwipeAreNotSkippedBySubstitute() throws {
        for move in [153, 63, 6, 206] {
            var player = try pokemon("Snorlax", move: move)
            if move == 206 { player.moves = [.init(name: "False Swipe", power: 10_000, pp: 40, maxPP: 40, moveId: 206, type: "normal", damageClass: "physical")] }
            var battle = try battle(substitute: move == 206 ? 30 : 999)
            LocalCombat.turn(player: &player, battle: &battle, slot: 0)
            #expect(battle.wild.hp == 1)
            if move == 153 { #expect(player.hp == 0) }
            if move == 63 { #expect(battle.playerConditions?["recharge"] == 1) }
            if move == 6 { #expect(LocalAdvancedDamageEffects.payDayMoney(battle) == 150) }
            if move == 206 { #expect(battle.opponentConditions?["substitute-hp"] == nil) }
        }
    }

    @Test func substituteBlocksCounterRecordsAndTargetDropsButNotUserStatBoost() throws {
        var player = try pokemon("Snorlax", move: 33)
        var battle = try battle(substitute: 999, move: 68)
        let hp = player.hp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(player.hp == hp)
        #expect(battle.opponentConditions?["last-direct-physical"] == nil)
        var sawUserBoost = false
        for seed in UInt64(1)...100 {
            player = try pokemon("Snorlax", move: 232)
            battle = try self.battle(substitute: 999, seed: seed)
            LocalCombat.turn(player: &player, battle: &battle, slot: 0)
            if battle.playerStages?["attack"] == 1 { sawUserBoost = true }
            player = try pokemon("Snorlax", move: 51)
            battle = try self.battle(substitute: 999, seed: seed)
            LocalCombat.turn(player: &player, battle: &battle, slot: 0)
            #expect(battle.opponentStages?["special-defense", default: 0] == 0)
        }
        #expect(sawUserBoost)
    }
}
