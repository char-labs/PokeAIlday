import Foundation
import Testing
@testable import PetDomain

struct LocalBattleLifecycleCompletionTests {
    private func pokemon(_ species: String = "Mew", moves: [Int]) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: 50)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random, initialIVs: Array(repeating: 15, count: 6), initialNature: "hardy")
        pet.ability = nil
        pet.moves = try moves.map { id in
            var move = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id })
            move.pp = 2
            return move
        }
        return pet
    }

    private func ability(_ identifier: String) throws -> GameAbility {
        let entry = try #require(LocalBattleCatalog.abilities.abilities.first { $0.identifier == identifier })
        return GameAbility(catalogVersion: "local-abilities-v1", dexNumber: 151, slot: 1, abilityId: entry.id,
            identifier: identifier, displayName: entry.displayName, supported: true)
    }

    private func battle(_ opponent: GamePokemon, own: [String:Int] = [:], other: [String:Int] = [:]) -> BattleState {
        var current = BattleState(wild: opponent, log: "")
        current.playerConditions = own; current.opponentConditions = other; current.localRandomState = 1
        return current
    }

    private func game(_ player: GamePokemon, battle: BattleState) throws -> TrainerGame {
        let encoder = JSONEncoder()
        var json = try #require(JSONSerialization.jsonObject(with: encoder.encode(TrainerGame())) as? [String:Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: encoder.encode([player]))
        json["activeID"] = player.id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: encoder.encode(battle))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func runAwayUsesEffectiveNaturalCureBeforeRestoringBattleForm() throws {
        var copied = try pokemon(moves: [150]); copied.status = .paralysis
        copied.beginTemporaryBattleForm()
        var copiedGame = try game(copied, battle: battle(try pokemon("Snorlax", moves: [150]), own: ["ability-override": 30]))
        copiedGame.performLocalCommand(.runAway)
        #expect(copiedGame.active?.status == nil)
        #expect(copiedGame.active?.temporaryBattleForm == nil)
        #expect(copiedGame.active?.ability == nil)

        var suppressed = try pokemon(moves: [150]); suppressed.status = .paralysis
        suppressed.ability = try ability("natural-cure")
        var suppressedGame = try game(suppressed, battle: battle(try pokemon("Snorlax", moves: [150]), own: ["ability-suppressed": 1]))
        suppressedGame.performLocalCommand(.runAway)
        #expect(suppressedGame.active?.status == .paralysis)
        #expect(suppressedGame.active?.ability?.identifier == "natural-cure")
    }

    @Test func mimicThenTransformPreservesBothOriginalPPCostsAfterCleanup() throws {
        let player = try pokemon(moves: [102, 144])
        var trainer = try game(player, battle: battle(try pokemon("Snorlax", moves: [150]), other: ["last-used-move": 150]))
        trainer.performLocalCommand(.strike(slot: 0))
        #expect(trainer.active?.moves.first?.moveId == 150)
        trainer.performLocalCommand(.strike(slot: 1))
        #expect(trainer.active?.battleAppearanceName == "Snorlax")
        trainer.performLocalCommand(.runAway)
        #expect(trainer.active?.moves.map(\.moveId) == [102, 144])
        #expect(trainer.active?.moves.map(\.pp) == [1, 1])
    }

    @Test(arguments: [false, true]) func tauntedStatusOnlyPartyUsesStruggleWithoutSpendingOriginalPP(staleContinuation: Bool) throws {
        let player = try pokemon(moves: [14, 150])
        let opponent = try pokemon("Snorlax", moves: [150])
        let available = LocalBattleMoveAvailability.moves(pokemon: player, opponent: opponent, conditions: ["taunt": 4], opponentConditions: [:])
        #expect(available.allSatisfy { $0.supported == false })
        var conditions = ["taunt": 4]
        if staleContinuation {
            conditions["locked-slot"] = -1
            conditions["charging-slot"] = 99
        }
        var trainer = try game(player, battle: battle(opponent, own: conditions))
        var pages: [LocalBattleStep] = []
        trainer.performLocalCommand(.strike(slot: nil)) { pages.append($0) }
        let notice = try #require(pages.firstIndex { $0.message.contains("쓸 수 있는 기술이 없다") })
        let move = try #require(pages.firstIndex { $0.playerActs && $0.move?.moveId == 165 && $0.playsMoveAnimation })
        #expect(notice < move)
        #expect(trainer.active?.moves.map(\.pp) == [2, 2])
    }

    @Test func micleAccuracyFlagSurvivesCertainStatusMoveThenIsConsumedByTackle() throws {
        var player = try pokemon(moves: [14, 33])
        var current = battle(try pokemon("Snorlax", moves: [150]), own: ["micle-berry": 1])
        LocalCombat.turn(player: &player, battle: &current, slot: 0)
        #expect(current.playerConditions?["micle-berry"] == 1)
        LocalCombat.turn(player: &player, battle: &current, slot: 1)
        #expect(current.playerConditions?["micle-berry"] == nil)
        #expect(player.moves.map(\.pp) == [1, 1])
    }

    @Test func explosionFaintsUserThroughProtectButDampPreventsSelfKO() throws {
        var exploding = try pokemon(moves: [153])
        let protected = try pokemon("Snorlax", moves: [182])
        var guarded = battle(protected)
        LocalCombat.turn(player: &exploding, battle: &guarded, slot: 0)
        #expect(exploding.hp == 0)
        #expect(guarded.wild.hp == protected.hp)

        var stopped = try pokemon(moves: [153])
        var damp = try pokemon("Snorlax", moves: [150]); damp.ability = try ability("damp")
        var wet = battle(damp)
        LocalCombat.turn(player: &stopped, battle: &wet, slot: 0)
        #expect(stopped.hp == stopped.maxHP)
        #expect(wet.wild.hp == damp.hp)
        #expect(stopped.moves[0].pp == 1)
    }
}
