import Foundation
import Testing
@testable import PetDomain

struct TrainerGameForcedActionTests {
    private func fixture(moveID: Int, conditions: [String: Int], pp: Int = 0) throws -> TrainerGame {
        var player = GamePokemon(species: "Charizard", level: 30), opponent = GamePokemon(species: "Snorlax", level: 100)
        var random = LocalBattleRandom(state: 1)
        player.refreshLocalStats(random: &random); opponent.refreshLocalStats(random: &random)
        player.ability = nil; opponent.ability = nil
        var move = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == moveID }); move.pp = pp
        let splash = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 })
        player.moves = [splash, move]; opponent.moves = [splash]
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = 1; battle.playerStages = ["accuracy": 6, "speed": 6]; battle.opponentStages = ["speed": -6]
        battle.playerConditions = conditions.merging(["ability-entered": 1]) { current, _ in current }
        battle.opponentConditions = ["ability-entered": 1]
        var base = TrainerGame(); base.chooseLocalStarter("Bulbasaur", seed: 1)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([player]))
        json["activeID"] = player.id.uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test(arguments: [13, 76, 91, 130, 143, 291, 340])
    func chargedAttackUsesStoredOneBasedSlotAtZeroPPThenClearsIt(moveID: Int) throws {
        var game = try fixture(moveID: moveID, conditions: ["charging-slot": 2, "charging-move": moveID])
        let pp = game.active!.moves.map(\.pp)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: -1)) { steps.append($0) }
        #expect(steps.contains { $0.playerActs && $0.move?.moveId == moveID })
        #expect(game.active?.moves.map(\.pp) == pp)
        #expect(game.battle?.wild.moves[0].pp == 39)
        #expect(game.battle?.playerConditions?["charging-slot"] == nil)
        #expect(game.battle?.playerConditions?["charging-move"] == nil)
        #expect(LocalBattleMoveAvailability.forcedAction(pokemon: game.active!, conditions: game.battle!.playerConditions ?? [:]) == nil)
    }

    /// subscript_0013_ChargedTurnVanish hides a Fly/Dig/Dive/Bounce/Shadow Force user after its charge until the strike;
    /// a charge that cannot strike shows it again (subscript_0287_VanishOff). Solar Beam's charge never hides it.
    @Test(arguments: [91, 291, 340, 76])
    func semiInvulnerableChargeHidesThePictureUntilTheStrike(moveID: Int) throws {
        let hides = moveID != 76
        var game = try fixture(moveID: moveID, conditions: [:], pp: 10)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: 1)) { steps.append($0) }
        #expect(game.active?.battleVanished == (hides ? true : nil))
        #expect(steps.contains { $0.playerActs && $0.move?.moveId == moveID && $0.player.battleVanished == (hides ? true : nil) })
        #expect(steps.last?.player.battleVanished == (hides ? true : nil))
        steps = []
        game.performLocalCommand(.strike(slot: -1)) { steps.append($0) }
        #expect(game.active?.battleVanished == nil)
        #expect(steps.allSatisfy { $0.player.battleVanished == nil })

        var interrupted = try fixture(moveID: moveID, conditions: [:], pp: 10)
        interrupted.performLocalCommand(.strike(slot: 1))
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(interrupted)) as? [String: Any])
        var party = try #require(json["pokemon"] as? [[String: Any]]); party[0]["status"] = "sleep"; json["pokemon"] = party
        var battle = try #require(json["battle"] as? [String: Any]); var conditions = try #require(battle["playerConditions"] as? [String: Int])
        conditions["sleep"] = 3; battle["playerConditions"] = conditions; json["battle"] = battle
        interrupted = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        interrupted.performLocalCommand(.strike(slot: -1))
        #expect(interrupted.active?.battleVanished == nil)
    }

    /// The charge turn sets BATTLE_STATUS_NO_ATTACK_MESSAGE: no "used" line, the animation plays on an empty page,
    /// then the move_script's buffered line (msg_0197 226, 229, 232, 214).
    @Test(arguments: [(91, "땅속으로 파고들었다!"), (291, "물속에 몸을 숨겼다!"), (340, "높이 뛰어올랐다!"), (76, "빛을 흡수했다!")])
    func chargeTurnShowsItsOwnLineAfterTheAnimation(moveID: Int, line: String) throws {
        var game = try fixture(moveID: moveID, conditions: [:], pp: 10)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: 1)) { steps.append($0) }
        let own = Array(steps.prefix { $0.playerActs })
        #expect(own.count >= 2)
        #expect(own.first?.message == "" && own.first?.move?.moveId == moveID && own.first?.playsMoveAnimation == true)
        #expect(own.dropFirst().first?.message.hasSuffix(line) == true)
    }

    /// A strike that misses an underground target plays no animation, so the user stays hidden on every page of its
    /// action; ov12_0224E130 shows it (subscript_0287_VanishOff) once the action ends.
    @Test func missedStrikeKeepsItsUserHiddenUntilTheActionEnds() throws {
        var game = try fixture(moveID: 91, conditions: ["charging-slot": 2, "charging-move": 91], pp: 10)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        var party = try #require(json["pokemon"] as? [[String: Any]]); party[0]["battleVanished"] = true; json["pokemon"] = party
        var battle = try #require(json["battle"] as? [String: Any])
        battle["opponentConditions"] = ["ability-entered": 1, "charging-move": 91]; json["battle"] = battle
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: -1)) { steps.append($0) }
        let own = steps.prefix { $0.playerActs }
        #expect(own.contains { $0.message.contains("빗나갔다") })
        #expect(own.allSatisfy { $0.player.battleVanished == true })
        #expect(game.active?.battleVanished == nil)
    }

    @Test(arguments: [205, 253])
    func continuingRolloutAndUproarUseLockedMoveAndEndWithoutAnotherPPSpend(moveID: Int) throws {
        let key = moveID == 205 ? "rollout-count" : "uproar-turns"
        var game = try fixture(moveID: moveID, conditions: [key: moveID == 205 ? 4 : 1, "locked-slot": 1, "locked-move": moveID])
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: -1)) { steps.append($0) }
        #expect(steps.contains { $0.playerActs && $0.move?.moveId == moveID })
        #expect(game.active?.moves.map(\.pp) == [40, 0])
        #expect(game.battle?.wild.moves[0].pp == 39)
        #expect(game.battle?.playerConditions?["locked-slot"] == nil)
        #expect(LocalBattleMoveAvailability.forcedAction(pokemon: game.active!, conditions: game.battle!.playerConditions ?? [:]) == nil)
    }

    @Test(arguments: [63, 416]) func rechargeSkipsPlayerMoveAndPPButLetsOpponentActOnce(moveID: Int) throws {
        var game = try fixture(moveID: moveID, conditions: ["recharge": 1])
        let hp = game.active!.hp
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: -1)) { steps.append($0) }
        #expect(!steps.contains { $0.playerActs && $0.move != nil })
        #expect(steps.contains { $0.message.contains("움직일 수 없다") })
        #expect(game.active?.moves.map(\.pp) == [40, 0] && game.active?.hp == hp)
        #expect(game.battle?.wild.moves[0].pp == 39 && game.battle?.playerConditions?["recharge"] == nil)
        #expect(LocalBattleMoveAvailability.forcedAction(pokemon: game.active!, conditions: game.battle!.playerConditions ?? [:]) == nil)
    }

    @Test func ordinaryZeroPPSelectionIsStillRejectedAndInterruptedChargeReturnsToNormal() throws {
        var game = try fixture(moveID: 91, conditions: [:])
        game.performLocalCommand(.strike(slot: 1))
        #expect(game.message == "이 기술은 현재 사용할 수 없습니다.")
        #expect(game.battle?.wild.moves[0].pp == 40)
        game = try fixture(moveID: 91, conditions: ["charging-slot": 2, "charging-move": 91, "sleep": 3])
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        var party = try #require(json["pokemon"] as? [[String: Any]]); party[0]["status"] = "sleep"; json["pokemon"] = party
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: -1)) { steps.append($0) }
        #expect(!steps.contains { $0.playerActs && $0.move != nil })
        #expect(game.battle?.playerConditions?["charging-slot"] == nil)
    }
}
