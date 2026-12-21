import AppKit
import Foundation
import UserNotifications

@MainActor
public final class SystemGameNotificationTransport: NSObject, GameNotificationTransport, UNUserNotificationCenterDelegate {
    public var onOpen: ((String) -> Void)?
    private let center: UNUserNotificationCenter
    public init(center: UNUserNotificationCenter = .current()) {
        self.center = center; super.init(); center.delegate = self
        // Remove notices from older builds whose body exposed the wild species name.
        center.removeDeliveredNotifications(withIdentifiers: ["wild-encounter"])
        center.removePendingNotificationRequests(withIdentifiers: ["wild-encounter"])
    }
    public func permission() async -> GameNotificationPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: .allowed
        case .denied: .denied
        default: .notDetermined
        }
    }
    public func requestPermission() async throws -> Bool { try await center.requestAuthorization(options: [.alert, .sound]) }
    public func deliver(_ notice: GameNotice) async throws {
        let content = UNMutableNotificationContent()
        content.title = notice.title; content.body = notice.body; content.sound = .default
        // Routing lives in app-private storage; no species or raw state is sent in userInfo.
        let trigger: UNNotificationTrigger? = notice.weekly.map { UNCalendarNotificationTrigger(dateMatching: $0, repeats: true) }
            ?? notice.after.map { UNTimeIntervalNotificationTrigger(timeInterval: max(1, $0), repeats: false) }
        try await center.add(UNNotificationRequest(identifier: notice.id, content: content, trigger: trigger))
    }
    public func remove(ids: [String]) { center.removeDeliveredNotifications(withIdentifiers: ids); center.removePendingNotificationRequests(withIdentifiers: ids) }
    public nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) { completionHandler([.banner, .sound, .list]) }
    public nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.identifier
        Task { @MainActor [weak self] in
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier { NSApp.activate(ignoringOtherApps: true); self?.onOpen?(id) }
            completionHandler()
        }
    }
}
