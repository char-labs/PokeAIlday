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
