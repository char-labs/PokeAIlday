import Foundation

public enum SpecialTrainer: String, Sendable, CaseIterable {
    case green, red

    public var name: String {
        switch self {
        case .green: L10n.t("그린", context: "trainer")
        case .red: L10n.t("레드")
        }
    }

    /// Shown before the battle, which keeps the party itself a surprise; a test pins it to `party`.
    public var partySize: Int { 6 }

    /// The representative shown once the trainer is known: like a gym leader's, the highest level; a test pins it to `party`.
    public var ace: GymLeaderParty.Member {
        switch self {
        case .green: GymLeaderParty.Member("Pidgeot", 60)
        case .red: GymLeaderParty.Member("Pikachu", 88)
        }
    }

    /// Green's rematch party is stronger; Red's never changes.
    public var rematchAce: GymLeaderParty.Member { self == .green ? GymLeaderParty.Member("Pidgeot", 72) : ace }

    /// pret/pokeheartgold trainers 261 and 260. Nature and ability slot follow trainer_data.c's
    /// fixed personality. All twelve have difficulty 250 (30 IVs) and maximum friendship; Red's are 6V (user decision 2026-12-20).
    /// Green's rematch is trainer 727 with Rhydon for Rhyperior, as in the first battle; its natures are recomputed for Rhydon.
    func party(rematch: Bool = false, random: inout LocalBattleRandom) -> [GamePokemon] {
        func member(_ species: String, _ level: Int, _ nature: String, _ slot: Int, _ moves: [Int], item: String? = nil, iv: Int = 30) -> GamePokemon {
            var pet = GamePokemon(species: species, level: level)
            pet.progression.friendship = 255 // HGSS TrMon_FrustrationCheckAndSetFriendship
            pet.refreshLocalStats(random: &random, initialIVs: Array(repeating: self == .red ? 31 : iv, count: 6), initialNature: nature, initialAbilitySlot: slot)
            pet.heldItem = item
            pet.moves = moves.map { id in
                var move = LocalMoveCatalog.data.moves.first { $0.moveId == id }!
                move.applyLocalSupport()
                return move
            }
            return pet
        }
        switch self {
        case .green where rematch:
            return [member("Exeggutor", 67, "adamant", 1, [437, 94, 153, 433], iv: 12), // difficulty 100
                    member("Machamp", 69, "sassy", 2, [223, 444, 374, 89], item: "iron-ball"), // Attract
                    member("Rhydon", 70, "gentle", 2, [224, 444, 422, 89]),
                    member("Arcanine", 68, "naughty", 2, [394, 245, 422, 242]),
                    member("Tyranitar", 70, "serious", 2, [67, 424, 157, 89]),
                    member("Pidgeot", 72, "careful", 2, [216, 104, 403, 211], item: "sitrus-berry")]
        case .green:
            return [member("Exeggutor", 55, "quiet", 1, [437, 94, 95, 433]),
                    member("Arcanine", 58, "brave", 1, [46, 406, 394, 245]),
                    member("Rhydon", 58, "calm", 2, [224, 444, 422, 89]),
                    member("Gyarados", 52, "sassy", 2, [423, 127, 349, 216]),
                    member("Machamp", 56, "gentle", 2, [223, 89, 444, 9]),
                    member("Pidgeot", 60, "sassy", 2, [216, 18, 403, 119], item: "sitrus-berry")]
        case .red:
            return [member("Pikachu", 88, "bashful", 1, [344, 231, 98, 85], item: "light-ball"),
                    member("Lapras", 80, "brave", 2, [59, 362, 94, 34]),
                    member("Snorlax", 82, "hardy", 2, [247, 242, 59, 416]),
                    member("Venusaur", 84, "sassy", 2, [188, 202, 79, 338]),
                    member("Charizard", 84, "relaxed", 2, [394, 403, 307, 406]),
                    member("Blastoise", 84, "naive", 2, [411, 308, 59, 430])]
        }
    }
}

extension SpecialTrainer {
    // HGSS field banks 449/125 (KO), 454/126 (EN), in Blue's voice. The lines about Cinnabar and Johto's Gyms are
    // rewritten for this app, where Green waits after the eight Kanto badges (2026-12-09 user request).
    // Each receipt fits the two-line dialogue window.
    /// The rematch lines are HGSS msg_0533 34 and 35 (Fighting Dojo).
    func openingPages(rematch: Bool) -> [String] {
        switch self {
        case .green where rematch: return [L10n.t("그린: 좋아!\n나한테 지러 와 줘서 고맙다!")]
        case .green:
            return [
                L10n.t("그린: 여어 왔구나"),
                L10n.t("네가 관장들이랑 싸우는 동안\n나도 놀고만 있진 않았어"),
                L10n.t("지금은 한없이\n싸우고 싶은 기분인걸!"),
                L10n.t("...... ...... ......"),
                L10n.t("네가 관동의 배지를\n전부 모았다고?"),
                L10n.t("하하하 그 정도로\n벌써 우쭐해진 거냐!"),
                L10n.t("뭐 좋아\n싸우면 알게 되는 거야"),
                L10n.t("네 실력인지\n포켓몬의 실력인지 말이야!"),
            ]
        case .red: return [Self.summitSilence]
        }
    }

    private static var summitSilence: String { L10n.t("...... ...... ......\n...... ...... ......") }

    func afterBattlePages(rematch: Bool) -> [String] {
        switch self {
        case .green where rematch: return [L10n.t("그린: 하하하!\n겁을 줘도 전혀 안 통하는걸!")]
        case .green: return [L10n.t("그린: 뭐야!"), L10n.t("내가 이런 녀석에게\n지다니!!"), L10n.t("...... ...... ......\n...쳇 할 수 없군")]
        case .red: return [Self.summitSilence]
        }
    }

    var defeatLine: String {
        switch self {
        case .green: return L10n.t("그것이 관동\n최강의 실력...")
        case .red: return L10n.t("...... ...... ......!")
        }
    }
}

extension TrainerGame {
    /// Hidden until all eight badges, Red only after beating Green; the online path has no such battle.
    public var revealedSpecialTrainers: [SpecialTrainer] {
        guard !serverAuthority, gymBadgeTier == GymBadge.allCases.count else { return [] }
        return hasDefeated(.green) ? [.green, .red] : [.green]
    }

    /// Green comes back every Sunday evening like a Gym Leader, one win a week. Red follows HGSS: `FLAG_UNK_25F` hides him
    /// after a win (D41R0108) and every Hall of Fame entry brings him back (T10R0701) (2026-12-22 user decision).
    public func canBattle(_ trainer: SpecialTrainer, at date: Date, calendar: Calendar = .current) -> Bool {
        guard revealedSpecialTrainers.contains(trainer) else { return false }
        guard hasDefeated(trainer) else { return true }
        switch trainer {
        case .green: return GymRematch.isOpen(GymRematch.greenSchedule, at: date, calendar: calendar)
            && !hasWonRematch(trainer.rawValue, on: date, calendar: calendar)
        case .red: return redReturned
        }
    }

    /// The first one not beaten yet.
    public var nextSpecialTrainer: SpecialTrainer? { revealedSpecialTrainers.first { !hasDefeated($0) } }

    /// A revealed trainer the player has not battled yet.
    public var hasNewSpecialTrainer: Bool { revealedSpecialTrainers.contains { !metSpecialTrainers.contains($0.rawValue) } }

    public func hasDefeated(_ trainer: SpecialTrainer) -> Bool { defeatedSpecialTrainers.contains(trainer.rawValue) }
}
