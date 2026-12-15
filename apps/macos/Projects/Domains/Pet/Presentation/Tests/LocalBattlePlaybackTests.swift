import Foundation
import PetDomain
import Testing
@testable import PetPresentation

@MainActor struct LocalBattlePlaybackTests {
    private let frame = BattleAnimationFrame(player: GamePokemon(species: "Bulbasaur", level: 5),
                                             opponent: GamePokemon(species: "Rattata", level: 3))

    @Test func beginForgetsTheEarlierCompletedPage() {
        var playback = LocalBattlePlayback()
        let first = UUID(), second = UUID()
        playback.begin(first)
        playback.complete(first)
        playback.begin(second)
        #expect(playback.completedStepID == nil)
        #expect(playback.stepID == second)
    }

    @Test func frameShowsOnlyForItsOwnPage() {
        var playback = LocalBattlePlayback()
        let page = UUID()
        playback.begin(page)
        playback.frame = frame
        #expect(playback.frame(for: page) != nil)
        #expect(playback.frame(for: UUID()) == nil)
        #expect(playback.frame(for: nil) == nil)
    }

    @Test func clearKeepsThePageIDs() {
        var playback = LocalBattlePlayback()
        let page = UUID()
        playback.begin(page)
        playback.complete(page)
        playback.frame = frame
        playback.isBusy = true
        playback.clear()
        #expect(playback.frame == nil && !playback.isBusy)
        #expect(playback.stepID == page && playback.completedStepID == page)
    }
}
