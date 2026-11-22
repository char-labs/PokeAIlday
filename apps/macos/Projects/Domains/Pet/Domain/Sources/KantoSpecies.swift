import Foundation

public struct KantoSpecies: Equatable, Sendable {
    public struct LevelEvolution: Equatable, Sendable {
        public let targetDexNumber: Int
        public let minimumLevel: Int

        public init(targetDexNumber: Int, minimumLevel: Int) {
            self.targetDexNumber = targetDexNumber
            self.minimumLevel = minimumLevel
        }
    }

    public let dexNumber: Int
    public let name: String
    public let evolution: LevelEvolution?

    public var captureRate: Int {
        switch dexNumber {
        case 144, 145, 146, 150, 151: 3
        case 1, 4, 7, 25, 35, 39, 54, 58, 92, 95, 111, 115, 127, 128, 131, 132, 133, 137, 143, 147: 45
        case 10, 13, 16, 19, 21, 23, 27, 29, 32, 41, 43, 46, 48, 50, 52, 60, 69, 72, 74, 77, 81, 84, 86, 88, 98, 100, 104, 109, 116, 118, 120, 129, 138, 140: 190
        default: 120
        }
    }

    public static let catalog: [KantoSpecies] = names.enumerated().map { index, name in
        KantoSpecies(
            dexNumber: index + 1,
            name: name,
            evolution: levelEvolutions[index + 1]
        )
    }

    /// HGSS `evo.json` EVO_TRADE with a target in this catalog: Kadabra, Machoke, Graveler, Haunter.
    /// The held-item trades (King's Rock, Metal Coat, …) lead to species outside it.
    public static let tradeEvolutions: [Int: Int] = [64: 65, 67: 68, 75: 76, 93: 94]

    public var tradeEvolution: KantoSpecies? { Self.tradeEvolutions[dexNumber].flatMap(Self.species(dexNumber:)) }

    public static func species(dexNumber: Int) -> KantoSpecies? {
        catalog.first { $0.dexNumber == dexNumber }
    }

    public static func species(named name: String) -> KantoSpecies? {
        catalog.first { $0.name == name }
    }

    // HeartGold/SoulSilver (Generation IV) level-triggered evolutions whose
    // evolved form is also in the Kanto-only roster. Stone, friendship, and
    // trade evolutions deliberately require a separate player action.
    private static let levelEvolutions: [Int: LevelEvolution] = [
        1: .init(targetDexNumber: 2, minimumLevel: 16), 2: .init(targetDexNumber: 3, minimumLevel: 32),
        4: .init(targetDexNumber: 5, minimumLevel: 16), 5: .init(targetDexNumber: 6, minimumLevel: 36),
        7: .init(targetDexNumber: 8, minimumLevel: 16), 8: .init(targetDexNumber: 9, minimumLevel: 36),
        10: .init(targetDexNumber: 11, minimumLevel: 7), 11: .init(targetDexNumber: 12, minimumLevel: 10),
        13: .init(targetDexNumber: 14, minimumLevel: 7), 14: .init(targetDexNumber: 15, minimumLevel: 10),
        16: .init(targetDexNumber: 17, minimumLevel: 18), 17: .init(targetDexNumber: 18, minimumLevel: 36),
        19: .init(targetDexNumber: 20, minimumLevel: 20), 21: .init(targetDexNumber: 22, minimumLevel: 20),
        23: .init(targetDexNumber: 24, minimumLevel: 22), 27: .init(targetDexNumber: 28, minimumLevel: 22),
        29: .init(targetDexNumber: 30, minimumLevel: 16), 32: .init(targetDexNumber: 33, minimumLevel: 16),
        41: .init(targetDexNumber: 42, minimumLevel: 22), 43: .init(targetDexNumber: 44, minimumLevel: 21),
        46: .init(targetDexNumber: 47, minimumLevel: 24), 48: .init(targetDexNumber: 49, minimumLevel: 31),
        50: .init(targetDexNumber: 51, minimumLevel: 26), 52: .init(targetDexNumber: 53, minimumLevel: 28),
        54: .init(targetDexNumber: 55, minimumLevel: 33), 56: .init(targetDexNumber: 57, minimumLevel: 28),
        60: .init(targetDexNumber: 61, minimumLevel: 25), 63: .init(targetDexNumber: 64, minimumLevel: 16),
        66: .init(targetDexNumber: 67, minimumLevel: 28), 69: .init(targetDexNumber: 70, minimumLevel: 21),
        72: .init(targetDexNumber: 73, minimumLevel: 30), 74: .init(targetDexNumber: 75, minimumLevel: 25),
        77: .init(targetDexNumber: 78, minimumLevel: 40), 79: .init(targetDexNumber: 80, minimumLevel: 37),
        81: .init(targetDexNumber: 82, minimumLevel: 30), 84: .init(targetDexNumber: 85, minimumLevel: 31),
        86: .init(targetDexNumber: 87, minimumLevel: 34), 88: .init(targetDexNumber: 89, minimumLevel: 38),
        92: .init(targetDexNumber: 93, minimumLevel: 25), 96: .init(targetDexNumber: 97, minimumLevel: 26),
        98: .init(targetDexNumber: 99, minimumLevel: 28), 100: .init(targetDexNumber: 101, minimumLevel: 30),
        104: .init(targetDexNumber: 105, minimumLevel: 28), 109: .init(targetDexNumber: 110, minimumLevel: 35),
        111: .init(targetDexNumber: 112, minimumLevel: 42), 116: .init(targetDexNumber: 117, minimumLevel: 32),
        118: .init(targetDexNumber: 119, minimumLevel: 33), 129: .init(targetDexNumber: 130, minimumLevel: 20),
        138: .init(targetDexNumber: 139, minimumLevel: 40), 140: .init(targetDexNumber: 141, minimumLevel: 40),
        147: .init(targetDexNumber: 148, minimumLevel: 30), 148: .init(targetDexNumber: 149, minimumLevel: 55)
    ]

