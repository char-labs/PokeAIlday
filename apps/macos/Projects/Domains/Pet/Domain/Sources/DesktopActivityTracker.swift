import Foundation

/// Observations contain only application identity and idle duration, never input contents.
public struct DesktopActivityTracker: Sendable {
    private static let providers = [
        "com.anthropic.claudefordesktop": "claude-desktop",
        "com.openai.chat": "chatgpt",
        "com.openai.codex": "chatgpt",
    ]
    public private(set) var isActive = false
    public private(set) var provider: String?
    private var previous: Date?
    private var previousBundleID: String?
    private var accumulated: TimeInterval = 0
    private var cliUntil = Date.distantPast

    public init() {}

    public static func isActive(bundleID: String?, idleSeconds: TimeInterval, sessionActive: Bool) -> Bool {
        sessionActive && idleSeconds.isFinite && idleSeconds >= 0 && idleSeconds < 60
            && providers[bundleID ?? ""] != nil
    }

    public mutating func pauseAccrualForCLI(now: Date) {
        cliUntil = now.addingTimeInterval(120)
        accumulated = 0
    }

    public mutating func observe(bundleID: String?, idleSeconds: TimeInterval, sessionActive: Bool,
                                 cliObserved: Bool, now: Date) {
        if cliObserved { pauseAccrualForCLI(now: now) }
        let next = Self.providers[bundleID ?? ""]
        let eligible = Self.isActive(bundleID: bundleID, idleSeconds: idleSeconds, sessionActive: sessionActive)
        let delta = previous.map { now.timeIntervalSince($0) } ?? 0
        if eligible && isActive && bundleID == previousBundleID && delta > 0 && delta <= 5 && now >= cliUntil {
            accumulated = min(30, accumulated + min(delta, now.timeIntervalSince(cliUntil)))
        } else { accumulated = 0 }
        isActive = eligible
        provider = next
        previous = now
        previousBundleID = bundleID
    }

    public mutating func consumeSeconds() -> Int {
        let value = Int(accumulated.rounded(.down))
        accumulated -= TimeInterval(value)
        return value
    }

    public mutating func reset() { previous = nil; previousBundleID = nil; accumulated = 0; isActive = false; provider = nil }
}
