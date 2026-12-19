import Foundation

/// Johto stage 6 (spec 2026-12-17-johto-generation decision 15): Unown's 28 forms, collected apart from the Pokédex.
public enum UnownForm {
    public static let dexNumber = 201
    public static let letters = "abcdefghijklmnopqrstuvwxyz".map(String.init)
    /// The asset and save names; `!` and `?` follow the 26 letters.
    public static let all = letters + ["exclamation", "question"]
}

public extension TrainerGame {
    /// Forms caught so far, in the order they were caught; kept after release or trade.
    var collectedUnownForms: [String] { unownForms }
}

extension TrainerGame {
    /// Half the draws come from forms not caught yet; `!` and `?` join once A–Z are all caught.
    /// Its own stream, so a seed's other encounters stay the same.
    func localUnownForm(seed: UInt64) -> String {
        var random = LocalBattleRandom(state: seed ^ 0x556E_6F77_6E00_00C9)
        let open = Set(UnownForm.letters).isSubset(of: unownForms) ? UnownForm.all : UnownForm.letters
        let missing = open.filter { !unownForms.contains($0) }
        if !missing.isEmpty, random.next(2) == 0 { return missing[random.next(missing.count)] }
        return open[random.next(open.count)]
    }

    /// An Unown without a form (none were made before stage 6) counts as A.
    mutating func recordUnownForm(of pet: GamePokemon) {
        guard pet.name == "Unown" else { return }
        let form = pet.unownForm ?? "a"
        if !unownForms.contains(form) { unownForms.append(form) }
    }
}

public extension GamePokemon {
    /// The name the picture loaders take: `Unown#k` for an Unown form other than A, the species name otherwise.
    var appearanceName: String {
        guard name == "Unown", let form = unownForm, form != "a" else { return name }
        return "\(name)#\(form)"
    }
}

/// Picture file names for an `appearanceName`.
public enum PokemonAppearance {
    public static func speciesName(_ appearanceName: String) -> String {
        String(appearanceName.split(separator: "#", maxSplits: 1).first ?? "")
    }

    public static func form(_ appearanceName: String) -> String? {
        let parts = appearanceName.split(separator: "#", maxSplits: 1)
        return parts.count == 2 ? String(parts[1]) : nil
    }

    /// `201-k` for Unown K, `25` for Pikachu: the stem of `PokemonSprites`, `menu-…` and `HGSSPokemonEntry` files.
    public static func fileKey(_ appearanceName: String) -> String? {
        guard let dex = KantoSpecies.species(named: speciesName(appearanceName))?.dexNumber else { return nil }
        return form(appearanceName).map { "\(dex)-\($0)" } ?? String(dex)
    }
}
