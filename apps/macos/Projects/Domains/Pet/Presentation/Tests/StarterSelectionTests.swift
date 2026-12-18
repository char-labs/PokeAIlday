import SwiftUI
import Testing
@testable import PetPresentation

struct StarterSelectionTests {
    @Test func readinessAndReentryPreserveOnlyCandidate() {
        var state = StarterSelectionState(johto: false)
        state.move(to: 2)
        state.preview(at: 10)
        #expect(!state.canConfirm(at: 10.499))
        #expect(!state.canConfirm(at: .infinity))
        #expect(state.canConfirm(at: 10.5))
        state.moveConfirmation(to: 1)
        state.reopen()
        #expect(state.index == 2)
        #expect(state.phase == .choosing)
        #expect(state.confirmationIndex == 0)
        #expect(!state.canConfirm(at: 11))
        state.preview(at: 20)
        #expect(!state.canConfirm(at: 20.1))
        #expect(state.confirm(at: 20.5) == "Squirtle")
        #expect(!state.canConfirm(at: 21))
    }

    @Test func revealHasFiniteStepsAndRespectsReducedMotion() {
        #expect(StarterSceneReveal<EmptyView>.visibleHeight(elapsed: -1, reducedMotion: false) == 0)
        #expect(StarterSceneReveal<EmptyView>.visibleHeight(elapsed: 0.15, reducedMotion: false) == 142)
        #expect(StarterSceneReveal<EmptyView>.visibleHeight(elapsed: 0.31, reducedMotion: false) == 284)
        #expect(StarterSceneReveal<EmptyView>.visibleHeight(elapsed: 100, reducedMotion: false) == 284)
        #expect(StarterSceneReveal<EmptyView>.visibleHeight(elapsed: 0, reducedMotion: true) == 284)
    }

    @Test func selectionRequiresPreviewAndOneDeliberateConfirmation() {
        var state = StarterSelectionState(johto: false)
        #expect(state.confirm(at: 10) == nil)
        state.move(to: 2)
        state.preview(at: 10)
        state.move(to: 0)
        #expect(state.candidate.species == "Squirtle")
        #expect(state.confirm(at: 10.1) == nil)
        #expect(state.confirm(at: 10.5) == "Squirtle")
        #expect(state.confirm(at: 11) == nil)
        state.rejected()
        #expect(state.phase == .preview)
        state.back()
        #expect(state.phase == .choosing)
        #expect(state.index == 2)
    }

    @Test func cancelNeverCommitsAndCursorStopsAtEdges() {
        var state = StarterSelectionState(johto: false)
        state.move(to: -1)
        #expect(state.index == 0)
        state.move(to: 99)
        #expect(state.index == 2)
        state.preview(at: 1)
        state.back()
        #expect(state.confirm(at: 2) == nil)
        state = StarterSelectionState(johto: false)
        #expect(state.phase == .choosing)
    }

    @Test func onlySelectedBallMovesAndReducedMotionIsStatic() {
        for elapsed in [0.0, 0.1, 0.2, 0.6, 1.2, 4.3] {
            #expect(StarterBallMotion.frame(elapsed: elapsed, selected: false, reducedMotion: false).tilt == 0)
            #expect(StarterBallMotion.frame(elapsed: elapsed, selected: true, reducedMotion: true).lift == 0)
        }
        #expect(StarterBallMotion.frame(elapsed: 0.2, selected: true, reducedMotion: false).tilt != 0)
        #expect(StarterBallMotion.frame(elapsed: .infinity, selected: true, reducedMotion: false).tilt == 0)
    }
}
