import Foundation

public enum GymBadge: String, CaseIterable, Codable, Sendable, Identifiable {
    case boulder
    case cascade
    case thunder
    case rainbow
    case soul
    case marsh
    case volcano
    case earth

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .boulder: "Boulder Badge"
        case .cascade: "Cascade Badge"
        case .thunder: "Thunder Badge"
        case .rainbow: "Rainbow Badge"
        case .soul: "Soul Badge"
        case .marsh: "Marsh Badge"
        case .volcano: "Volcano Badge"
        case .earth: "Earth Badge"
        }
    }

    public var leaderName: String {
        switch self {
        case .boulder: "Brock"
        case .cascade: "Misty"
        case .thunder: "Lt. Surge"
        case .rainbow: "Erika"
        case .soul: "Koga"
        case .marsh: "Sabrina"
        case .volcano: "Blaine"
        case .earth: "Giovanni"
        }
    }

    public var symbolName: String {
        switch self {
        case .boulder: "mountain.2.fill"
        case .cascade: "drop.fill"
        case .thunder: "bolt.fill"
        case .rainbow: "rainbow"
        case .soul: "sparkles"
        case .marsh: "circle.hexagongrid.fill"
        case .volcano: "flame.fill"
        case .earth: "globe.americas.fill"
        }
    }

    public static func next(after tier: Int) -> GymBadge? {
        allCases.indices.contains(tier) ? allCases[tier] : nil
    }
}

public struct EarnedGymBadge: Codable, Equatable, Sendable, Identifiable {
    public let badge: GymBadge
    public let earnedAt: Date

    public var id: GymBadge { badge }

    public init(badge: GymBadge, earnedAt: Date) {
        self.badge = badge
        self.earnedAt = earnedAt
    }
}
