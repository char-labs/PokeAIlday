import Testing
@testable import PetDomain

struct LocalConfusionFeedbackTests {
    private func pokemon(move id: Int) throws -> GamePokemon {
        var pet = GamePokemon(species: "Snorlax", level: 50)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id })]
        return pet
    }

    @Test(arguments: [true, false]) func confusionCheckPrecedesMoveOrSelfDamage(isPlayer: Bool) throws {
        var sawMove = false, sawSelfHit = false
        for seed in 1...30 {
            var player = try pokemon(move: 150)
            var battle = BattleState(wild: try pokemon(move: 150), log: "")
            battle.playerConditions = ["ability-entered": 1, "confusion": isPlayer ? 3 : 0]
            battle.opponentConditions = ["ability-entered": 1, "confusion": isPlayer ? 0 : 3]
            battle.localRandomState = UInt64(seed)
            var steps: [LocalBattleStep] = []
            LocalCombat.turn(player: &player, battle: &battle, slot: 0) { steps.append($0) }
            let index = try #require(steps.firstIndex { $0.confusion?.phase == .active && $0.confusion?.isPlayer == isPlayer })
            let check = steps[index]
            #expect(check.move == nil)
            // msg_0197_00150-152 break after the name: one window, two lines.
            #expect(check.message.hasSuffix("\n혼란에 빠져 있다!") && check.message.split(separator: "\n").count == 2)
            #expect(check.initialPlayerHP == nil || check.initialPlayerHP == check.player.hp)
            #expect(check.initialOpponentHP == nil || check.initialOpponentHP == check.opponent.hp)
            let following = try #require(steps.dropFirst(index + 1).first)
            if following.confusion?.phase == .selfHit {
                sawSelfHit = true
                #expect(following.message == "영문도 모른 채\n자신을 공격했다!")
                #expect(following.move == nil)
                if isPlayer { #expect((following.initialPlayerHP ?? 0) > following.player.hp) }
                else { #expect((following.initialOpponentHP ?? 0) > following.opponent.hp) }
            } else {
                sawMove = true
                #expect(following.move?.moveId == 150)
            }
        }
        #expect(sawMove && sawSelfHit)
    }

    @Test func inflictionRejectionAndRecoveryHaveDistinctReceipts() throws {
        var player = try pokemon(move: 109)
        var battle = BattleState(wild: try pokemon(move: 150), log: "")
        battle.localRandomState = 1
        battle.playerConditions = ["planned-move": 109, "ability-entered": 1]
        var steps: [LocalBattleStep] = []
        LocalCombat.playerAfterOpponentSwitch(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(steps.filter { $0.confusion?.phase == .inflicted }.count == 1)
        #expect(steps.first { $0.confusion != nil }?.confusion?.isPlayer == false)
        steps = []
        battle.playerConditions = ["planned-move": 109, "ability-entered": 1]
        LocalCombat.playerAfterOpponentSwitch(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(!steps.contains { $0.confusion != nil })
        battle.playerConditions = ["confusion": 1, "ability-entered": 1, "planned-move": 150]
        player.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 })]
        steps = []
        LocalCombat.playerAfterOpponentSwitch(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(steps.contains { $0.message.contains("혼란에서 벗어났다") })
        #expect(!steps.contains { $0.confusion != nil })
    }

    @Test func rampageCompletionEmitsOwnInflictionAndFlinchSkipsTheCheck() throws {
        var player = try pokemon(move: 37)
        var battle = BattleState(wild: try pokemon(move: 150), log: "")
        battle.localRandomState = 1
        battle.playerConditions = ["planned-move": 37, "ability-entered": 1,
            "rampage-turns": 1, "locked-slot": 0, "locked-move": 37]
        var steps: [LocalBattleStep] = []
        LocalCombat.playerAfterOpponentSwitch(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(steps.contains { $0.confusion == .init(isPlayer: true, phase: .inflicted) })
        var conditions = ["confusion": 3, "flinch": 1]
        var random = LocalBattleRandom(state: 1)
        var logs: [String] = []
        var checks = 0
        #expect(!LocalMoveEffects.canAct(&player, conditions: &conditions, random: &random, logs: &logs,
            onConfusion: { _ in checks += 1 }))
        #expect(checks == 0 && conditions["confusion"] == 3)
    }

    @Test func selfHitKOIsNotVisibleOnTheEarlierConfusionPage() throws {
        var found = false
        for seed in 1...20 {
            var player = try pokemon(move: 150)
            player.hp = 1
            var battle = BattleState(wild: try pokemon(move: 150), log: "")
            battle.localRandomState = UInt64(seed)
            battle.playerConditions = ["planned-move": 150, "ability-entered": 1, "confusion": 3]
            var steps: [LocalBattleStep] = []
            LocalCombat.playerAfterOpponentSwitch(player: &player, battle: &battle, slot: 0) { steps.append($0) }
            guard player.hp == 0 else { continue }
            found = true
            let check = try #require(steps.first { $0.confusion?.phase == .active })
            #expect(check.player.hp == 1)
            let damage = try #require(steps.first { $0.confusion?.phase == .selfHit })
            #expect(damage.initialPlayerHP == 1 && damage.player.hp == 0)
            #expect(damage.move == nil)
            break
        }
        #expect(found)
    }


    @Test func dislikedBerryConfusionUsesTheSameInflictionReceipt() throws {
        var player = try pokemon(move: 365)
        let stats = try #require(player.serverStats)
        player.serverStats = .init(catalogVersion: stats.catalogVersion, dexNumber: stats.dexNumber,
            ivs: stats.ivs, nature: "bold", values: stats.values, captureRate: stats.captureRate)
        var target = try pokemon(move: 150)
        target.heldItem = "figy-berry"
        var battle = BattleState(wild: target, log: "")
        battle.localRandomState = 1
        battle.playerConditions = ["planned-move": 365, "ability-entered": 1]
        var steps: [LocalBattleStep] = []
        LocalCombat.playerAfterOpponentSwitch(player: &player, battle: &battle, slot: 0) { steps.append($0) }
        #expect(battle.playerConditions?["confusion"] != nil)
        #expect(steps.filter { $0.confusion == .init(isPlayer: true, phase: .inflicted) }.count == 1)
    }

}
