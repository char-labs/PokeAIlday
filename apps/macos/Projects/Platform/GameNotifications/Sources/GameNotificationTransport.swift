import Foundation

public struct GameNotice: Equatable, Sendable {
    public let id: String
    public let title: String
    public let body: String
    public init(id: String, title: String, body: String) { self.id = id; self.title = title; self.body = body }
}
public enum GameNotificationPermission: String, Sendable { case notDetermined, allowed, denied }
@MainActor
public protocol GameNotificationTransport: AnyObject {
    func permission() async -> GameNotificationPermission
    func requestPermission() async throws -> Bool
    func deliver(_ notice: GameNotice) async throws
    func remove(ids: [String])
}
