import Foundation
import Testing

struct AnalyticsClockCheckTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func onlyABackwardJumpOverFiveMinutesIsFlagged() {
        var check = AnalyticsClockCheck(lastEventTime: start)

        let slightlyEarlier = check.isAnomalous(start.addingTimeInterval(-60))
        let muchEarlier = check.isAnomalous(start.addingTimeInterval(-600))
        let later = check.isAnomalous(start.addingTimeInterval(60))

        #expect(!slightlyEarlier)
        #expect(muchEarlier)
        #expect(!later)
        #expect(check.lastEventTime == start.addingTimeInterval(60))
    }

    @Test func firstEventIsNeverFlagged() {
        var check = AnalyticsClockCheck(lastEventTime: nil)

        let first = check.isAnomalous(start)

        #expect(!first)
        #expect(check.lastEventTime == start)
    }
}
