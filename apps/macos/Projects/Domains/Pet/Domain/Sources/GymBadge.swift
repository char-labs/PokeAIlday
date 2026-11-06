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
        case .boulder: "그레이배지"
        case .cascade: "블루배지"
        case .thunder: "오렌지배지"
        case .rainbow: "레인보우배지"
        case .soul: "핑크배지"
        case .marsh: "골드배지"
        case .volcano: "크림슨배지"
        case .earth: "그린배지"
        }
    }

    public var leaderName: String {
        switch self {
        case .boulder: "웅"
        case .cascade: "이슬"
        case .thunder: "마티스"
        case .rainbow: "민화"
        case .soul: "독수"
        case .marsh: "초련"
        case .volcano: "강연"
        case .earth: "비주기"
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
