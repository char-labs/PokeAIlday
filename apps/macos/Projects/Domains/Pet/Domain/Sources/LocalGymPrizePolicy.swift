/// HGSS CalcPrizeMoney/sPrizeMoneyTbl at e1d5a4606640e31c44d36714ad0b5cdd9c8763fd.
/// Uses the existing Red/Blue party's last member; no money-up item multiplier.
public enum LocalGymPrizePolicy {
    public static func amount(for badge: GymBadge) -> Int {
        guard let last = GymLeaderParty.party(for: badge).members.last else { return 0 }
        // Koga is ELITE_FOUR_KOGA (30); Giovanni is ROCKET_BOSS (45), not Blue (40).
        let trainerClassFactor = badge == .earth ? 45 : 30
        return last.level * 4 * trainerClassFactor
    }

    public static func technicalMachine(for badge: GymBadge) -> InventoryItem {
        switch badge {
        case .boulder: .tm80
        case .cascade: .tm03
        case .thunder: .tm34
        case .rainbow: .tm19
        case .soul: .tm06
        case .marsh: .tm29
        case .volcano: .tm50
        case .earth: .tm26
        }
    }
}
