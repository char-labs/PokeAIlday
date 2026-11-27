import PetDomain

extension InventoryItem {
    var effectDescription: String {
        let description = gameDescription ?? localizedEffectDescription
        // The original text only describes the scale; this app opens the move relearner from the bag.
        guard self == .heartScale else { return description }
        return description + " " + L10n.t("포켓몬에게 사용하면 잊은 기술이나 지금 레벨까지 배울 수 있었던 기술을 1개 떠올린다.")
    }

    var shopUsageDescription: String {
        switch self {
        case .fireStone, .waterStone, .thunderStone, .leafStone, .moonStone:
            L10n.t("{item|으로/로} 특정 포켓몬을 진화시킨다.", ["item": displayName])
        case .pokeBall: L10n.t("야생 포켓몬과의 배틀에서 사용하는 기본 포획 볼.")
        case .greatBall: L10n.t("야생 배틀에서 사용한다. 몬스터볼보다 잡기 쉽다.")
        case .ultraBall: L10n.t("야생 배틀에서 사용한다. 슈퍼볼보다 잡기 쉽다.")
        case .ppUp: L10n.t("배틀 밖에서 기술 1개의 최대 PP를 늘린다.")
        default: localizedEffectDescription
        }
    }

    private var localizedEffectDescription: String {
        if let hp = healingAmount {
            return hp == .max ? L10n.t("포켓몬 1마리의 HP를 모두 회복한다.") : L10n.t("포켓몬 1마리의 HP를 {hp} 회복한다.", ["hp": "\(hp)"])
        }
        if let pp = ppRestoreAmount {
            return pp == .max ? L10n.t("포켓몬이 배운 기술 1개의 PP를 모두 회복한다.") : L10n.t("포켓몬이 배운 기술 1개의 PP를 {pp} 회복한다.", ["pp": "\(pp)"])
        }
        switch self {
        case .masterBall: return L10n.t("어떤 야생 포켓몬이든 반드시 잡는다.")
        case .pokeBall, .greatBall, .ultraBall: return L10n.t("야생 포켓몬을 잡기 위한 볼. 야생 포켓몬과의 배틀에서 사용한다.")
        case .antidote: return L10n.t("포켓몬 1마리의 독 상태를 치료한다.")
        case .burnHeal: return L10n.t("포켓몬 1마리의 화상 상태를 치료한다.")
        case .iceHeal: return L10n.t("포켓몬 1마리의 얼음 상태를 치료한다.")
        case .awakening: return L10n.t("잠든 포켓몬 1마리를 깨운다.")
        case .paralyzeHeal: return L10n.t("포켓몬 1마리의 마비 상태를 치료한다.")
        case .fullHeal: return L10n.t("포켓몬 1마리의 상태 이상을 모두 치료한다.")
        case .revive: return L10n.t("기절한 포켓몬 1마리를 회복시키고 HP를 절반 회복한다.")
        case .revivalHerb: return L10n.t("기절한 포켓몬 1마리의 HP를 모두 회복하는 쓴 약초.")
        case .ppUp: return L10n.t("포켓몬이 배운 기술 1개의 최대 PP를 늘린다.")
        case .fireStone, .waterStone, .thunderStone, .leafStone, .moonStone:
            return L10n.t("특정 포켓몬의 진화에 쓰이는 돌.")
        case .heartScale: return L10n.t("매우 드문 하트 모양의 예쁜 비늘. 무지개색으로 희미하게 빛난다.")
        default: return displayName
        }
    }
}
