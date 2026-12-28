import PetDomain

/// Product analytics boundary. Callers record only after the local save has succeeded,
/// and a recorder must never block or fail game commands.
@MainActor
protocol AnalyticsRecorder: AnyObject {
    func identify(_ profile: AnalyticsProfile)
    func record(_ event: AnalyticsEvent)
    /// Calls `completion` once the queue has stored every event recorded so far and tried to send them.
    func flush(completion: @escaping @Sendable () -> Void)
}

extension AnalyticsRecorder {
    func flush(completion: @escaping @Sendable () -> Void) { completion() }
}

/// The SDK changes its user ID asynchronously. Keep the last queued identity for subsequent calls.
struct AnalyticsIdentity {
    private(set) var userID: String?

    mutating func select(_ next: String, reset: () -> Void, identify: (String) -> Void) {
        if let userID, userID != next { reset() }
        identify(next)
        userID = next
    }
}
