import Foundation

/// Johto stage 5 Task 4 (docs/plans/2026-12-18-johto-stage5-opponents.md, spec 2026-12-17-johto-generation item 6):
/// the Elite Four and Lance after the eighth Johto badge, one at a time, and Silver once a week from the first Kanto badge.
/// Wins are kept in `defeatedSpecialTrainers` and first battles in `metSpecialTrainers` with Green's and Red's.
public enum JohtoBoss: String, CaseIterable, Codable, Sendable {
    case will, koga, bruno, karen, lance, silver

    /// Challenge order; Lance opens after the four.
    public static let league: [JohtoBoss] = [.will, .koga, .bruno, .karen, .lance]

    public var name: String {
        switch self {
        case .will: L10n.t("일목")
        case .koga: L10n.t("독수")
        case .bruno: L10n.t("시바")
        case .karen: L10n.t("카렌")
        case .lance: L10n.t("목호")
        case .silver: L10n.t("실버")
        }
    }

    /// HGSS msg_0730 class names: Elite Four 87/88/89/112, Champion 86, Rival 23.
    public var className: String {
        switch self {
        case .lance: L10n.t("챔피언")
        case .silver: L10n.t("라이벌")
        default: L10n.t("사천왕")
        }
    }

    /// sPrizeMoneyTbl factors; the prize is the last member's level × 4 × this, as for gym leaders.
    var prizeFactor: Int {
        switch self {
        case .lance: 50
        case .silver: 16
        default: 30
        }
    }

    static func prize(lastLevel: Int, boss: JohtoBoss) -> Int { lastLevel * 4 * boss.prizeFactor }

    static func eliteParty(_ boss: JohtoBoss) -> [JohtoGym.Entry] {
        switch boss {
        case .will: // trainer 245
            [.init("Xatu", 58, "careful", 1, [369, 382, 109, 94], ivs: 30),
             .init("Jynx", 59, "quirky", 1, [3, 142, 8, 94], ivs: 30),
             .init("Exeggutor", 59, "bold", 1, [115, 95, 121, 94], ivs: 30),
             .init("Slowbro", 60, "bashful", 2, [174, 133, 352, 94], ivs: 30),
             .init("Xatu", 62, "modest", 2, [332, 466, 109, 94], item: "sitrus-berry", ivs: 30)]
        case .koga: // trainer 247
            [.init("Ariados", 60, "bashful", 2, [398, 169, 226, 202], ivs: 30),
             .init("Venomoth", 61, "docile", 2, [48, 16, 94, 92], ivs: 30),
             .init("Forretress", 62, "gentle", 2, [182, 129, 153, 390], ivs: 30),
             .init("Muk", 62, "naughty", 2, [107, 103, 441, 92], ivs: 30), // Black Sludge
             .init("Crobat", 64, "lax", 2, [104, 98, 17, 305], item: "sitrus-berry", ivs: 30)]
        case .bruno: // trainer 418
            [.init("Hitmontop", 61, "quirky", 2, [68, 98, 91, 167], ivs: 30),
             .init("Hitmonlee", 61, "hasty", 2, [207, 116, 136, 299], ivs: 30),
             .init("Hitmonchan", 61, "calm", 2, [9, 8, 7, 418], ivs: 30),
             .init("Onix", 62, "lax", 2, [225, 89, 201, 157], ivs: 30),
             .init("Machamp", 64, "mild", 2, [157, 193, 279, 238], item: "sitrus-berry", ivs: 30)]
        case .karen: // trainer 246
            [.init("Umbreon", 62, "modest", 1, [104, 109, 185, 371], ivs: 30),
             .init("Vileplume", 62, "docile", 1, [78, 51, 236, 80], ivs: 30),
             .init("Gengar", 63, "impish", 1, [122, 180, 411, 194], ivs: 30),
             .init("Murkrow", 63, "quirky", 2, [365, 18, 389, 185], ivs: 30),
             .init("Houndoom", 64, "docile", 2, [417, 399, 53, 242], item: "sitrus-berry", ivs: 30)]
        case .lance: // trainer 244
            [.init("Gyarados", 68, "bold", 1, [175, 406, 127, 423], ivs: 30),
             .init("Dragonite", 72, "naive", 1, [86, 407, 87, 63], ivs: 30),
             .init("Dragonite", 72, "naive", 1, [86, 407, 59, 63], ivs: 30),
             .init("Aerodactyl", 70, "lonely", 2, [332, 242, 157, 422], ivs: 30),
             .init("Charizard", 70, "sassy", 2, [421, 403, 337, 424], ivs: 30),
             .init("Dragonite", 75, "sassy", 2, [126, 219, 200, 63], item: "sitrus-berry", ivs: 30)]
        case .silver: []
        }
    }

