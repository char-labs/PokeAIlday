import PetDomain

/// Used when no project token is configured (tests, local and CI builds).
@MainActor
final class DisabledAnalyticsRecorder: AnalyticsRecorder {
    func identify(_ profile: AnalyticsProfile) {}
    func record(_ event: AnalyticsEvent) {}
}
