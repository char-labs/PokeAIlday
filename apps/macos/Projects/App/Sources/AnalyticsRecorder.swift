import Foundation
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
    private static let migrationKey = "analytics-device-migration-v1"
    private(set) var userID: String?
    private var pendingMigration: UserDefaults?

    init(userID: String?, productionDefaults: UserDefaults? = nil) {
        self.userID = userID
        if let productionDefaults, !productionDefaults.bool(forKey: Self.migrationKey) {
            pendingMigration = productionDefaults
        }
    }

    mutating func select(_ next: String, reset: () -> Void, identify: (String, (() -> Void)?) -> Void) {
        let migration = pendingMigration
        pendingMigration = nil
        // Older SDK state can still pair this profile with another profile's device ID.
        if let userID, userID != next || migration != nil { reset() }
        identify(next, migration.map { defaults in
            { defaults.set(true, forKey: Self.migrationKey) }
        })
        userID = next
    }
}
