import Foundation

/// One product analytics event. Properties are limited to scalar values so that free-form
/// payloads (logs, prompts, paths, save JSON) cannot be attached by accident.
struct AnalyticsEvent: Equatable, Sendable {
    enum Value: Equatable, Sendable {
        case string(String)
        case int(Int)
        case double(Double)
        case bool(Bool)
    }

    let name: String
    let properties: [String: Value]
    /// Sent as `$insert_id`; a resend of the same event reuses it.
    let eventID: UUID
    /// Original occurrence time, preserved across offline queueing.
    let occurredAt: Date

    init(name: String, properties: [String: Value] = [:], eventID: UUID = UUID(), occurredAt: Date = Date()) {
        self.name = name
        self.properties = properties
        self.eventID = eventID
        self.occurredAt = occurredAt
    }
}
