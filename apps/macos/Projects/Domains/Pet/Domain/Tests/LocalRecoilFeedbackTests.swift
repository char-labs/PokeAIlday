import Testing
@testable import PetDomain

struct LocalRecoilFeedbackTests {
    private func pokemon(_ species: String, move: Int) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: 30)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return pet
    }
    private func ability(_ name: String, on pet: inout GamePokemon) throws {
        let value = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == name })
        pet.ability = .init(catalogVersion: "local-abilities-v1", dexNumber: pet.serverStats!.dexNumber, slot: 1, abilityId: value.id, identifier: name, displayName: value.displayName, supported: true)
    }
    private func turn(_ player: inout GamePokemon, target: GamePokemon? = nil, conditions: [String: Int] = [:], own: [String: Int] = [:]) throws -> (BattleState, [LocalBattleStep]) {
        var battle = BattleState(wild: try target ?? pokemon("Snorlax", move: 150), log: "")
        battle.localRandomState = 1
        battle.playerStages = ["accuracy": 6, "speed": 6]
        battle.opponentConditions = conditions
        battle.playerConditions = own
        var pages: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: player.moves.isEmpty ? nil : 0) { pages.append($0) }
        return (battle, pages)
    }

    @Test func everyCatalogRecoilMoveAnnouncesItsFractionAfterImpact() throws {
        let moves = LocalMoveCatalog.data.moves.filter { move in LocalBattleCatalog.battle.moves.contains { $0.id == move.moveId && $0.drain < 0 } }
        #expect(moves.contains { $0.moveId == 36 } && moves.contains { $0.moveId == 38 })
        for move in moves {
            var player = try pokemon("Snorlax", move: move.moveId!)
            player.moves = [move]
            let hp = player.hp
            let (_, pages) = try turn(&player)
            let hit = try #require(pages.first { $0.move?.moveId == move.moveId })
            let damage = hit.initialOpponentHP! - hit.opponent.hp
            let rule = try #require(LocalBattleCatalog.battle.moves.first { $0.id == move.moveId })
            let divisor = rule.drain == -25 ? 4 : rule.drain == -33 ? 3 : 2
            let recoil = max(1, damage / divisor)
            #expect(player.hp == hp - recoil)
            #expect(hit.player.hp == hp)
            let result = try #require(pages.first { $0.message.contains("공격의 반동") })
            #expect(result.move == nil)
            #expect(result.initialPlayerHP == hp && result.player.hp == hp - recoil)
            #expect(result.initialOpponentHP == result.opponent.hp)
            #expect(pages.filter { $0.message.contains("공격의 반동") }.count == 1)
        }
    }

    @Test func rockHeadAndMagicGuardPreventOrdinaryRecoilButNotStruggle() throws {
        for name in ["rock-head", "magic-guard"] {
            var player = try pokemon("Snorlax", move: 38)
            try ability(name, on: &player)
            let hp = player.hp
            let (_, pages) = try turn(&player)
            #expect(player.hp == hp)
            #expect(!pages.contains { $0.message.contains("공격의 반동") })
            player.moves = []
            let (_, struggle) = try turn(&player)
            #expect(player.hp == hp - max(1, player.maxHP / 4))
            #expect(struggle.contains { $0.message.contains("공격의 반동") })
        }
    }

    @Test func substituteAndTargetFaintStillRecoilFromActualDamage() throws {
        var player = try pokemon("Snorlax", move: 38)
        let hp = player.hp
        var foe = try pokemon("Snorlax", move: 150)
        foe.hp = 1
        let (_, substitute) = try turn(&player, target: foe, conditions: ["substitute-hp": 3])
        #expect(player.hp == hp - 1)
        #expect(substitute.contains { $0.message.contains("공격의 반동") })
        player.hp = hp
        let (battle, knockedOut) = try turn(&player, target: foe)
        #expect(battle.wild.hp == 0)
        #expect(player.hp == hp - 1)
        #expect(knockedOut.contains { $0.message.contains("공격의 반동") })
        #expect(!knockedOut.contains { $0.move?.moveId == 150 })
    }

    @Test func recoilFaintSkipsOpponentAndLeavesDeathForResultPage() throws {
        var player = try pokemon("Snorlax", move: 38)
        player.hp = 1
        let (_, pages) = try turn(&player)
        #expect(player.hp == 0)
        #expect(pages.first { $0.move?.moveId == 38 }?.player.hp == 1)
        #expect(pages.first { $0.message.contains("공격의 반동") }?.player.hp == 0)
        #expect(!pages.contains { $0.move?.moveId == 150 })
    }

    @Test func drainAndLiquidOozeExplainTheirSeparateHPChangeAndHealBlock() throws {
        var player = try pokemon("Bulbasaur", move: 72)
        player.hp -= 30
        let hp = player.hp
        let (battle, pages) = try turn(&player)
        #expect(player.hp == min(player.maxHP, hp + max(1, (battle.wild.maxHP - battle.wild.hp) / 2)))
        #expect(pages.first { $0.move?.moveId == 72 }?.player.hp == hp)
        #expect(pages.contains { $0.message.contains("체력을 흡수") && $0.initialPlayerHP == hp })
        player.hp = hp
        let (_, blocked) = try turn(&player, own: ["heal-block": 3])
        #expect(player.hp == hp)
        #expect(blocked.contains { $0.message.contains("회복봉인") })
        var foe = try pokemon("Snorlax", move: 150)
        try ability("liquid-ooze", on: &foe)
        let (_, ooze) = try turn(&player, target: foe, own: ["heal-block": 3])
        #expect(player.hp < hp)
        #expect(ooze.contains { $0.message.contains("해감액") && $0.initialPlayerHP == hp })
        player.hp = hp
        try ability("magic-guard", on: &player)
        let (_, guarded) = try turn(&player, target: foe)
        #expect(player.hp == hp)
        #expect(!guarded.contains { $0.message.contains("해감액") })
    }

    @Test func opponentRecoilUsesOpponentHPAndNameWhileRecklessBoostsJumpKick() throws {
        var player = try pokemon("Snorlax", move: 150)
        let foe = try pokemon("Snorlax", move: 38)
        let (_, pages) = try turn(&player, target: foe)
        let hit = try #require(pages.first { $0.move?.moveId == 38 })
        let recoil = try #require(pages.first { $0.message.contains("공격의 반동") })
        #expect(hit.opponent.hp == foe.hp)
        #expect(recoil.initialOpponentHP == foe.hp)
        #expect(recoil.opponent.hp < foe.hp)
        #expect(recoil.message.hasPrefix("야생 잠만보"))
        var normal = try pokemon("Hitmonlee", move: 136)
        var reckless = normal
        try ability("reckless", on: &reckless)
        var sturdyFoe = try pokemon("Snorlax", move: 150)
        sturdyFoe.serverStats = .init(catalogVersion: "test", dexNumber: 143, ivs: [15,15,15,15,15,15], nature: "hardy", values: [1000,60,60,60,60,10], captureRate: 25)
        sturdyFoe.hp = 1000
        let (base, _) = try turn(&normal, target: sturdyFoe)
        let (boosted, _) = try turn(&reckless, target: sturdyFoe)
        #expect(boosted.wild.hp < base.wild.hp)
        var immune = try pokemon("Snorlax", move: 38)
        let hp = immune.hp
        let (_, noEffect) = try turn(&immune, target: pokemon("Gastly", move: 150))
        #expect(immune.hp == hp)
        #expect(!noEffect.contains { $0.message.contains("공격의 반동") })
    }

    @Test func protectionSkipsNormalRecoilButJumpKickCrashHasItsOwnHPPage() throws {
        var player = try pokemon("Snorlax", move: 38)
        let hp = player.hp
        let (_, pages) = try turn(&player, target: pokemon("Snorlax", move: 182))
        #expect(player.hp == hp)
        #expect(!pages.contains { $0.message.contains("공격의 반동") })
        player = try pokemon("Hitmonlee", move: 136)
        let before = player.hp
        let (_, crash) = try turn(&player, target: pokemon("Snorlax", move: 182))
        let result = try #require(crash.first { $0.message.contains("빗나간 공격의 반동") })
        #expect(player.hp < before)
        #expect(result.initialPlayerHP == before)
        #expect(crash.first { $0.move?.moveId == 136 }?.player.hp == before)
    }
}
