import Foundation
import Testing
@testable import PetDomain
@testable import PetPresentation

/// Spec 2026-12-16-battle-hp-display-mismatch-analytics.
struct BattleShownHPCheckTests {
    private func pokemon(hp: Int) -> (GamePokemon, GamePokemon) {
        var player = GamePokemon(species: "Bulbasaur", level: 5)
        var random = LocalBattleRandom(state: 1)
        player.refreshLocalStats(random: &random)
        player.hp = hp
        let opponent = GamePokemon(species: "Voltorb", level: 6)
        return (player, opponent)
    }

    private func hit(_ player: GamePokemon, _ opponent: GamePokemon, from start: Int) -> LocalBattleStep {
        var hurt = player
        hurt.hp = max(0, start - 3)
        return LocalBattleStep(player: hurt, opponent: opponent, message: "야생 찌리리공의 몸통박치기!",
                               initialPlayerHP: start, initialOpponentHP: opponent.hp, playerActs: false)
    }

    @Test func aFullHUDBeforeAHitFromTheRealHPIsReportedOnce() throws {
        let (player, opponent) = pokemon(hp: 9)
        var full = player
        full.hp = player.maxHP
        var check = BattleShownHPCheck()
        check.note(BattleAnimationFrame(player: full, opponent: opponent), step: nil, source: .entrance)
        let page = hit(player, opponent, from: 9)
        // The page's own first frame already draws its start HP; the HUD before it is what counts.
        check.note(BattleAnimationFrame(player: player, opponent: opponent), step: page.id, source: .page)
        let taken = check.takeMismatch(at: page)
        let mismatch = try #require(taken)
        #expect(mismatch == .init(shownHP: player.maxHP, startHP: 9, maxHP: player.maxHP, source: .entrance))
        let again = check.takeMismatch(at: hit(player, opponent, from: 9))
        #expect(again == nil)
    }

    @Test func matchingHiddenAndExperienceHUDsAreNotReported() {
        let (player, opponent) = pokemon(hp: 9)
        var check = BattleShownHPCheck()
        check.note(BattleAnimationFrame(player: player, opponent: opponent), step: nil, source: .idle)
        var taken = check.takeMismatch(at: hit(player, opponent, from: 9))
        #expect(taken == nil)

        var full = player
        full.hp = player.maxHP
        var hidden = BattleAnimationFrame(player: full, opponent: opponent)
        hidden.playerHUDX = 256
        check.note(hidden, step: nil, source: .entrance)
        taken = check.takeMismatch(at: hit(player, opponent, from: 9))
        #expect(taken == nil)

        check.note(BattleAnimationFrame(player: full, opponent: opponent), step: nil, source: .idle)
        let award = LocalBattleStep(player: player, opponent: opponent, message: "경험치", initialPlayerHP: 9,
                                    experienceAward: BattleExperienceAward(pokemonID: player.id, rawExperience: 20, initialNormalizedExperience: 500,
                                        finalNormalizedExperience: 520, initialLevel: 5, finalLevel: 5))
        taken = check.takeMismatch(at: award)
        #expect(taken == nil)
    }
}