    /// Rows: Silver's starter Grass, Fire, Water; columns: the six badge stages.
    static let silverParties: [[[JohtoGym.Entry]]] = [
        [ // trainers 1, 263, 288, 264, 285, 489
            [.init("Gastly", 14, "modest", 1, [], ivs: 3),
             .init("Zubat", 16, "brave", 1, [], ivs: 3),
             .init("Bayleef", 18, "serious", 1, [], ivs: 3)],
            [.init("Gastly", 20, "careful", 1, [122, 109, 212, 174], ivs: 9),
             .init("Magnemite", 18, "timid", 1, [86, 84, 48, 49], ivs: 9),
             .init("Zubat", 20, "hardy", 1, [310, 48, 44, 17], ivs: 9),
             .init("Bayleef", 22, "calm", 1, [235, 115, 345, 77], ivs: 9)],
            [.init("Golbat", 32, "lonely", 1, [310, 44, 109, 314], ivs: 14),
             .init("Magnemite", 30, "docile", 1, [48, 209, 49, 86], ivs: 14),
             .init("Haunter", 32, "quirky", 1, [109, 212, 174, 247], ivs: 14),
             .init("Sneasel", 34, "hasty", 1, [196, 98, 154, 185], ivs: 14),
             .init("Meganium", 34, "gentle", 1, [115, 235, 77, 80], ivs: 14)],
            [.init("Sneasel", 36, "impish", 1, [98, 196, 185, 154], ivs: 19),
             .init("Golbat", 38, "hasty", 1, [310, 44, 109, 314], ivs: 19),
             .init("Magneton", 37, "relaxed", 1, [209, 48, 86, 443], ivs: 19),
             .init("Haunter", 37, "careful", 1, [212, 174, 247, 109], ivs: 19),
             .init("Kadabra", 37, "timid", 1, [50, 60, 105, 115], ivs: 19),
             .init("Meganium", 40, "docile", 1, [115, 80, 77, 235], ivs: 19)],
            [.init("Sneasel", 46, "hardy", 1, [98, 196, 185, 421]),
             .init("Golbat", 47, "quiet", 1, [305, 44, 109, 314]),
             .init("Magneton", 46, "sassy", 1, [435, 48, 86, 443]),
             .init("Gengar", 48, "serious", 1, [212, 174, 247, 109]),
             .init("Alakazam", 48, "bashful", 1, [50, 105, 115, 94]),
             .init("Meganium", 50, "relaxed", 1, [80, 77, 235, 113])],
            [.init("Sneasel", 55, "adamant", 1, [196, 421, 185, 232], ivs: 30),
             .init("Crobat", 58, "rash", 1, [92, 44, 109, 314], ivs: 30),
             .init("Magneton", 55, "mild", 1, [435, 429, 86, 443], ivs: 30),
             .init("Gengar", 56, "naughty", 1, [399, 188, 247, 109], ivs: 30),
             .init("Alakazam", 56, "timid", 1, [105, 411, 94, 115], ivs: 30),
             .init("Meganium", 60, "docile", 1, [80, 34, 113, 235], ivs: 30)],
        ],
        [ // trainers 266, 267, 289, 268, 286, 490
            [.init("Gastly", 14, "adamant", 1, [], ivs: 3),
             .init("Zubat", 16, "gentle", 1, [], ivs: 3),
             .init("Quilava", 18, "quirky", 1, [], ivs: 3)],
            [.init("Gastly", 20, "hasty", 1, [122, 109, 212, 174], ivs: 9),
             .init("Magnemite", 18, "careful", 1, [86, 84, 48, 49], ivs: 9),
             .init("Zubat", 20, "relaxed", 1, [310, 48, 44, 17], ivs: 9),
             .init("Quilava", 22, "timid", 1, [172, 108, 52, 98], ivs: 9)],
            [.init("Golbat", 32, "serious", 1, [310, 44, 109, 314], ivs: 14),
             .init("Magnemite", 30, "hasty", 1, [48, 209, 49, 86], ivs: 14),
             .init("Haunter", 32, "timid", 1, [109, 212, 174, 247], ivs: 14),
             .init("Sneasel", 34, "sassy", 1, [196, 98, 154, 185], ivs: 14),
             .init("Quilava", 34, "careful", 1, [108, 129, 98, 172], ivs: 14)],
            [.init("Sneasel", 36, "gentle", 1, [98, 196, 185, 154], ivs: 19),
             .init("Golbat", 38, "bashful", 1, [310, 44, 109, 314], ivs: 19),
             .init("Magneton", 37, "naive", 1, [209, 48, 86, 443], ivs: 19),
             .init("Haunter", 37, "hasty", 1, [212, 174, 247, 109], ivs: 19),
             .init("Kadabra", 37, "quiet", 1, [50, 60, 105, 115], ivs: 19),
             .init("Typhlosion", 40, "modest", 1, [436, 129, 98, 172], ivs: 19)],
            [.init("Sneasel", 46, "hasty", 1, [98, 196, 185, 421]),
             .init("Golbat", 47, "sassy", 1, [305, 44, 109, 314]),
             .init("Magneton", 46, "impish", 1, [435, 48, 86, 443]),
             .init("Gengar", 48, "quiet", 1, [212, 174, 247, 109]),
             .init("Alakazam", 48, "careful", 1, [50, 105, 115, 94]),
             .init("Typhlosion", 50, "naive", 1, [53, 98, 172, 129])],
            [.init("Sneasel", 55, "impish", 1, [196, 421, 185, 232], ivs: 30),
             .init("Crobat", 58, "bold", 1, [92, 44, 109, 314], ivs: 30),
             .init("Magneton", 55, "gentle", 1, [435, 429, 86, 443], ivs: 30),
             .init("Gengar", 56, "lax", 1, [399, 188, 247, 109], ivs: 30),
             .init("Alakazam", 56, "modest", 1, [105, 411, 94, 115], ivs: 30),
             .init("Typhlosion", 60, "rash", 1, [205, 53, 261, 129], ivs: 30)],
        ],
        [ // trainers 269, 270, 271, 272, 287, 491
            [.init("Gastly", 14, "bold", 1, [], ivs: 3),
             .init("Zubat", 16, "careful", 1, [], ivs: 3),
             .init("Croconaw", 18, "sassy", 1, [], ivs: 3)],
            [.init("Gastly", 20, "jolly", 1, [122, 109, 212, 174], ivs: 9),
             .init("Magnemite", 18, "hardy", 1, [86, 84, 48, 49], ivs: 9),
             .init("Zubat", 20, "lax", 1, [310, 48, 44, 17], ivs: 9),
             .init("Croconaw", 22, "impish", 1, [184, 423, 55, 44], ivs: 9)],
            [.init("Golbat", 30, "bashful", 1, [310, 44, 109, 314], ivs: 14),
             .init("Magnemite", 28, "careful", 1, [48, 209, 49, 86], ivs: 14),
             .init("Haunter", 30, "sassy", 1, [109, 212, 174, 247], ivs: 14),
             .init("Sneasel", 32, "adamant", 1, [196, 98, 154, 185], ivs: 14),
             .init("Feraligatr", 32, "quiet", 1, [423, 55, 242, 37], ivs: 14)],
            [.init("Sneasel", 36, "adamant", 1, [98, 196, 185, 154], ivs: 19),
             .init("Golbat", 38, "hardy", 1, [310, 44, 109, 314], ivs: 19),
             .init("Magneton", 37, "brave", 1, [209, 48, 86, 443], ivs: 19),
             .init("Haunter", 37, "bashful", 1, [212, 174, 247, 109], ivs: 19),
             .init("Kadabra", 37, "quirky", 1, [50, 60, 105, 115], ivs: 19),
             .init("Feraligatr", 40, "bold", 1, [127, 423, 242, 163], ivs: 19)],
            [.init("Sneasel", 46, "mild", 1, [98, 196, 185, 421]),
             .init("Golbat", 47, "impish", 1, [305, 44, 109, 314]),
             .init("Magneton", 46, "jolly", 1, [435, 48, 86, 443]),
             .init("Gengar", 48, "adamant", 1, [212, 174, 247, 109]),
             .init("Alakazam", 48, "lax", 1, [50, 105, 115, 94]),
             .init("Feraligatr", 50, "bashful", 1, [127, 423, 242, 163])],
            [.init("Sneasel", 55, "rash", 1, [196, 421, 185, 232], ivs: 30),
             .init("Crobat", 58, "timid", 1, [92, 44, 109, 314], ivs: 30),
             .init("Magneton", 55, "relaxed", 1, [435, 429, 86, 443], ivs: 30),
             .init("Gengar", 56, "calm", 1, [399, 188, 247, 109], ivs: 30),
             .init("Alakazam", 56, "lonely", 1, [105, 411, 94, 115], ivs: 30),
             .init("Feraligatr", 60, "lonely", 1, [242, 401, 163, 423], ivs: 30)],
        ],
    ]

