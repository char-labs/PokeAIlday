import Testing
@testable import PetDomain

struct LocalTeleportTests {
    private func pokemon(_ species: String, level: Int, move: Int) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == move })]
        return pet
    }

    @Test func wildTeleportConsumesPPAndStopsOpponentAndResidualTurn() throws {
        var player = try pokemon("Abra", level: 30, move: 100)
        player.status = .poison
        let hp = player.hp, pp = player.moves[0].pp
        var battle = BattleState(wild: try pokemon("Magikarp", level: 5, move: 150), log: "")
        battle.localRandomState = 1
        let opponentPP = battle.wild.moves[0].pp
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.playerConditions?["escaped"] == 1)
        #expect(player.hp == hp)
        #expect(player.moves[0].pp == pp - 1)
        #expect(battle.wild.moves[0].pp == opponentPP)
        #expect(battle.log.hasSuffix("캐이시는 배틀에서 도망쳤다!"))
    }

    /// The battler a working move takes off the field stays hidden from that move's page on, through "fled" and the
    /// fade-out: the user of Teleport (subscript_0122) and Baton Pass (subscript_0114), the target of Roar and
    /// Whirlwind (subscript_0091).
    @Test(arguments: [100, 226, 46, 18])
    func aBattlerTakenOffTheFieldStaysHiddenFromTheMovePageOn(move: Int) throws {
        for playerActs in [true, false] {
            var player = try pokemon(playerActs ? "Abra" : "Magikarp", level: playerActs ? 30 : 5, move: playerActs ? move : 150)
            var battle = BattleState(wild: try pokemon(playerActs ? "Magikarp" : "Abra", level: playerActs ? 5 : 30,
                                                       move: playerActs ? 150 : move), log: "")
            battle.localRandomState = 1
            battle.playerConditions = ["replacement-count": 1]; battle.opponentConditions = ["replacement-count": 1]
            var steps: [LocalBattleStep] = []
            LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
            let page = try #require(steps.firstIndex { $0.move?.moveId == move })
            let used = try #require(steps[page].move)
            let leavingPlayer = playerActs == used.takesUserOffField
            #expect(used.takesUserOffField != used.takesTargetOffField)
            let vanished = steps.map { (leavingPlayer ? $0.player : $0.opponent).battleVanished == true }
            #expect(vanished[..<page].allSatisfy { !$0 } && vanished[page...].allSatisfy { $0 } && steps.count > page + 1)
            #expect(steps.allSatisfy { (leavingPlayer ? $0.opponent : $0.player).battleVanished == nil })
            #expect(player.battleVanished == nil && battle.wild.battleVanished == nil)
        }
    }

    @Test func trainerTeleportFailsButConsumesItsOwnPP() throws {
        var player = try pokemon("Abra", level: 30, move: 100)
        let pp = player.moves[0].pp
        var battle = BattleState(wild: try pokemon("Magikarp", level: 5, move: 150), log: "")
        battle.gym = .init(gymId: "boulder", remainingOpponents: [], opponentCount: 1)
        battle.localRandomState = 1
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.playerConditions?["escaped"] == nil)
        #expect(player.moves[0].pp == pp - 1)
        #expect(battle.log.contains("그러나 실패했다!"))
        #expect(battle.log.contains("잉어킹의 튀어오르기!"))
    }

    @Test func trappingBlocksTeleportButRunAwayBypassesTrapping() throws {
        for condition in ["trap", "ingrain"] {
            var player = try pokemon("Abra", level: 30, move: 100)
            var battle = BattleState(wild: try pokemon("Magikarp", level: 5, move: 150), log: "")
            battle.playerConditions = [condition: 2]; battle.localRandomState = 1
            LocalCombat.turn(player: &player, battle: &battle, slot: 0)
            #expect(battle.playerConditions?["escaped"] == nil)
            let ability = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == "run-away" })
            player.ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: 63, slot: 1, abilityId: ability.id, identifier: ability.identifier, displayName: ability.displayName, supported: true)
            LocalCombat.turn(player: &player, battle: &battle, slot: 0)
            #expect(battle.playerConditions?["escaped"] == 1)
        }
    }

    @Test func wildOpponentCanTeleportBeforePlayerAttacks() throws {
        var player = try pokemon("Magikarp", level: 5, move: 150)
        let pp = player.moves[0].pp
        var battle = BattleState(wild: try pokemon("Abra", level: 30, move: 100), log: "")
        battle.localRandomState = 1
        LocalCombat.turn(player: &player, battle: &battle, slot: 0)
        #expect(battle.opponentConditions?["escaped"] == 1)
        #expect(player.moves[0].pp == pp)
    }
}
