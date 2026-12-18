import Foundation

/// Johto stage 5 Task 3 (docs/plans/2026-12-18-johto-stage5-opponents.md): eight Johto Gyms after the eighth Kanto badge,
/// counted apart from `GymBadge` so every "eight badges" rule keeps reading Kanto badges only (spec item 5).
public enum JohtoGymBadge: String, CaseIterable, Codable, Sendable, Identifiable {
    case zephyr, hive, plain, fog, storm, mineral, glacier, rising

    public var id: String { rawValue }

    /// The label under the badge in the badge case, like `GymBadge.shortName`.
    public var shortName: String {
        switch self {
        case .zephyr: L10n.t("윙")
        case .hive: L10n.t("인섹트")
        case .plain: L10n.t("레귤러")
        case .fog: L10n.t("팬텀")
        case .storm: L10n.t("쇼크")
        case .mineral: L10n.t("스틸")
        case .glacier: L10n.t("아이스")
        case .rising: L10n.t("라이징")
        }
    }

    public var displayName: String {
        switch self {
        case .zephyr: L10n.t("윙배지")
        case .hive: L10n.t("인섹트배지")
        case .plain: L10n.t("레귤러배지")
        case .fog: L10n.t("팬텀배지")
        case .storm: L10n.t("쇼크배지")
        case .mineral: L10n.t("스틸배지")
        case .glacier: L10n.t("아이스배지")
        case .rising: L10n.t("라이징배지")
        }
    }

    public var leaderName: String {
        switch self {
        case .zephyr: L10n.t("비상")
        case .hive: L10n.t("호일")
        case .plain: L10n.t("꼭두")
        case .fog: L10n.t("유빈")
        case .storm: L10n.t("사도")
        case .mineral: L10n.t("규리")
        case .glacier: L10n.t("류옹")
        case .rising: L10n.t("이향")
        }
    }

    public static func next(after tier: Int) -> JohtoGymBadge? {
        allCases.indices.contains(tier) ? allCases[tier] : nil
    }
}

public struct EarnedJohtoBadge: Codable, Equatable, Sendable, Identifiable {
    public let badge: JohtoGymBadge
    public let earnedAt: Date
    public var id: JohtoGymBadge { badge }
    public init(badge: JohtoGymBadge, earnedAt: Date) { self.badge = badge; self.earnedAt = earnedAt }
}

/// Parties from pret/pokeheartgold e1d5a4606640e31c44d36714ad0b5cdd9c8763fd. The first battle is the user-confirmed
/// table (spec item 5): a species in the leader's original rematch party (trainers 712–719) uses those moves, a filled
/// one the last four level-up moves. Natures stay "hardy" with 15 IVs like the Kanto first battles. Rematches are the
/// original six with the user-approved 1st/2nd-generation species for slots the app lacks (2026-12-18), natures and
/// abilities from trainer_data.c's personality computed with the species used. Unsupported original moves become the
/// last supported level-up move up to that level not already known (comments name the original).
public enum JohtoGym {
    public static let rulesVersion = "johto-gym-v1"
    public static let rematchRulesVersion = "johto-gym-rematch-v1"

    /// Rematch notice copy written for this app, in each leader's voice.
    public static func invitation(for badge: JohtoGymBadge) -> String {
        switch badge {
        case .zephyr: L10n.t("내 새 포켓몬들이 더 높이 날게 됐어. 확인하러 와!")
        case .hive: L10n.t("벌레 포켓몬 연구가 한 단계 나아갔어. 배틀로 보여 줄게!")
        case .plain: L10n.t("이번엔 안 울 거야! 아마도… 얼른 와!")
        case .fog: L10n.t("오늘 네가 올 미래가 보였어.")
        case .storm: L10n.t("수행으로 단련한 주먹을 받아 봐라! 우오오!")
        case .mineral: L10n.t("저기… 강철 포켓몬들과 기다리고 있을게요.")
        case .glacier: L10n.t("겨울을 견딘 늙은이의 배틀을 다시 보여 주마.")
        case .rising: L10n.t("드래곤 사용자의 자존심을 걸고 다시 붙어 보자!")
        }
    }

    /// User decision 2026-12-18: the original weekdays spread over the week, on the Kanto afternoon and evening slots.
    public static func schedule(for badge: JohtoGymBadge) -> (weekday: Int, slot: GymRematch.Slot) {
        switch badge {
        case .zephyr: (7, .evening)
        case .hive: (2, .evening)
        case .plain: (7, .afternoon)
        case .fog: (3, .evening)
        case .storm: (4, .evening)
        case .mineral: (5, .afternoon)
        case .glacier: (1, .afternoon)
        case .rising: (6, .evening)
        }
    }

