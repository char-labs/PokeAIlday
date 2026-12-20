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
        case .fireStone, .waterStone, .thunderStone, .leafStone, .moonStone, .sunStone:
            L10n.t("{item|으로/로} 특정 포켓몬을 진화시킨다.", ["item": displayName])
        case .pokeBall: L10n.t("야생 포켓몬과의 배틀에서 사용하는 기본 포획 볼.")
        case .greatBall: L10n.t("야생 배틀에서 사용한다. 몬스터볼보다 잡기 쉽다.")
        case .ultraBall: L10n.t("야생 배틀에서 사용한다. 슈퍼볼보다 잡기 쉽다.")
        case .ppUp: L10n.t("배틀 밖에서 기술 1개의 최대 PP를 늘린다.")
        default: localizedEffectDescription
        }
    }

    private var localizedEffectDescription: String {
        if self == .fullRestore { return L10n.t("포켓몬 1마리의 HP를 모두 회복하고 상태 이상을 치료한다.") }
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
        case .fireStone, .waterStone, .thunderStone, .leafStone, .moonStone, .sunStone:
            return L10n.t("특정 포켓몬의 진화에 쓰이는 돌.")
        case .heartScale: return L10n.t("매우 드문 하트 모양의 예쁜 비늘. 무지개색으로 희미하게 빛난다.")

        // Battle Frontier exchange prizes: the HGSS descriptions, shortened (English is the original text).
        case .hpUp: return L10n.t("포켓몬 1마리의 HP 기초 포인트를 올리는 영양 드링크.")
        case .protein: return L10n.t("포켓몬 1마리의 공격 기초 포인트를 올리는 영양 드링크.")
        case .iron: return L10n.t("포켓몬 1마리의 방어 기초 포인트를 올리는 영양 드링크.")
        case .calcium: return L10n.t("포켓몬 1마리의 특수공격 기초 포인트를 올리는 영양 드링크.")
        case .zinc: return L10n.t("포켓몬 1마리의 특수방어 기초 포인트를 올리는 영양 드링크.")
        case .carbos: return L10n.t("포켓몬 1마리의 스피드 기초 포인트를 올리는 영양 드링크.")
        case .expShare: return L10n.t("지니게 하는 도구. 배틀에 나가지 않아도 경험치를 나눠 받는다.")
        case .focusSash: return L10n.t("지니게 하는 도구. HP가 가득할 때 기절할 공격을 받아도 1번은 HP 1로 버틴다.")
        case .focusBand: return L10n.t("지니게 하는 도구. 기절할 공격을 받아도 가끔 HP 1로 버틴다.")
        case .choiceBand: return L10n.t("지니게 하는 도구. 공격이 오르지만 같은 기술밖에 쓸 수 없다.")
        case .choiceScarf: return L10n.t("지니게 하는 도구. 스피드가 오르지만 같은 기술밖에 쓸 수 없다.")
        case .scopeLens: return L10n.t("지니게 하는 도구. 기술이 급소에 맞기 쉬워진다.")
        case .muscleBand: return L10n.t("지니게 하는 도구. 물리 기술의 위력이 조금 오른다.")
        case .brightPowder: return L10n.t("지니게 하는 도구. 눈부신 빛으로 상대의 명중률을 낮춘다.")
        case .whiteHerb: return L10n.t("지니게 하는 도구. 떨어진 능력을 1번 원래대로 되돌린다.")
        case .powerHerb: return L10n.t("지니게 하는 도구. 모으는 턴이 필요한 기술을 1번 바로 쓸 수 있다.")
        case .toxicOrb: return L10n.t("지니게 하는 도구. 배틀 중에 지닌 포켓몬을 맹독 상태로 만든다.")
        case .flameOrb: return L10n.t("지니게 하는 도구. 배틀 중에 지닌 포켓몬을 화상 상태로 만든다.")
        case .leftovers: return L10n.t("지니게 하는 도구. 배틀 중 매 턴 HP가 조금씩 회복된다.")
        case .lifeOrb: return L10n.t("지니게 하는 도구. 기술의 위력이 오르지만 공격할 때마다 HP가 줄어든다.")
        case .choiceSpecs: return L10n.t("지니게 하는 도구. 특수공격이 오르지만 같은 기술밖에 쓸 수 없다.")
        case .expertBelt: return L10n.t("지니게 하는 도구. 효과가 굉장한 기술의 위력이 조금 오른다.")
        case .quickClaw: return L10n.t("지니게 하는 도구. 가끔 먼저 행동할 수 있다.")
        case .shellBell: return L10n.t("지니게 하는 도구. 상대에게 데미지를 줄 때마다 HP가 조금 회복된다.")
        case .wiseGlasses: return L10n.t("지니게 하는 도구. 특수 기술의 위력이 조금 오른다.")
        case .mentalHerb: return L10n.t("지니게 하는 도구. 헤롱헤롱 상태를 1번 치료한다.")
        case .kingsRock: return L10n.t("지니게 하는 도구. 공격해서 데미지를 주면 상대가 풀죽을 때가 있다.")
        case .metalCoat: return L10n.t("지니게 하는 도구. 강철타입 기술의 위력이 올라가는 특수한 금속막.")
        case .dragonScale: return L10n.t("매우 단단한 비늘. 드래곤타입 포켓몬이 지니고 있을 때가 있다.")
        case .upGrade: return L10n.t("갖가지 데이터가 가득 든 투명한 장치. 실프주식회사에서 만들었다.")
        case .cheriBerry: return L10n.t("지니게 하면 마비 상태를 치료한다.")
        case .chestoBerry: return L10n.t("지니게 하면 잠듦 상태를 치료한다.")
        case .pechaBerry: return L10n.t("지니게 하면 독 상태를 치료한다.")
        case .rawstBerry: return L10n.t("지니게 하면 화상 상태를 치료한다.")
        case .aspearBerry: return L10n.t("지니게 하면 얼음 상태를 치료한다.")
        case .leppaBerry: return L10n.t("지니게 하면 PP가 다 된 기술 1개의 PP를 10 회복한다.")
        case .oranBerry: return L10n.t("지니게 하면 HP가 줄었을 때 HP를 10 회복한다.")
        case .lumBerry: return L10n.t("지니게 하면 상태 이상을 모두 치료한다.")
        case .sitrusBerry: return L10n.t("지니게 하면 HP가 줄었을 때 HP를 조금 회복한다.")
        default: return displayName
        }
    }
}
