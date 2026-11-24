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

    /// pret/pokeheartgold trainers 261 and 260. Nature and ability slot follow trainer_data.c's
    /// fixed personality. All twelve have difficulty 250 (30 IVs) and maximum friendship.
    func party(random: inout LocalBattleRandom) -> [GamePokemon] {
        func member(_ species: String, _ level: Int, _ nature: String, _ slot: Int, _ moves: [Int], item: String? = nil) -> GamePokemon {
            var pet = GamePokemon(species: species, level: level)
            pet.refreshLocalStats(random: &random, initialIVs: Array(repeating: 30, count: 6), initialNature: nature, initialAbilitySlot: slot)
            pet.heldItem = item
            pet.moves = moves.map { id in
                var move = LocalMoveCatalog.data.moves.first { $0.moveId == id }!
                move.applyLocalSupport()
                return move
            }
            return pet
        }
        switch self {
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

extension TrainerGame {
    /// Hidden until all eight badges, Red only after beating Green; the online path has no such battle.
    public var revealedSpecialTrainers: [SpecialTrainer] {
        guard !serverAuthority, gymBadgeTier == GymBadge.allCases.count else { return [] }
        return hasDefeated(.green) ? [.green, .red] : [.green]
    }

    /// The only one that can be started: a beaten trainer has no rematch until a rematch policy is decided.
    public var nextSpecialTrainer: SpecialTrainer? { revealedSpecialTrainers.first { !hasDefeated($0) } }

    /// A revealed trainer the player has not battled yet.
    public var hasNewSpecialTrainer: Bool { revealedSpecialTrainers.contains { !metSpecialTrainers.contains($0.rawValue) } }

    public func hasDefeated(_ trainer: SpecialTrainer) -> Bool { defeatedSpecialTrainers.contains(trainer.rawValue) }
}
