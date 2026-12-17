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
        LocalBattleCatalog.stats.species.first { $0.dexNumber == dexNumber }?.captureRate ?? 120
    }

    public static let catalog: [KantoSpecies] = names.enumerated().map { index, name in
        KantoSpecies(
            dexNumber: index + 1,
            name: name,
            evolution: levelEvolutions[index + 1]
        )
    }

    /// HGSS `evo.json` EVO_TRADE with a target in this catalog: Kadabra, Machoke, Graveler, Haunter.
    /// The held-item trades (King's Rock, Metal Coat, …) wait for the Johto evolution stage.
    public static let tradeEvolutions: [Int: Int] = [64: 65, 67: 68, 75: 76, 93: 94]

    public var tradeEvolution: KantoSpecies? { Self.tradeEvolutions[dexNumber].flatMap(Self.species(dexNumber:)) }

    /// HGSS `evo.json` EVO_TRADE_ITEM within #1-251: traded while holding the item, which is used up.
    public static let heldItemTradeEvolutions: [Int: (item: InventoryItem, target: Int)] = [
        61: (.kingsRock, 186), 79: (.kingsRock, 199), 95: (.metalCoat, 208), 123: (.metalCoat, 212),
        117: (.dragonScale, 230), 137: (.upGrade, 233),
    ]

    /// The species and used-up item when a Pokémon holding `heldItem` arrives by trade (King's Rock, Metal Coat, …).
    public static func heldItemTradeEvolution(of speciesName: String, holding heldItem: String?) -> (target: KantoSpecies, item: InventoryItem)? {
        guard let dex = species(named: speciesName)?.dexNumber, let route = heldItemTradeEvolutions[dex],
              route.item.heldID == heldItem, let target = species(dexNumber: route.target) else { return nil }
        return (target, route.item)
    }

    /// What arriving by trade evolves this species into, given what it holds.
    func tradeEvolution(holding heldItem: String?) -> KantoSpecies? {
        if let target = tradeEvolution { return target }
        guard let route = Self.heldItemTradeEvolutions[dexNumber], route.item.heldID == heldItem else { return nil }
        return Self.species(dexNumber: route.target)
    }

    private static let dexByName = Dictionary(uniqueKeysWithValues: catalog.map { ($0.name, $0.dexNumber) })

    public static func species(dexNumber: Int) -> KantoSpecies? {
        guard dexNumber > 0, dexNumber <= catalog.count else { return nil }
        return catalog[dexNumber - 1]
    }

    public static func species(named name: String) -> KantoSpecies? {
        dexByName[name].flatMap(species(dexNumber:))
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
        147: .init(targetDexNumber: 148, minimumLevel: 30), 148: .init(targetDexNumber: 149, minimumLevel: 55),
        // Johto stage 3: every HGSS EVO_LEVEL touching #152-251. Tyrogue (Lv.20, by stats) is `PetProgression`'s.
        152: .init(targetDexNumber: 153, minimumLevel: 16), 153: .init(targetDexNumber: 154, minimumLevel: 32),
        155: .init(targetDexNumber: 156, minimumLevel: 14), 156: .init(targetDexNumber: 157, minimumLevel: 36),
        158: .init(targetDexNumber: 159, minimumLevel: 18), 159: .init(targetDexNumber: 160, minimumLevel: 30),
        161: .init(targetDexNumber: 162, minimumLevel: 15), 163: .init(targetDexNumber: 164, minimumLevel: 20),
        165: .init(targetDexNumber: 166, minimumLevel: 18), 167: .init(targetDexNumber: 168, minimumLevel: 22),
        170: .init(targetDexNumber: 171, minimumLevel: 27), 177: .init(targetDexNumber: 178, minimumLevel: 25),
        179: .init(targetDexNumber: 180, minimumLevel: 15), 180: .init(targetDexNumber: 181, minimumLevel: 30),
        183: .init(targetDexNumber: 184, minimumLevel: 18), 187: .init(targetDexNumber: 188, minimumLevel: 18),
        188: .init(targetDexNumber: 189, minimumLevel: 27), 194: .init(targetDexNumber: 195, minimumLevel: 20),
        204: .init(targetDexNumber: 205, minimumLevel: 31), 209: .init(targetDexNumber: 210, minimumLevel: 23),
        216: .init(targetDexNumber: 217, minimumLevel: 30), 218: .init(targetDexNumber: 219, minimumLevel: 38),
        220: .init(targetDexNumber: 221, minimumLevel: 33), 223: .init(targetDexNumber: 224, minimumLevel: 25),
        228: .init(targetDexNumber: 229, minimumLevel: 24), 231: .init(targetDexNumber: 232, minimumLevel: 25),
        238: .init(targetDexNumber: 124, minimumLevel: 30), 239: .init(targetDexNumber: 125, minimumLevel: 30),
        240: .init(targetDexNumber: 126, minimumLevel: 30), 246: .init(targetDexNumber: 247, minimumLevel: 30),
        247: .init(targetDexNumber: 248, minimumLevel: 55)
    ]

    private static let names = """
    Bulbasaur, Ivysaur, Venusaur, Charmander, Charmeleon, Charizard, Squirtle, Wartortle, Blastoise, Caterpie, Metapod, Butterfree, Weedle, Kakuna, Beedrill, Pidgey, Pidgeotto, Pidgeot, Rattata, Raticate, Spearow, Fearow, Ekans, Arbok, Pikachu, Raichu, Sandshrew, Sandslash, Nidoran♀, Nidorina, Nidoqueen, Nidoran♂, Nidorino, Nidoking, Clefairy, Clefable, Vulpix, Ninetales, Jigglypuff, Wigglytuff, Zubat, Golbat, Oddish, Gloom, Vileplume, Paras, Parasect, Venonat, Venomoth, Diglett, Dugtrio, Meowth, Persian, Psyduck, Golduck, Mankey, Primeape, Growlithe, Arcanine, Poliwag, Poliwhirl, Poliwrath, Abra, Kadabra, Alakazam, Machop, Machoke, Machamp, Bellsprout, Weepinbell, Victreebel, Tentacool, Tentacruel, Geodude, Graveler, Golem, Ponyta, Rapidash, Slowpoke, Slowbro, Magnemite, Magneton, Farfetch'd, Doduo, Dodrio, Seel, Dewgong, Grimer, Muk, Shellder, Cloyster, Gastly, Haunter, Gengar, Onix, Drowzee, Hypno, Krabby, Kingler, Voltorb, Electrode, Exeggcute, Exeggutor, Cubone, Marowak, Hitmonlee, Hitmonchan, Lickitung, Koffing, Weezing, Rhyhorn, Rhydon, Chansey, Tangela, Kangaskhan, Horsea, Seadra, Goldeen, Seaking, Staryu, Starmie, Mr. Mime, Scyther, Jynx, Electabuzz, Magmar, Pinsir, Tauros, Magikarp, Gyarados, Lapras, Ditto, Eevee, Vaporeon, Jolteon, Flareon, Porygon, Omanyte, Omastar, Kabuto, Kabutops, Aerodactyl, Snorlax, Articuno, Zapdos, Moltres, Dratini, Dragonair, Dragonite, Mewtwo, Mew,
    Chikorita, Bayleef, Meganium, Cyndaquil, Quilava, Typhlosion, Totodile, Croconaw, Feraligatr, Sentret, Furret, Hoothoot, Noctowl, Ledyba, Ledian, Spinarak, Ariados, Crobat, Chinchou, Lanturn, Pichu, Cleffa, Igglybuff, Togepi, Togetic, Natu, Xatu, Mareep, Flaaffy, Ampharos, Bellossom, Marill, Azumarill, Sudowoodo, Politoed, Hoppip, Skiploom, Jumpluff, Aipom, Sunkern, Sunflora, Yanma, Wooper, Quagsire, Espeon, Umbreon, Murkrow, Slowking, Misdreavus, Unown, Wobbuffet, Girafarig, Pineco, Forretress, Dunsparce, Gligar, Steelix, Snubbull, Granbull, Qwilfish, Scizor, Shuckle, Heracross, Sneasel, Teddiursa, Ursaring, Slugma, Magcargo, Swinub, Piloswine, Corsola, Remoraid, Octillery, Delibird, Mantine, Skarmory, Houndour, Houndoom, Kingdra, Phanpy, Donphan, Porygon2, Stantler, Smeargle, Tyrogue, Hitmontop, Smoochum, Elekid, Magby, Miltank, Blissey, Raikou, Entei, Suicune, Larvitar, Pupitar, Tyranitar, Lugia, Ho-Oh, Celebi
    """.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
}
