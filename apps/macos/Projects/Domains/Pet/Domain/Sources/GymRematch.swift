import Foundation

/// Gym Leader rematches after the eighth badge, scheduled like HGSS phone rematches (pmtel_book) but on two slots a day.
/// Parties follow pret/pokeheartgold trainers 720–726 at e1d5a4606640e31c44d36714ad0b5cdd9c8763fd; species outside the
/// Kanto dex and moves the app lacks are replaced (comments name the original). Koga and Giovanni have no HGSS rematch,
/// so their parties are this app's. Natures and ability slots follow trainer_data.c's fixed personality (difficulty 200,
/// 24 IVs), computed with the replacement species; Koga uses trainer 724/ELITE_FOUR_KOGA, Giovanni 727/ROCKET_BOSS.
public enum GymRematch {
    public static let rulesVersion = "kanto-gym-rematch-v1"

    public enum Slot: String, Sendable {
        case afternoon, evening

        /// Local hours, end exclusive.
        public var hours: Range<Int> { self == .afternoon ? 12..<18 : 18..<24 }
    }

    /// `weekday` is Calendar's: 1 is Sunday.
    public static func schedule(for badge: GymBadge) -> (weekday: Int, slot: Slot) {
        switch badge {
        case .boulder: (7, .evening)
        case .cascade: (4, .afternoon)
        case .thunder: (6, .afternoon)
        case .rainbow: (1, .afternoon)
        case .soul: (2, .afternoon)
        case .marsh: (1, .evening)
        case .volcano: (3, .afternoon)
        case .earth: (5, .evening)
        }
    }

    public static func isOpen(_ badge: GymBadge, at date: Date, calendar: Calendar = .current) -> Bool {
        isOpen(schedule(for: badge), at: date, calendar: calendar)
    }

    /// Green's own evening in pmtel_book.json (PHONE_CONTACT_BLUE), shared with Sabrina here.
    public static let greenSchedule: (weekday: Int, slot: Slot) = (1, .evening)

