import Foundation

/// Fixed-rate timelines are paced by the wall clock: a frame whose display time is already over is
/// dropped, so a frame that takes too long to draw never slows the animation down.
enum FramePacing {
    /// Whether `tick`'s slot (`nanoseconds` long, counted from `start`) has fully elapsed. The last
    /// frame is never dropped, so every timeline ends on its final state.
    static func passed(_ tick: Int, last: Int, clock: ContinuousClock, start: ContinuousClock.Instant, nanoseconds: Int64) -> Bool {
        tick < last && clock.now >= start.advanced(by: .nanoseconds(Int64(tick + 1) * nanoseconds))
    }
}
