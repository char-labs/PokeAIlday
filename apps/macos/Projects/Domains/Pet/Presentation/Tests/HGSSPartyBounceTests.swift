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
}
