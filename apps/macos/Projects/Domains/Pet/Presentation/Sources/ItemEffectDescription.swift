import PetDomain

extension InventoryItem {
    var effectDescription: String {
        if let hp = healingAmount {
            return hp == .max ? "포켓몬 1마리의 HP를 모두 회복한다." : "포켓몬 1마리의 HP를 \(hp) 회복한다."
        }
        if let pp = ppRestoreAmount {
            return pp == .max ? "포켓몬이 배운 기술 1개의 PP를 모두 회복한다." : "포켓몬이 배운 기술 1개의 PP를 \(pp) 회복한다."
        }
        switch self {
        case .pokeBall, .greatBall, .ultraBall: return "야생 포켓몬을 잡기 위한 볼. 야생 포켓몬과의 배틀에서 사용한다."
        case .antidote: return "포켓몬 1마리의 독 상태를 치료한다."
        case .burnHeal: return "포켓몬 1마리의 화상 상태를 치료한다."
        case .iceHeal: return "포켓몬 1마리의 얼음 상태를 치료한다."
        case .awakening: return "잠든 포켓몬 1마리를 깨운다."
        case .paralyzeHeal: return "포켓몬 1마리의 마비 상태를 치료한다."
        case .fullHeal: return "포켓몬 1마리의 상태 이상을 모두 치료한다."
        case .revive: return "기절한 포켓몬 1마리를 회복시키고 HP를 절반 회복한다."
        case .revivalHerb: return "기절한 포켓몬 1마리의 HP를 모두 회복하는 쓴 약초."
        case .ppUp: return "포켓몬이 배운 기술 1개의 최대 PP를 늘린다."
        default: return displayName
        }
    }
}
