import Foundation

public struct GymLeaderParty: Equatable, Sendable {
    public struct Member: Equatable, Sendable {
        public let species: String
        public let level: Int

        public init(_ species: String, _ level: Int) { self.species = species; self.level = level }
    }

    public let badge: GymBadge
    public let city: String
    public let members: [Member]

    /// The last four supported level-up moves up to `pet`'s level, keeping at least one attack.
    static func levelUpMoves(for pet: GamePokemon) -> [GameMove] {
        let level = pet.progression.profile.level
        guard let dex = pet.serverStats?.dexNumber,
              let learnset = LocalMoveCatalog.data.species.first(where: { $0.dexNumber == dex })?.learnset else { return [] }
        var eligible: [GameMove] = []
        for id in learnset.filter({ $0.level <= level }).map(\.moveId) {
            if var move = LocalMoveCatalog.data.moves.first(where: { $0.moveId == id }), LocalCombat.executable(move), !eligible.contains(where: { $0.moveId == id }) {
                move.applyLocalSupport(); eligible.append(move)
            }
        }
        var moves = Array(eligible.suffix(4))
        if !moves.contains(where: { $0.damageClass != "status" }), let attack = eligible.last(where: { $0.damageClass != "status" }) {
            moves = Array(moves.suffix(3)) + [attack]
        }
        return moves
    }

    public static func party(for badge: GymBadge) -> GymLeaderParty {
        switch badge {
        case .boulder: .init(badge: badge, city: L10n.t("회색시티"), members: [.init("Geodude", 12), .init("Onix", 14)])
        case .cascade: .init(badge: badge, city: L10n.t("블루시티"), members: [.init("Staryu", 18), .init("Starmie", 21)])
        case .thunder: .init(badge: badge, city: L10n.t("갈색시티"), members: [.init("Voltorb", 21), .init("Pikachu", 18), .init("Raichu", 24)])
        case .rainbow: .init(badge: badge, city: L10n.t("무지개시티"), members: [.init("Victreebel", 29), .init("Tangela", 24), .init("Vileplume", 29)])
        case .soul: .init(badge: badge, city: L10n.t("연분홍시티"), members: [.init("Koffing", 37), .init("Muk", 39), .init("Koffing", 37), .init("Weezing", 43)])
        case .marsh: .init(badge: badge, city: L10n.t("노랑시티"), members: [.init("Kadabra", 38), .init("Mr. Mime", 37), .init("Venomoth", 38), .init("Alakazam", 43)])
        case .volcano: .init(badge: badge, city: L10n.t("홍련섬"), members: [.init("Growlithe", 42), .init("Ponyta", 40), .init("Rapidash", 42), .init("Arcanine", 47)])
        case .earth: .init(badge: badge, city: L10n.t("상록시티"), members: [.init("Rhyhorn", 45), .init("Dugtrio", 42), .init("Nidoqueen", 44), .init("Nidoking", 45), .init("Rhydon", 50)])
        }
    }
}
