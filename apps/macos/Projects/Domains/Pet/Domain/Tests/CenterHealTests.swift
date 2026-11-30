import Foundation
import Testing
@testable import PetDomain

/// Lounge Pokémon Center gauge (docs/specs/2026-11-30-lounge-v1.md). App rule, not from HGSS: the original
/// nurse heals every time (`scripts/pokecenter` heal script has no cooldown).
struct CenterHealTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    /// A party with one hurt Pokémon, healed once at `start`, tokens counted from `baseline`.
    private func game(baseline: Int = 1_000) -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        _ = game.applyTokens(baseline)
        game.pokemon[0].hp = 1
        #expect(game.healAtCenter(now: start) == .healed)
        game.pokemon[0].hp = 1
        return game
    }

    private func percent(_ game: TrainerGame, after seconds: TimeInterval) -> Int {
        Int((game.centerHealProgress(now: start.addingTimeInterval(seconds)) * 100).rounded(.down))
    }

    @Test func theFirstVisitIsFullAndFree() {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        game.pokemon[0].hp = 0
        game.pokemon[0].status = .poison
        let money = game.money
        game.pokemon[0].moves[0].pp = 0
        #expect(game.centerHealProgress(now: start) == 1)
        #expect(game.healAtCenter(now: start) == .healed)
        #expect(game.pokemon[0].hp == game.pokemon[0].maxHP)
        #expect(game.pokemon[0].status == nil)
        #expect(game.pokemon[0].moves[0].pp == game.pokemon[0].moves[0].maxPP)
        #expect(game.money == money)
        #expect(game.centerHealProgress(now: start) == 0)
    }

    @Test func timeAloneFillsTheGauge() {
        var game = game()
        #expect(percent(game, after: 28_799) == 99)
        #expect(!game.canHealAtCenter(now: start.addingTimeInterval(28_799)))
        #expect(game.healAtCenter(now: start.addingTimeInterval(28_799)) == .notReady)
        #expect(game.canHealAtCenter(now: start.addingTimeInterval(28_800)))
        #expect(game.healAtCenter(now: start.addingTimeInterval(28_801)) == .healed)
    }

    @Test func tokensAloneFillTheGauge() {
        var game = game()
        _ = game.applyTokens(1_000 + 1_499_999)
        #expect(percent(game, after: 0) == 99)
        #expect(!game.canHealAtCenter(now: start))
        _ = game.applyTokens(1_000 + 1_500_000)
        #expect(game.canHealAtCenter(now: start))
    }

    @Test func halfTimeAndHalfTokensShowHalfNotFull() {
        var game = game()
        _ = game.applyTokens(1_000 + 750_000)
        #expect(percent(game, after: 14_400) == 50)
        _ = game.applyTokens(1_000 + 1_200_000)
        #expect(percent(game, after: 6 * 3_600) == 80)
    }

    @Test func theSamePercentFromDifferentPathsLooksTheSame() {
        var byTokens = game()
        _ = byTokens.applyTokens(1_000 + 750_000)
        let byTime = game()
        #expect(percent(byTokens, after: 0) == percent(byTime, after: 14_400))
        #expect(byTokens.canHealAtCenter(now: start) == byTime.canHealAtCenter(now: start.addingTimeInterval(14_400)))
    }

    @Test func rescansAndRepeatedTotalsCountOnce() {
        var game = game()
        _ = game.applyTokens(1_000 + 750_000)
        _ = game.applyTokens(1_000 + 750_000) // The same total again.
        _ = game.applyTokens(1_000 + 100_000) // A rescan that reports less.
        #expect(percent(game, after: 0) == 50)
    }

    @Test func progressSurvivesASaveRoundTrip() throws {
        var game = game()
        _ = game.applyTokens(1_000 + 750_000)
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.centerHealProgress(now: start) == game.centerHealProgress(now: start))
    }

    @Test func savesFromBeforeTheLoungeCountTokensFromZero() throws {
        let game = game()
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json.removeValue(forKey: "centerHealTokens")
        let old = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.centerHealProgress(now: start) == 0)
        #expect(old.canHealAtCenter(now: start.addingTimeInterval(28_800)))
    }

    @Test func aHealthyPartyKeepsTheGauge() {
        var game = game()
        game.pokemon[0].hp = game.pokemon[0].maxHP
        let later = start.addingTimeInterval(28_800)
        #expect(game.healAtCenter(now: later) == .alreadyHealthy)
        #expect(game.canHealAtCenter(now: later))
        #expect(game.lastFreeRestAt == start)
    }
}
