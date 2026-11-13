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
        case .boulder: L10n.t("그레이배지")
        case .cascade: L10n.t("블루배지")
        case .thunder: L10n.t("오렌지배지")
        case .rainbow: L10n.t("레인보우배지")
        case .soul: L10n.t("핑크배지")
        case .marsh: L10n.t("골드배지")
        case .volcano: L10n.t("크림슨배지")
        case .earth: L10n.t("그린배지")
        }
    }

    /// The badge name without the "Badge" suffix, for compact badge-case labels.
    public var shortName: String {
        switch self {
        case .boulder: L10n.t("그레이")
        case .cascade: L10n.t("블루")
        case .thunder: L10n.t("오렌지")
        case .rainbow: L10n.t("레인보우")
        case .soul: L10n.t("핑크")
        case .marsh: L10n.t("골드")
        case .volcano: L10n.t("크림슨")
        case .earth: L10n.t("그린")
        }
    }

    public var leaderName: String {
        switch self {
        case .boulder: L10n.t("웅")
        case .cascade: L10n.t("이슬")
        case .thunder: L10n.t("마티스")
        case .rainbow: L10n.t("민화")
        case .soul: L10n.t("독수")
        case .marsh: L10n.t("초련")
        case .volcano: L10n.t("강연")
        case .earth: L10n.t("비주기")
        }
    }

    /// Short localized acknowledgements; not a transcription of the Korean game script.
    public var victoryDialogue: String {
        switch self {
        case .boulder: L10n.t("웅: 내 단단한 방어를 이겨 냈구나. 이 배지를 받아!")
        case .cascade: L10n.t("이슬: 멋진 배틀이었어! 네 실력을 인정할게.")
        case .thunder: L10n.t("마티스: 훌륭한 승부였다! 너의 실력을 증명했군!")
        case .rainbow: L10n.t("민화: 정말 훌륭하시네요. 이 배지를 받아 주세요.")
        case .soul: L10n.t("독수: 나의 기술을 뛰어넘다니! 자네의 실력을 인정하지.")
        case .marsh: L10n.t("초련: 네 힘은 내 예상을 뛰어넘었어. 이 배지는 네 것이야.")
        case .volcano: L10n.t("강연: 뜨거운 승부였구나! 이 배지를 받아라!")
        case .earth: L10n.t("비주기: 훌륭하다. 나를 이긴 증거로 이 배지를 주지.")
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
