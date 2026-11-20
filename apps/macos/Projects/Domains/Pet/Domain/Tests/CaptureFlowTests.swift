import Foundation
import Testing
@testable import PetDomain

struct CaptureFlowTests {
    @Test func fourRollsMatchCalculatedProbabilityAcrossSeeds() {
        var counts = Array(repeating: 0, count: 5)
        let trials = 20_000
        for seed in 0..<trials {
            let result = CapturePolicy.resolve(currentHP: 1, maxHP: 30, baseCatchRate: 45, ball: .greatBall, status: .poison, seed: String(seed))
            counts[result.shakes] += 1
            #expect(result.success == (result.shakes == 4))
        }
        let probability = CapturePolicy.chance(currentHP: 1, maxHP: 30, baseCatchRate: 45, ball: .greatBall, status: .poison)
        #expect(abs(Double(counts[4]) / Double(trials) - probability) < 0.015)
        #expect(counts.allSatisfy { $0 > 100 })
    }

    private func game(seed: UInt64, guaranteed: Bool = false) throws -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        var foe = GamePokemon(species: "Rattata", level: 5)
        var random = LocalBattleRandom(state: 1)
        foe.refreshLocalStats(random: &random)
        foe.hp = guaranteed ? 1 : foe.maxHP
        if guaranteed { foe.status = .sleep }
        foe.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 150 })]
        var battle = BattleState(wild: foe, log: "")
        battle.localRandomState = seed
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func captureReceiptOwnsBallOutcomeAndExactlyOneFailureTurn() throws {
        var outcomes = Set<Int>()
        for seed in 0..<150 {
            var game = try game(seed: UInt64(seed))
            let before = game.inventory.quantity(of: .pokeBall)
            var pages: [LocalBattleStep] = []
            game.performLocalCommand(.capture(ball: .pokeBall)) { pages.append($0) }
            let attempt = try #require(pages.first?.capture)
            #expect(attempt.ball == .pokeBall)
            #expect(attempt.initialPartyCount == 1)
            #expect(game.inventory.quantity(of: .pokeBall) == before - 1)
            #expect(pages[1].message == CaptureDialogue.result(attempt.result, pokemon: "Rattata"))
            #expect(pages.filter { $0.message == pages[1].message }.count == 1)
            #expect(pages[1].opponentCaptured == attempt.result.success)
            outcomes.insert(attempt.result.shakes)
            if attempt.result.success {
                #expect(game.battle == nil)
                #expect(game.pokemon.count == 2)
                #expect(pages.count == 3)
            } else {
                #expect(game.battle?.wild.moves[0].pp == 39)
                #expect(pages.filter { $0.move?.moveId == 150 }.count == 1)
            }
        }
        #expect(outcomes == Set(0...4))
    }

    @Test func verifiedKoreanSuccessUsesCaughtVerbFromOriginalVideo() {
        let result = CapturePolicy.resolve(currentHP: 1, maxHP: 30, baseCatchRate: 255, ball: .pokeBall, status: .sleep, seed: "source-copy")
        #expect(CaptureDialogue.result(result, pokemon: "Rattata") == "신난다!\n꼬렛을 붙잡았다!")
        #expect(CaptureDialogue.use(.pokeBall) == "몬스터볼을 썼다!")
    }

    @Test func guaranteedCaptureDoesNotAllowOpponentAction() throws {
        var game = try game(seed: 1, guaranteed: true)
        var pages: [LocalBattleStep] = []
        game.performLocalCommand(.capture(ball: .pokeBall)) { pages.append($0) }
        #expect(pages.first?.capture?.result.success == true)
        #expect(pages.first?.capture?.result.shakes == 4)
        #expect(pages.count == 3)
        #expect(game.battle == nil)
    }

    @Test func wildCaptureCapsWallet() throws {
        var game = try game(seed: 1, guaranteed: true)
        game.money = 999_950

        game.performLocalCommand(.capture(ball: .pokeBall))

        #expect(game.battle == nil)
        #expect(game.pokemon.count == 2)
        #expect(game.money == 999_999)
    }

    @Test func wildVictoryAndCapturePayTwentyPerWildLevel() throws {
        var won = try game(seed: 1)
        let wonLevel = try #require(won.battle?.wild.progression.profile.level)
        let beforeWin = won.money
        won.battle?.wild.hp = 0
        won.finishLocalTurn(now: Date()) { _ in }
        #expect(won.money - beforeWin == max(50, wonLevel * 20))

        var caught = try game(seed: 1, guaranteed: true)
        let caughtLevel = try #require(caught.battle?.wild.progression.profile.level)
        let beforeCapture = caught.money
        caught.performLocalCommand(.capture(ball: .pokeBall))
        #expect(caught.money - beforeCapture == max(50, caughtLevel * 20))
    }

    @Test func wildVictoryCapsWalletIncludingPayDay() throws {
        var game = try game(seed: 1)
        game.money = 999_890
        game.battle?.wild.hp = 0
        game.battle?.playerConditions = ["pay-day-money": 150]

        game.finishLocalTurn(now: Date()) { _ in }

        #expect(game.battle == nil)
        #expect(game.money == 999_999)
    }

    @Test func forcedSwitchAndGymDoNotConsumeBallOrEmitCapture() throws {
        var game = try game(seed: 1)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        var battle = try #require(json["battle"] as? [String: Any])
        battle["pendingPlayerSwitch"] = "fainted"
        json["battle"] = battle
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let before = game
        var pages: [LocalBattleStep] = []
        game.performLocalCommand(.capture(ball: .pokeBall)) { pages.append($0) }
        #expect(game == before)
        #expect(pages.isEmpty)
        #expect(game.throwBall(.pokeBall) == nil)
        #expect(game == before)
        var gym = TrainerGame()
        gym.chooseLocalStarter("Bulbasaur", seed: 1)
        gym.performLocalCommand(.startGym(.boulder))
        let stock = gym.inventory.quantity(of: .pokeBall)
        gym.performLocalCommand(.capture(ball: .pokeBall)) { pages.append($0) }
        #expect(pages.isEmpty)
        #expect(gym.throwBall(.pokeBall) == nil)
        #expect(gym.inventory.quantity(of: .pokeBall) == stock)
    }
}
