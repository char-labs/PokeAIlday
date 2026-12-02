import PetDomain
import Testing
@testable import PetPresentation

@MainActor struct LocalMoveTimelineTests {
    private let tackle = GameMove(name: "Tackle", power: 40, pp: 35, maxPP: 35, moveId: 33, type: "normal", damageClass: "physical")

    private func step(move: GameMove?, opponentFrom: Int = 30, to: Int = 12, substitute: Bool? = nil) -> LocalBattleStep {
        let player = GamePokemon(species: "Bulbasaur", level: 10)
        var opponent = GamePokemon(species: "Rattata", level: 8)
        opponent.hp = to
        return LocalBattleStep(player: player, opponent: opponent, message: "", initialPlayerHP: player.hp,
            initialOpponentHP: opponentFrom, move: move, initialOpponentSubstitute: substitute)
    }

    @Test func hpOnlyPageScrollsForEighteenTicks() throws {
        let timeline = try #require(LocalMoveTimeline(step: step(move: nil), original: nil, reducedMotion: false))
        #expect(timeline.duration == 18)
        #expect(timeline.frame(at: 0).opponent.hp == 30)
        #expect(timeline.frame(at: 18).opponent.hp == 12)
    }

    @Test func genericMoveAnnouncesBeforeHPScrolls() throws {
        let timeline = try #require(LocalMoveTimeline(step: step(move: tackle), original: nil, reducedMotion: false))
        #expect(timeline.duration == 48)
        #expect(timeline.frame(at: 30).opponent.hp == 30)
        #expect(timeline.frame(at: 48).opponent.hp == 12)
    }

    @Test func substituteKeepsItsEarlierStateUntilTheEffectEnds() throws {
        let page = step(move: tackle, substitute: true)
        let timeline = try #require(LocalMoveTimeline(step: page, original: nil, reducedMotion: false))
        #expect(timeline.frame(at: 29).opponent.battleSubstitute == true)
        #expect(timeline.frame(at: 30).opponent.battleSubstitute == page.opponent.battleSubstitute)
    }

    @Test func reducedMotionKeepsTheAttackerStill() throws {
        let timeline = try #require(LocalMoveTimeline(step: step(move: tackle), original: nil, reducedMotion: true))
        #expect((0...timeline.duration).allSatisfy { timeline.frame(at: $0).playerX == 0 })
    }

    @Test func pageWithoutMoveOrHPChangePlaysNothing() {
        let page = step(move: nil, opponentFrom: 12, to: 12)
        #expect(!LocalMoveTimeline.plays(page))
        #expect(LocalMoveTimeline(step: page, original: nil, reducedMotion: false) == nil)
    }
}
