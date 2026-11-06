import Foundation
import PetDomain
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
    @Test func terminalSwitchKeepsCliDanceWhileCompanionCreditIsSuppressed() {
        let now = Date(timeIntervalSince1970: 1000)
        var window = AgentActivityWindow()
        var desktop = DesktopActivityTracker()
        desktop.observe(bundleID: "com.openai.chat", idleSeconds: 0, sessionActive: true, cliObserved: false, now: now)
        #expect(desktop.isActive || window.isActive(at: now))
        window.record(newlyObservedTokens: 3500, at: now.addingTimeInterval(2))
        desktop.observe(bundleID: "com.apple.Terminal", idleSeconds: 0, sessionActive: true,
            cliObserved: true, now: now.addingTimeInterval(2))
        #expect(!desktop.isActive)
        #expect(desktop.isActive || window.isActive(at: now.addingTimeInterval(3)))
        #expect(!window.isActive(at: now.addingTimeInterval(6)))
        desktop.observe(bundleID: "com.anthropic.claudefordesktop", idleSeconds: 0, sessionActive: true,
            cliObserved: false, now: now.addingTimeInterval(8))
        #expect(desktop.isActive)
        let seconds = desktop.consumeSeconds()
        #expect(seconds == 0)
    }
}
