import Foundation

/// Observations contain only application identity and idle duration, never input contents.
public struct DesktopActivityTracker: Sendable {
    public private(set) var isActive = false
    public private(set) var provider: String?
    private var previous: Date?
    private var accumulated: TimeInterval = 0
    private var cliUntil = Date.distantPast

    public init() {}

    public mutating func observe(bundleID: String?, idleSeconds: TimeInterval, sessionActive: Bool,
                                 cliObserved: Bool, now: Date) {
        if cliObserved { cliUntil = now.addingTimeInterval(120) }
        let next = ["com.anthropic.claudefordesktop": "claude-desktop", "com.openai.chat": "chatgpt", "com.openai.codex": "chatgpt"][bundleID ?? ""]
        let eligible = sessionActive && idleSeconds.isFinite && idleSeconds >= 0 && idleSeconds < 60 && next != nil
        let delta = previous.map { now.timeIntervalSince($0) } ?? 0
        if eligible && isActive && next == provider && delta > 0 && delta <= 5 && now >= cliUntil {
            accumulated = min(30, accumulated + delta)
        } else { accumulated = 0 }
        isActive = eligible
        provider = next
        previous = now
    }

    public mutating func consumeSeconds() -> Int {
        let value = Int(accumulated.rounded(.down))
        accumulated = 0
        return value
    }

    public mutating func reset() { previous = nil; accumulated = 0; isActive = false; provider = nil }
}