    public static func isOpen(_ badge: JohtoGymBadge, at date: Date, calendar: Calendar = .current) -> Bool {
        let schedule = schedule(for: badge)
        let parts = calendar.dateComponents([.weekday, .hour], from: date)
        return parts.weekday == schedule.weekday && schedule.slot.hours.contains(parts.hour ?? -1)
    }

    /// User answer 2026-12-18: the Kanto first-battle formula (`CalcPrizeMoney`, leader factor 30) on the highest level.
    /// The badge case card: the city after the leader's name (HGSS town names).
    public static func city(for badge: JohtoGymBadge) -> String {
        switch badge {
        case .zephyr: L10n.t("도라지시티")
        case .hive: L10n.t("고동마을")
        case .plain: L10n.t("금빛시티")
        case .fog: L10n.t("인주시티")
        case .storm: L10n.t("진청시티")
        case .mineral: L10n.t("담청시티")
        case .glacier: L10n.t("황토마을")
        case .rising: L10n.t("검은먹시티")
        }
    }

    /// The badge case card's party, the first battle's or the rematch's.
    public static func members(for badge: JohtoGymBadge, rematch: Bool) -> [GymLeaderParty.Member] {
        rematch ? rematchEntries(for: badge).map { .init($0.species, $0.level) } : firstMembers(for: badge)
    }

    public static func prize(for badge: JohtoGymBadge) -> Int {
        (firstMembers(for: badge).map(\.level).max() ?? 0) * 4 * 30
    }

    /// HGSS CalcPrizeMoney with the last member's level, as `GymRematch.prize` does.
    public static func rematchPrize(for badge: JohtoGymBadge) -> Int {
        (rematchEntries(for: badge).last?.level ?? 0) * 4 * 30
    }

    /// The original leader TM when the app has it: Morty TM30, Jasmine TM23, Clair TM59. Falkner TM51, Bugsy TM89,
    /// Whitney TM45, Chuck TM01 and Pryce TM07 are not in the app (user answer 2026-12-18: give only those it has).
    public static func technicalMachine(for badge: JohtoGymBadge) -> InventoryItem? {
        switch badge {
        case .fog: .tm30
        case .mineral: .tm23
        case .rising: .tm59
        default: nil
        }
    }

    public static func rematchMembers(for badge: JohtoGymBadge) -> [GymLeaderParty.Member] {
        rematchEntries(for: badge).map { .init($0.species, $0.level) }
    }

    static func firstParty(for badge: JohtoGymBadge, random: inout LocalBattleRandom) -> [GamePokemon] {
        firstMembers(for: badge).map { member in
            var pet = GamePokemon(species: member.species, level: member.level)
            pet.progression.friendship = 255 // HGSS TrMon_FrustrationCheckAndSetFriendship
            pet.refreshLocalStats(random: &random, initialIVs: Array(repeating: 15, count: 6), initialNature: "hardy")
            pet.moves = member.moves.isEmpty ? GymLeaderParty.levelUpMoves(for: pet) : GymLeaderParty.moves(member.moves)
            return pet
        }
    }

    static func rematchParty(for badge: JohtoGymBadge, random: inout LocalBattleRandom) -> [GamePokemon] {
        party(rematchEntries(for: badge), random: &random)
    }

    /// Fixed trainer_data.c personality, difficulty IVs, held item and maximum friendship.
    static func party(_ entries: [Entry], random: inout LocalBattleRandom) -> [GamePokemon] {
        entries.map { entry in
            var pet = GamePokemon(species: entry.species, level: entry.level)
            pet.progression.friendship = 255
            pet.refreshLocalStats(random: &random, initialIVs: Array(repeating: entry.ivs, count: 6),
                                  initialNature: entry.nature, initialAbilitySlot: entry.abilitySlot)
            pet.heldItem = entry.item
            pet.moves = entry.moves.isEmpty ? GymLeaderParty.levelUpMoves(for: pet) : GymLeaderParty.moves(entry.moves)
            return pet
        }
    }