    /// Spec item 6: one Kanto badge (Lv.18), two or three (22), four (32–34), five to seven (40), eight (50),
    /// then eight Johto badges (60).
    static func silverStage(kantoBadges: Int, johtoBadges: Int) -> Int {
        if johtoBadges == JohtoGymBadge.allCases.count { return 5 }
        switch kantoBadges {
        case ..<2: return 0
        case 2...3: return 1
        case 4: return 2
        case 5...7: return 3
        default: return 4
        }
    }

    /// Silver takes the Johto starter strong against the player's: Grass 0, Fire 1, Water 2, by the starter's
    /// place in its region's three (a Kanto starter counts by type too). The first caught species is the starter.
    static func silverStarterColumn(playerStarterDex: Int?) -> Int {
        guard let dex = playerStarterDex else { return 0 }
        let element = (1...9).contains(dex) ? (dex - 1) / 3 : (152...160).contains(dex) ? (dex - 152) / 3 : 2
        return (element + 1) % 3
    }

    /// Two Full Restores for the Elite Four and Silver's last party, four for Lance (trainers.json items).
    func trainerItems(silverStage: Int) -> Int {
        switch self {
        case .lance: 4
        case .silver: silverStage == 5 ? 2 : 0
        default: 2
        }
    }
}

extension TrainerGame {
    private func johtoBossesAvailable(_ johto: Bool) -> Bool { johto && !serverAuthority }

