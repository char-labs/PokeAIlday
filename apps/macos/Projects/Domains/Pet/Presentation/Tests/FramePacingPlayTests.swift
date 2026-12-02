import Foundation
import Testing
@testable import PetPresentation

@MainActor struct FramePacingPlayTests {
    @Test func playsEveryTickInOrder() async {
        var ticks: [Int] = []
        let done = await FramePacing.play(last: 3, nanoseconds: 20_000_000) { ticks.append($0) }
        #expect(done)
        #expect(ticks.first == 0 && ticks.last == 3 && ticks == ticks.sorted())
    }

    @Test func slowDrawingDropsTicksButDrawsTheLast() async {
        var ticks: [Int] = []
        let done = await FramePacing.play(last: 20, nanoseconds: 1_000_000) {
            ticks.append($0)
            Thread.sleep(forTimeInterval: 0.05)
        }
        #expect(done)
        #expect(ticks == [0, 20])
    }

    @Test func cancelledPlaybackReportsFalse() async {
        let task = Task { @MainActor in await FramePacing.play(last: 1_000, nanoseconds: 20_000_000) { _ in } }
        task.cancel()
        #expect(await task.value == false)
    }
}