    struct Entry {
        let species: String, level: Int, nature: String, abilitySlot: Int, moves: [Int], item: String?, ivs: Int
        /// `ivs` is trainer_data.c's difficulty × 31 / 255: 24 for difficulty 200, 30 for Whitney's two at 250.
        init(_ species: String, _ level: Int, _ nature: String, _ abilitySlot: Int, _ moves: [Int], item: String? = nil, ivs: Int = 24) {
            self.species = species; self.level = level; self.nature = nature
            self.abilitySlot = abilitySlot; self.moves = moves; self.item = item; self.ivs = ivs
        }
    }

    static func firstMembers(for badge: JohtoGymBadge) -> [GymLeaderParty.Member] {
        switch badge {
        case .zephyr:
            [.init("Pidgeotto", 47),
             .init("Noctowl", 48, moves: [355, 403, 247, 297]),
             .init("Dodrio", 48),
             .init("Pidgeot", 50, moves: [216, 104, 207, 355])]
        case .hive:
            [.init("Scyther", 49),
             .init("Pinsir", 50, moves: [89, 12, 404, 317]),
             .init("Heracross", 50, moves: [370, 224, 444, 68]),
             .init("Scizor", 52, moves: [418, 404, 14, 276])]
        case .plain:
            [.init("Girafarig", 50, moves: [94, 247, 347, 226]),
             .init("Clefable", 51, moves: [59, 87, 126, 347]),
             .init("Ursaring", 51),
             .init("Miltank", 53, moves: [34, 358, 214, 156])]
        case .fog:
            [.init("Haunter", 52),
             .init("Misdreavus", 53),
             .init("Xatu", 53),
             .init("Gengar", 55, moves: [95, 109, 247, 411])]
        case .storm:
            [.init("Hitmonchan", 53, moves: [183, 207, 68, 104]),
             .init("Hitmonlee", 54, moves: [136, 252, 299, 370]),
             .init("Primeape", 54, moves: [370, 371, 9, 207]),
             .init("Hitmontop", 54),
             .init("Poliwrath", 56, moves: [104, 127, 170, 164])]
        case .mineral:
            [.init("Magneton", 55),
             .init("Magneton", 56),
             .init("Skarmory", 56, moves: [403, 191, 400, 211]),
             .init("Forretress", 56),
             .init("Steelix", 58, moves: [444, 38, 46, 231])]
        case .glacier:
            [.init("Cloyster", 57),
             .init("Jynx", 57),
             .init("Sneasel", 57),
             .init("Dewgong", 58, moves: [291, 329, 214, 156]),
             .init("Piloswine", 60)]
        case .rising:
            [.init("Dragonair", 58, moves: [86, 407, 85, 53]),
             .init("Gyarados", 59, moves: [349, 89, 127, 406]),
             .init("Aerodactyl", 59, moves: [89, 422, 157, 46]),
             .init("Charizard", 59, moves: [421, 403, 337, 424]),
             .init("Dragonite", 61, moves: [87, 219, 225, 63]),
             .init("Kingdra", 62, moves: [281, 56, 58, 225])]
        }
    }

