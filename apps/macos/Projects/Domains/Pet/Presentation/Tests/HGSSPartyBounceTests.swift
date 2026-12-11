import SwiftUI
import Testing
@testable import PetPresentation

struct HGSSPartyBounceTests {
    @Test func selectedHealthyIconAlternatesAtPixelAlignedPositions() {
        #expect(HGSSPartyBounce.offset(at: 0.05, selected: true, hp: 40, maximumHP: 40, hasStatus: false, reduceMotion: false) == -6)
        #expect(HGSSPartyBounce.offset(at: 0.25, selected: true, hp: 40, maximumHP: 40, hasStatus: false, reduceMotion: false) == 2)
        #expect(HGSSPartyBounce.offset(at: 0.45, selected: true, hp: 40, maximumHP: 40, hasStatus: false, reduceMotion: false) == -6)
    }
    @Test func inactiveAndAccessibilityStatesStayAtRest() {
        for (selected, hp, status, reduced) in [(false, 40, false, false), (true, 0, false, false),
                                               (true, 40, true, false), (true, 40, false, true)] {
            #expect(HGSSPartyBounce.offset(at: 0.25, selected: selected, hp: hp, maximumHP: 40,
                hasStatus: status, reduceMotion: reduced) == 0)
        }
    }
    @Test func lowHealthSlowsBounce() {
        #expect(HGSSPartyBounce.offset(at: 0.25, selected: true, hp: 8, maximumHP: 40, hasStatus: false, reduceMotion: false) == -6)
        #expect(HGSSPartyBounce.offset(at: 0.45, selected: true, hp: 8, maximumHP: 40, hasStatus: false, reduceMotion: false) == 2)
    }
    /// Present-day dates, where `n * halfCycle` rounds below the boundary it names.
    @Test(arguments: [(40, 0.2), (16, 0.3), (8, 0.4)])
    func timelineRedrawsOnlyWhenTheBounceFlips(hp: Int, halfCycle: TimeInterval) {
        let start = Date(timeIntervalSinceReferenceDate: 818_640_000.0123)
        let frames = Array(HGSSPartyBounce.timeline(hp: hp, maximumHP: 40).entries(from: start, mode: .normal).prefix(400))
        #expect(frames[0] <= start && start.timeIntervalSince(frames[0]) < halfCycle)
        for (frame, next) in zip(frames, frames.dropFirst()) {
            #expect(abs(next.timeIntervalSince(frame) - halfCycle) < 1e-6)
            let shown = HGSSPartyBounce.frameOffset(at: frame, hp: hp, maximumHP: 40)
            #expect(shown != HGSSPartyBounce.frameOffset(at: next, hp: hp, maximumHP: 40))
            for progress in [0.1, 0.9] {
                #expect(shown == HGSSPartyBounce.offset(at: frame.timeIntervalSinceReferenceDate + halfCycle * progress,
                    selected: true, hp: hp, maximumHP: 40, hasStatus: false, reduceMotion: false))
            }
        }
    }
}
