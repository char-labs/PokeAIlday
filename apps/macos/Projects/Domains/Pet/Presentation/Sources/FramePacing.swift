import Foundation

/// Fixed-rate timelines are paced by the wall clock: a frame whose display time is already over is
/// dropped, so a frame that takes too long to draw never slows the animation down.
enum FramePacing {
    /// Whether `tick`'s slot (`nanoseconds` long, counted from `start`) has fully elapsed. The last
    /// frame is never dropped, so every timeline ends on its final state.
    static func passed(_ tick: Int, last: Int, clock: ContinuousClock, start: ContinuousClock.Instant, nanoseconds: Int64) -> Bool {
        tick < last && clock.now >= start.advanced(by: .nanoseconds(Int64(tick + 1) * nanoseconds))
    }

    /// Draws ticks `0...last`, each `nanoseconds` apart on the wall clock, dropping late ticks. Returns
    /// `false` when the task is cancelled before the last tick's slot ends.
    @MainActor static func play(last: Int, nanoseconds: Int64, draw: (Int) -> Void) async -> Bool {
        let clock = ContinuousClock()
        let start = clock.now
        for tick in 0...last {
            guard !Task.isCancelled else { return false }
            if passed(tick, last: last, clock: clock, start: start, nanoseconds: nanoseconds) { continue }
            draw(tick)
            do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * nanoseconds))) } catch { return false }
        }
        return true
    }
}