    /// The next of the Elite Four or Lance after the eighth Johto badge; nil once Lance is beaten.
    public func nextLeagueBoss(johto: Bool = JohtoRelease.isEnabled) -> JohtoBoss? {
        guard johtoBossesAvailable(johto), johtoBadgeTier == JohtoGymBadge.allCases.count else { return nil }
        return JohtoBoss.league.first { !hasDefeated($0) }
    }

    public func hasDefeated(_ boss: JohtoBoss) -> Bool { defeatedSpecialTrainers.contains(boss.rawValue) }

    /// Silver appears from the first Kanto badge.
    public func silverRevealed(johto: Bool = JohtoRelease.isEnabled) -> Bool { johtoBossesAvailable(johto) && gymBadgeTier >= 1 }

    /// Spec decision 13: one battle a week, back at Monday 0:00 Mac local time; starting the battle uses it.
    public func canBattleSilver(at date: Date, calendar: Calendar = .current, johto: Bool = JohtoRelease.isEnabled) -> Bool {
        guard silverRevealed(johto: johto) else { return false }
        guard let last = lastSilverBattleAt else { return true }
        return last < Self.weekStart(of: date, calendar: calendar)
    }

    /// The Monday 0:00 that next gives Silver back.
    public func nextSilverBattleAt(after date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: 7, to: Self.weekStart(of: date, calendar: calendar))!
    }

    static func weekStart(of date: Date, calendar: Calendar) -> Date {
        var monday = calendar
        monday.firstWeekday = 2
        return monday.dateInterval(of: .weekOfYear, for: date)!.start
    }

    func johtoBossParty(_ boss: JohtoBoss, random: inout LocalBattleRandom) -> (party: [GamePokemon], items: Int) {
        (JohtoGym.party(johtoBossEntries(boss), random: &random), boss.trainerItems(silverStage: silverStage))
    }

    private var silverStage: Int { JohtoBoss.silverStage(kantoBadges: gymBadgeTier, johtoBadges: johtoBadgeTier) }

    private func johtoBossEntries(_ boss: JohtoBoss) -> [JohtoGym.Entry] {
        guard boss == .silver else { return JohtoBoss.eliteParty(boss) }
        return JohtoBoss.silverParties[JohtoBoss.silverStarterColumn(playerStarterDex: caughtSpecies.first)][silverStage]
    }

    /// The badge case card's party: Silver's for the current badge stage, the league's as they are.
    public func johtoBossMembers(_ boss: JohtoBoss) -> [GymLeaderParty.Member] {
        johtoBossEntries(boss).map { .init($0.species, $0.level) }
    }

    /// The prize on the card and after the battle: HGSS CalcPrizeMoney uses the party table's last member.
    public func johtoBossPrize(_ boss: JohtoBoss) -> Int {
        JohtoBoss.prize(lastLevel: johtoBossEntries(boss).last?.level ?? 0, boss: boss)
    }
}
