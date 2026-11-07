import Testing
@testable import PetPresentation

struct BattleExperienceTimelineTests {
    @Test func scrollsThroughLevelBoundaryAndSettles() {
        let timeline = BattleExperienceTimeline(initial: 590, final: 620)
        #expect(timeline.fraction(at: 0) == 0.9)
        #expect(timeline.value(at: timeline.duration) == 620)
        #expect(timeline.fraction(at: timeline.duration) == 0.2)
        #expect(timeline.fraction(at: -1) == 0.9)
    }
    @Test func maximumLevelHasEmptyRail() {
        let timeline = BattleExperienceTimeline(initial: 9990, final: 10000)
        #expect(timeline.fraction(at: timeline.duration) == 0)
    }
}
