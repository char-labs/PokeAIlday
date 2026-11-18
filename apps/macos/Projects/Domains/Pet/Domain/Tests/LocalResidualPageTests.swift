import Testing
@testable import PetDomain

/// pret/pokeheartgold sub0023/0026/0059/0069/0094/0098/0137/0169: one page per residual effect, in order.
struct LocalResidualPageTests {
    private func pokemon(_ species: String, move: Int, level: Int = 30) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return pet
    }

    private func turn(player: inout GamePokemon, battle: inout BattleState) -> [LocalBattleStep] {
        var steps: [LocalBattleStep] = []
        LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        return steps
    }

    @Test func leechSeedAndPoisonEachGetTheirOwnPageAndHP() throws {
        // Splash keeps both sides' HP unchanged by moves, so only the residual effects move it.
        var player = try pokemon("Bulbasaur", move: 150)
        player.hp -= 20
        var battle = BattleState(wild: try pokemon("Rattata", move: 150), log: "")
        battle.localRandomState = 1
        battle.wild.status = .poison
        battle.opponentConditions = ["leech-seed": 1]
        let startPlayer = player.hp, startWild = battle.wild.hp
        let pages = turn(player: &player, battle: &battle).filter { $0.residual != nil }
        try #require(pages.count == 2)
        let seed = pages[0], poison = pages[1]
        #expect(seed.residual == .init(battleAnimationID: 32, isPlayer: false, order: .drainBeforeMessage))
        #expect(seed.residual?.drains == true)
        let sapped = max(1, battle.wild.maxHP / 8)
        #expect(seed.initialOpponentHP == startWild && seed.opponent.hp == startWild - sapped)
        #expect(seed.initialPlayerHP == startPlayer && seed.player.hp == startPlayer + sapped)
        #expect(poison.residual == .init(battleAnimationID: 2, isPlayer: false, order: .messageFirst))
        #expect(poison.initialOpponentHP == seed.opponent.hp)
        #expect(poison.opponent.hp == seed.opponent.hp - max(1, battle.wild.maxHP / 8))
        #expect(poison.initialPlayerHP == seed.player.hp && poison.player.hp == seed.player.hp)
        #expect(battle.wild.hp == poison.opponent.hp && player.hp == seed.player.hp)
    }

    @Test(arguments: [(20, 33), (35, 34), (83, 35), (128, 37), (250, 38), (328, 39), (999, 33)])
    func bindDamageUsesTheTrappingMovesAnimation(moveID: Int, animationID: Int) throws {
        var player = try pokemon("Bulbasaur", move: 150)
        var battle = BattleState(wild: try pokemon("Rattata", move: 150), log: "")
        battle.localRandomState = 1
        battle.opponentConditions = ["trap": 3, "trap-move": moveID]
        let page = try #require(turn(player: &player, battle: &battle).first { $0.residual != nil })
        #expect(page.residual == .init(battleAnimationID: animationID, isPlayer: false, order: .animationFirst))
        #expect(page.initialOpponentHP! - page.opponent.hp == max(1, battle.wild.maxHP / 16))
    }

    @Test func healsAndCurseUseTheirOriginalAnimationsAndOrder() throws {
        var player = try pokemon("Bulbasaur", move: 150)
        player.hp -= 30
        player.status = .burn
        var battle = BattleState(wild: try pokemon("Rattata", move: 150), log: "")
        battle.localRandomState = 1
        battle.playerConditions = ["aqua-ring": 1, "ingrain": 1, "curse": 1]
        let pages = turn(player: &player, battle: &battle).compactMap(\.residual)
        #expect(pages == [
            .init(battleAnimationID: 3, isPlayer: true, order: .messageFirst),
            .init(battleAnimationID: 14, isPlayer: true, order: .messageFirst),
            .init(battleAnimationID: 40, isPlayer: true, order: .animationFirst),
            .init(battleAnimationID: 30, isPlayer: true, order: .animationFirst),
        ])
    }

    @Test func nothingResidualMeansNoResidualPages() throws {
        var player = try pokemon("Bulbasaur", move: 150)
        var battle = BattleState(wild: try pokemon("Rattata", move: 150), log: "")
        battle.localRandomState = 1
        #expect(turn(player: &player, battle: &battle).allSatisfy { $0.residual == nil })
    }
}