    static func rematchEntries(for badge: JohtoGymBadge) -> [Entry] {
        switch badge {
        case .zephyr: // trainer 712
            [.init("Dodrio", 50, "lonely", 1, []), // Staraptor
             .init("Noctowl", 52, "mild", 1, [355, 403, 247, 297]),
             .init("Fearow", 52, "lax", 1, [], item: "flame-orb"), // Swellow
             .init("Murkrow", 54, "careful", 1, []), // Honchkrow
             .init("Pidgeotto", 48, "naive", 1, []), // Pelipper
             .init("Pidgeot", 56, "lax", 1, [216, 104, 207, 355])]
        case .hive: // trainer 713
            [.init("Scizor", 56, "gentle", 2, [418, 404, 14, 276], item: "sitrus-berry"),
             .init("Venomoth", 48, "hardy", 2, []), // Shedinja
             .init("Yanma", 52, "quirky", 2, []), // Yanmega
             .init("Pinsir", 55, "timid", 2, [89, 12, 404, 317]),
             .init("Heracross", 54, "gentle", 2, [370, 224, 444, 68]),
             .init("Beedrill", 52, "mild", 2, [], item: "sitrus-berry")] // Vespiquen
        case .plain: // trainer 714
            [.init("Girafarig", 52, "quiet", 1, [94, 247, 347, 226], ivs: 30),
             .init("Lickitung", 50, "docile", 1, []), // Lickilicky
             .init("Ursaring", 54, "lax", 1, []), // Bibarel
             .init("Wigglytuff", 54, "naive", 2, [], ivs: 30), // Delcatty
             .init("Clefable", 52, "sassy", 2, [59, 87, 126, 347]),
             .init("Miltank", 58, "hasty", 2, [34, 358, 214, 156], item: "lum-berry")] // Attract
        case .fog: // trainer 715
            [.init("Xatu", 52, "bashful", 2, [], item: "sitrus-berry"), // Drifblim
             .init("Haunter", 52, "docile", 2, []), // Dusknoir
             .init("Murkrow", 52, "gentle", 2, []), // Sableye
             .init("Misdreavus", 54, "impish", 2, []), // Mismagius
             .init("Gengar", 57, "quiet", 2, [95, 109, 247, 411]),
             .init("Gengar", 57, "quiet", 2, [164, 247, 85, 194])]
        case .storm: // trainer 718
            [.init("Hitmontop", 54, "impish", 1, [], item: "sitrus-berry"), // Medicham
             .init("Hitmonchan", 52, "bashful", 2, [183, 207, 68, 104]), // Focus Punch
             .init("Hitmonlee", 55, "naive", 2, [136, 252, 299, 370]), // Bulk Up
             .init("Heracross", 54, "gentle", 2, [], item: "toxic-orb"), // Breloom
             .init("Primeape", 56, "careful", 2, [370, 371, 9, 207]),
             .init("Poliwrath", 60, "brave", 2, [104, 127, 170, 164], item: "sitrus-berry")] // Focus Punch
        case .mineral: // trainer 717
            [.init("Forretress", 52, "rash", 1, []), // Metagross
             .init("Magneton", 56, "impish", 2, []), // Magnezone
             .init("Skarmory", 52, "naughty", 2, [403, 191, 400, 211]),
             .init("Magneton", 50, "modest", 2, []), // Bronzong
             .init("Scizor", 52, "sassy", 2, []), // Empoleon
             .init("Steelix", 62, "modest", 2, [444, 38, 46, 231])] // Stealth Rock
        case .glacier: // trainer 716
            [.init("Jynx", 56, "quirky", 1, []), // Abomasnow
             .init("Dewgong", 58, "mild", 1, [291, 329, 214, 156], item: "lum-berry"),
             .init("Cloyster", 52, "timid", 1, []), // Glalie
             .init("Sneasel", 52, "docile", 1, []), // Froslass
             .init("Lapras", 54, "rash", 2, []), // Walrein
             .init("Piloswine", 60, "quiet", 2, [], item: "sitrus-berry")] // Mamoswine
        case .rising: // trainer 719
            [.init("Gyarados", 56, "hardy", 1, [349, 89, 127, 406]),
             .init("Dragonair", 52, "timid", 1, [86, 407, 85, 53]),
             .init("Aerodactyl", 52, "mild", 1, [89, 422, 157, 46]),
             .init("Kingdra", 56, "brave", 2, [281, 56, 58, 225]),
             .init("Charizard", 52, "impish", 2, [421, 403, 337, 424]),
             .init("Dragonite", 60, "bold", 2, [87, 219, 225, 63], item: "sitrus-berry")]
        }
    }
}

extension TrainerGame {
    /// Johto Gyms open after all eight Kanto badges, with the Johto release on; the online path has none.
    public func johtoGymsUnlocked(johto: Bool = JohtoRelease.isEnabled) -> Bool {
        johto && !serverAuthority && gymBadgeTier == GymBadge.allCases.count
    }

    public var johtoBadgeTier: Int { earnedJohtoBadges.count }

    /// The next Johto leader, one at a time in the original order.
    public func nextJohtoGym(johto: Bool = JohtoRelease.isEnabled) -> JohtoGymBadge? {
        johtoGymsUnlocked(johto: johto) ? JohtoGymBadge.next(after: johtoBadgeTier) : nil
    }

    /// Rematches open after all eight Johto badges, like the Kanto ones after the eighth Kanto badge.
    public func johtoRematchUnlocked(johto: Bool = JohtoRelease.isEnabled) -> Bool {
        johtoGymsUnlocked(johto: johto) && johtoBadgeTier == JohtoGymBadge.allCases.count
    }

    public func canRematch(_ badge: JohtoGymBadge, at date: Date, calendar: Calendar = .current,
                           johto: Bool = JohtoRelease.isEnabled) -> Bool {
        johtoRematchUnlocked(johto: johto) && JohtoGym.isOpen(badge, at: date, calendar: calendar)
    }
}