    private static let names = """
    Bulbasaur, Ivysaur, Venusaur, Charmander, Charmeleon, Charizard, Squirtle, Wartortle, Blastoise, Caterpie, Metapod, Butterfree, Weedle, Kakuna, Beedrill, Pidgey, Pidgeotto, Pidgeot, Rattata, Raticate, Spearow, Fearow, Ekans, Arbok, Pikachu, Raichu, Sandshrew, Sandslash, Nidoran♀, Nidorina, Nidoqueen, Nidoran♂, Nidorino, Nidoking, Clefairy, Clefable, Vulpix, Ninetales, Jigglypuff, Wigglytuff, Zubat, Golbat, Oddish, Gloom, Vileplume, Paras, Parasect, Venonat, Venomoth, Diglett, Dugtrio, Meowth, Persian, Psyduck, Golduck, Mankey, Primeape, Growlithe, Arcanine, Poliwag, Poliwhirl, Poliwrath, Abra, Kadabra, Alakazam, Machop, Machoke, Machamp, Bellsprout, Weepinbell, Victreebel, Tentacool, Tentacruel, Geodude, Graveler, Golem, Ponyta, Rapidash, Slowpoke, Slowbro, Magnemite, Magneton, Farfetch'd, Doduo, Dodrio, Seel, Dewgong, Grimer, Muk, Shellder, Cloyster, Gastly, Haunter, Gengar, Onix, Drowzee, Hypno, Krabby, Kingler, Voltorb, Electrode, Exeggcute, Exeggutor, Cubone, Marowak, Hitmonlee, Hitmonchan, Lickitung, Koffing, Weezing, Rhyhorn, Rhydon, Chansey, Tangela, Kangaskhan, Horsea, Seadra, Goldeen, Seaking, Staryu, Starmie, Mr. Mime, Scyther, Jynx, Electabuzz, Magmar, Pinsir, Tauros, Magikarp, Gyarados, Lapras, Ditto, Eevee, Vaporeon, Jolteon, Flareon, Porygon, Omanyte, Omastar, Kabuto, Kabutops, Aerodactyl, Snorlax, Articuno, Zapdos, Moltres, Dratini, Dragonair, Dragonite, Mewtwo, Mew
    """.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
}