    static func isOpen(_ schedule: (weekday: Int, slot: Slot), at date: Date, calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.weekday, .hour], from: date)
        return parts.weekday == schedule.weekday && schedule.slot.hours.contains(parts.hour ?? -1)
    }

    /// Original invitation copy written for this app.
    public static func invitation(for badge: GymBadge) -> String {
        switch badge {
        case .boulder: L10n.t("내 바위 포켓몬들이 얼마나 단단해졌는지 보러 와!")
        case .cascade: L10n.t("우리 애들, 물살을 타는 솜씨가 늘었어. 한판 어때?")
        case .thunder: L10n.t("찌릿한 승부, 한 번 더 해 보자고!")
        case .rainbow: L10n.t("꽃들이 활짝 피었어요. 다시 한 번 겨뤄 보실래요?")
        case .soul: L10n.t("내 독을 돌파할 비책은 세웠는가?")
        case .marsh: L10n.t("오늘 네가 올 것 같은 예감이 들었어.")
        case .volcano: L10n.t("퀴즈다! 지난번보다 더 뜨거운 건? 바로 오늘의 배틀이다!")
        case .earth: L10n.t("다시 왔을 때 네가 얼마나 강해졌을지 궁금하군.")
        }
    }

    public static func members(for badge: GymBadge, johto: Bool = JohtoRelease.isEnabled) -> [GymLeaderParty.Member] {
        entries(for: badge, johto: johto).map { .init($0.species, $0.level) }
    }

    /// HGSS CalcPrizeMoney: the last member's level, as `LocalGymPrizePolicy` does for the first battle.
    public static func prize(for badge: GymBadge) -> Int {
        guard let last = entries(for: badge).last else { return 0 }
        return last.level * 4 * (badge == .earth ? 45 : 30)
    }

    static func party(for badge: GymBadge, johto: Bool = JohtoRelease.isEnabled, random: inout LocalBattleRandom) -> [GamePokemon] {
        entries(for: badge, johto: johto).map { entry in
            var pet = GamePokemon(species: entry.species, level: entry.level)
            pet.progression.friendship = 255 // HGSS TrMon_FrustrationCheckAndSetFriendship
            pet.refreshLocalStats(random: &random, initialIVs: Array(repeating: 24, count: 6),
                                  initialNature: entry.nature, initialAbilitySlot: entry.abilitySlot)
            pet.heldItem = entry.item
            pet.moves = GymLeaderParty.moves(entry.moves)
            return pet
        }
    }

    struct Entry {
        let species: String, level: Int, nature: String, abilitySlot: Int, moves: [Int], item: String?
        init(_ species: String, _ level: Int, _ nature: String, _ abilitySlot: Int, _ moves: [Int], item: String? = nil) {
            self.species = species; self.level = level; self.nature = nature
            self.abilitySlot = abilitySlot; self.moves = moves; self.item = item
        }
    }

    /// Johto stage 5 Task 2: with the Johto release on, the second-generation species the Kanto list replaced come back
    /// at their original slot, level, moves, nature and ability (trainer_data.c personality with the original species).
    /// Koga, who has no HGSS rematch, takes Elite Four Koga's Ariados, Forretress and Crobat (trainer 247's moves) with
    /// his existing personality basis (trainer 724, ELITE_FOUR_KOGA, difficulty 200).
    static func entries(for badge: GymBadge, johto: Bool = JohtoRelease.isEnabled) -> [Entry] {
        var party = kantoEntries(for: badge)
        guard johto else { return party }
        for (index, entry) in johtoSlots(for: badge) { party[index] = entry }
        return party
    }

    static func johtoSlots(for badge: GymBadge) -> [(Int, Entry)] {
        switch badge {
        case .cascade:
            [(1, .init("Quagsire", 56, "naughty", 2, [352, 133, 89, 240])),
             (3, .init("Lanturn", 54, "jolly", 2, [109, 85, 57, 86]))]
        case .rainbow:
            [(1, .init("Jumpluff", 53, "sassy", 1, [369, 262, 79, 202])),
             (3, .init("Bellossom", 56, "lonely", 1, [241, 76, 202, 188]))] // Attract
        case .marsh:
            [(1, .init("Espeon", 58, "careful", 2, [347, 226, 247, 94])),
             (4, .init("Wobbuffet", 53, "relaxed", 2, [68, 243, 194, 227]))]
        case .volcano:
            [(3, .init("Magcargo", 58, "quirky", 2, [174, 360, 315, 444])),
             (4, .init("Houndoom", 54, "relaxed", 2, [247, 399, 53, 389]))]
        case .soul:
            [(0, .init("Ariados", 54, "quirky", 1, [398, 169, 226, 202])),
             (2, .init("Forretress", 55, "gentle", 1, [182, 129, 153, 390])),
             (4, .init("Crobat", 55, "bold", 1, [104, 98, 17, 305]))]
        case .boulder, .thunder, .earth: []
        }
    }

    static func kantoEntries(for badge: GymBadge) -> [Entry] {
        switch badge {
        case .boulder:
            [.init("Golem", 55, "adamant", 2, [201, 157, 397, 89]),
             .init("Aerodactyl", 54, "mild", 2, [444, 423, 89, 156], item: "lum-berry"), // Relicanth
             .init("Omastar", 56, "docile", 2, [246, 362, 182, 201]),
             .init("Onix", 61, "bashful", 2, [231, 157, 397, 201], item: "sitrus-berry"),
             .init("Kabutops", 55, "mild", 2, [157, 453, 203, 202]),
             .init("Rhydon", 57, "serious", 2, [89, 444, 419, 397])] // Rampardos
        case .cascade:
            [.init("Starmie", 60, "naive", 2, [85, 94, 58, 362], item: "colbur-berry"),
             .init("Golduck", 56, "naive", 2, [352, 133, 58, 240]), // Quagsire
             .init("Lapras", 56, "timid", 2, [56, 195, 59, 240]),
             .init("Cloyster", 54, "hasty", 2, [48, 58, 362, 92]), // Lanturn
             .init("Seaking", 54, "brave", 2, [392, 398, 127, 175]), // Floatzel
             .init("Gyarados", 60, "jolly", 2, [56, 58, 156, 214])] // Milotic
        case .thunder:
            [.init("Raichu", 60, "careful", 1, [86, 98, 85, 411]),
             .init("Jolteon", 52, "serious", 1, [86, 363, 85, 247], item: "pinap-berry"), // Manectric
             .init("Magneton", 52, "naive", 1, [85, 104, 393, 429]), // Magnezone
             .init("Electrode", 52, "careful", 2, [86, 104, 85, 153]),
             .init("Pikachu", 58, "docile", 2, [98, 231, 435, 97]), // Pachirisu
             .init("Electabuzz", 56, "impish", 2, [85, 280, 94, 231], item: "sitrus-berry")] // Electivire
        case .rainbow:
            [.init("Exeggutor", 54, "serious", 1, [437, 94, 153, 241]), // Shiftry
             .init("Parasect", 53, "bashful", 1, [404, 78, 147, 202]), // Jumpluff
             .init("Victreebel", 56, "gentle", 1, [363, 188, 437, 348], item: "kelpsy-berry"),
             .init("Vileplume", 56, "timid", 1, [241, 76, 202, 188]), // Bellossom
             .init("Tangela", 60, "jolly", 1, [14, 438, 246, 282]), // Tangrowth
             .init("Venusaur", 55, "calm", 1, [79, 202, 188, 73])] // Roserade
        case .soul:
            [.init("Arbok", 54, "docile", 1, [137, 398, 242, 89]),
             .init("Venomoth", 56, "lonely", 1, [79, 324, 94, 188]),
             .init("Tentacruel", 55, "hardy", 1, [390, 188, 56, 58]),
             .init("Muk", 57, "quirky", 1, [398, 280, 153, 107]),
             .init("Golbat", 55, "lax", 1, [109, 305, 403, 114]),
             .init("Weezing", 60, "bashful", 1, [188, 261, 85, 153], item: "sitrus-berry")]
        case .marsh:
            [.init("Alakazam", 60, "bold", 1, [356, 411, 247, 94]),
             .init("Hypno", 58, "sassy", 2, [347, 86, 247, 94]), // Espeon
             .init("Mr. Mime", 56, "rash", 2, [115, 113, 87, 94]),
             .init("Jynx", 54, "rash", 2, [59, 195, 94, 411]),
             .init("Slowbro", 53, "hardy", 2, [94, 58, 303, 281]), // Wobbuffet
             .init("Exeggutor", 53, "docile", 2, [452, 94, 95, 153], item: "sitrus-berry")] // Gallade
        case .volcano:
            [.init("Ninetales", 54, "impish", 1, [241, 261, 76, 315]), // Torkoal
             .init("Arcanine", 57, "modest", 2, [245, 126, 76, 241]), // Camerupt
             .init("Rapidash", 60, "adamant", 2, [224, 98, 315, 394]),
             .init("Flareon", 58, "hardy", 2, [261, 231, 315, 424]), // Magcargo
             .init("Charizard", 54, "bashful", 2, [403, 406, 53, 421]), // Houndoom
             .init("Magmar", 62, "impish", 2, [94, 280, 53, 109])] // Magmortar
        case .earth:
            [.init("Dugtrio", 58, "modest", 1, [89, 444, 389, 400]),
             .init("Persian", 57, "quirky", 1, [252, 417, 399, 85]),
             .init("Nidoqueen", 60, "timid", 1, [414, 188, 58, 276]),
             .init("Nidoking", 60, "serious", 1, [89, 224, 398, 126]),
             .init("Marowak", 58, "bashful", 1, [155, 14, 157, 38]),
             .init("Rhydon", 63, "timid", 1, [89, 444, 224, 397], item: "sitrus-berry")]
        }
    }
}

extension TrainerGame {
    /// Opens once all eight badges are won (Giovanni last), on the leader's weekday and slot.
    public func canRematch(_ badge: GymBadge, at date: Date, calendar: Calendar = .current) -> Bool {
        rematchUnlocked && GymRematch.isOpen(badge, at: date, calendar: calendar)
            && !hasWonRematch(badge.rawValue, on: date, calendar: calendar)
    }

    /// A leader's window is one slot on one weekday, so a win that day closes it until next week (2026-12-22 user decision).
    public func hasWonRematch(_ badgeID: String, on date: Date, calendar: Calendar = .current) -> Bool {
        rematchWins[badgeID].map { calendar.isDate($0, inSameDayAs: date) } ?? false
    }

    public var rematchUnlocked: Bool { !serverAuthority && gymBadgeTier == GymBadge.allCases.count }
}
