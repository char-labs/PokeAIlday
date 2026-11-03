import Foundation
import Testing
@testable import PetPresentation

struct AgentActivityWindowTests {
    @Test func becomesActiveForFourSecondsAfterPositiveUsage() {
        let now = Date(timeIntervalSinceReferenceDate: 1_000)
        var window = AgentActivityWindow()

        window.record(newlyObservedTokens: 12, at: now)

        #expect(window.isActive(at: now.addingTimeInterval(3.99)))
        #expect(!window.isActive(at: now.addingTimeInterval(4)))
    }

    @Test func ignoresZeroUsage() {
        let now = Date(timeIntervalSinceReferenceDate: 1_000)
        var window = AgentActivityWindow()

        window.record(newlyObservedTokens: 0, at: now)

        #expect(!window.isActive(at: now))
    }
}
