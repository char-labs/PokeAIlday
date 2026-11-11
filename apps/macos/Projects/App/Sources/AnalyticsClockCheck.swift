import Foundation

/// Flags events whose time runs backwards by more than the allowed skew (plan D5).
/// The last event time is kept across launches, so a clock set back while the app was closed is caught too.
struct AnalyticsClockCheck {
    static let allowedBackwardSkew: TimeInterval = 5 * 60
    private(set) var lastEventTime: Date?

    init(lastEventTime: Date?) { self.lastEventTime = lastEventTime }

    /// Returns true when `time` is more than five minutes earlier than the latest event seen.
    mutating func isAnomalous(_ time: Date) -> Bool {
        defer { lastEventTime = max(lastEventTime ?? time, time) }
        guard let lastEventTime else { return false }
        return lastEventTime.timeIntervalSince(time) > Self.allowedBackwardSkew
    }
}
