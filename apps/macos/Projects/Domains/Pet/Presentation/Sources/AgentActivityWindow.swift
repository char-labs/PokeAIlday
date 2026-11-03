import Foundation

public struct AgentActivityWindow: Sendable {
    private let duration: TimeInterval
    private var activeUntil: Date?

    public init(duration: TimeInterval = 4) {
        self.duration = duration
    }

    public mutating func record(newlyObservedTokens: Int, at date: Date = Date()) {
        guard newlyObservedTokens > 0 else { return }
        activeUntil = date.addingTimeInterval(duration)
    }

    public func isActive(at date: Date = Date()) -> Bool {
        guard let activeUntil else { return false }
        return date < activeUntil
    }
}
