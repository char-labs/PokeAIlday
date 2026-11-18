import Foundation
import ServiceManagement

/// Opens the pet at login without asking (user decision 2026-11-18): registered once, as soon as the player
/// has a starter. macOS announces the new login item itself, and turning it off in System Settings sticks
/// because the app never registers again.
enum LoginItem {
    static let attemptedKey = "login-item-registration-attempted"

    /// `register` returns the resulting status code; it runs only on the first eligible call.
    static func registerOnce(hasStarter: Bool, eligible: Bool, defaults: UserDefaults,
                             register: () -> String) -> AnalyticsEvent? {
        guard hasStarter, eligible, !defaults.bool(forKey: attemptedKey) else { return nil }
        defaults.set(true, forKey: attemptedKey)
        return AnalyticsEvent(name: "login_item_registered", properties: ["loginItemStatus": .string(register())])
    }

    static func registerMainApp() -> String {
        let service = SMAppService.mainApp
        do { try service.register() } catch { return service.status == .requiresApproval ? "requiresApproval" : "failed" }
        switch service.status {
        case .enabled: return "enabled"
        case .requiresApproval: return "requiresApproval"
        default: return "failed"
        }
    }
}
