import Foundation

public struct GameNotice: Equatable, Sendable {
    public let id: String
    public let title: String
    public let body: String
    /// A local wall-clock weekday and time. A nil schedule delivers immediately.
    public let weekly: DateComponents?
    /// Seconds from now for a one-time notice; ignored when `weekly` is set.
    public let after: TimeInterval?
    public init(id: String, title: String, body: String, weekly: DateComponents? = nil, after: TimeInterval? = nil) {
        self.id = id; self.title = title; self.body = body; self.weekly = weekly; self.after = after
    }
}
public enum GameNotificationPermission: String, Sendable { case notDetermined, allowed, denied }
@MainActor
public protocol GameNotificationTransport: AnyObject {
    func permission() async -> GameNotificationPermission
    func requestPermission() async throws -> Bool
    func deliver(_ notice: GameNotice) async throws
    func remove(ids: [String])
}
