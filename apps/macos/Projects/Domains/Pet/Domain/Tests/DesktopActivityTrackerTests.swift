import Foundation
import Testing
@testable import PetDomain

struct DesktopActivityTrackerTests {
    @Test func observationsIgnoreIdleGapsSwitchingAndCliOverlap() {
        var tracker = DesktopActivityTracker()
        let start = Date(timeIntervalSince1970: 1000)
        func sample(_ seconds: Double, idle: Double = 0, cli: Bool = false, bundle: String = "com.openai.chat") {
            tracker.observe(bundleID: bundle, idleSeconds: idle, sessionActive: true, cliObserved: cli,
                now: start.addingTimeInterval(seconds))
        }
        sample(0); sample(2); sample(4)
        let first = tracker.consumeSeconds(); #expect(tracker.isActive && first == 4)
        sample(6, idle: 61)
        let idle = tracker.consumeSeconds(); #expect(!tracker.isActive && idle == 0)
        sample(8); sample(10, cli: true); sample(12)
        let suppressed = tracker.consumeSeconds(); #expect(tracker.isActive && suppressed == 0)
        sample(140); let gap = tracker.consumeSeconds(); #expect(gap == 0)
        sample(142); let resumed = tracker.consumeSeconds(); #expect(resumed == 2)
        sample(144, bundle: "com.apple.Safari"); #expect(!tracker.isActive)
        sample(146, bundle: "com.openai.codex")
        #expect(tracker.isActive && tracker.provider == "chatgpt")
        tracker.observe(bundleID: "com.openai.codex", idleSeconds: 0, sessionActive: false,
            cliObserved: false, now: start.addingTimeInterval(148))
        #expect(!tracker.isActive)
        tracker.reset(); let reset = tracker.consumeSeconds(); #expect(reset == 0)
    }
}
