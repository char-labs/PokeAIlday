import Foundation
import PetDomain

/// Source NARC18089-byte records and NARC5 height members. No silhouette inference.
struct HGSSPokemonPictureMetadata: Decodable {
    struct Record: Decodable, Equatable {
        let shadowHeight: Int
        let shadowXOffset: Int
        /// 0 means no shadow;1–3 select the original shadow atlas row.
        let shadowSize: Int?
        let backFemaleYOffset: Int?
        let backMaleYOffset: Int?
        let frontFemaleYOffset: Int?
        let frontMaleYOffset: Int?

        /// FAA0 returns this NARC5 alignment value; it is not an opaque-pixel foot row.
        func spriteYOffset(back: Bool, female: Bool) -> Int? {
            back ? (female ? backFemaleYOffset : backMaleYOffset) : (female ? frontFemaleYOffset : frontMaleYOffset)
        }
        /// Original single-battle layout:377F4/377DC,612A4 and Pokepic_DrawAll.
        func bodyCenterDS(back: Bool, female: Bool) -> CGPoint? {
            guard let offset = spriteYOffset(back: back, female: female) else { return nil }
            return CGPoint(x: back ? 64 : 192, y: (back ? 112 : 50) + offset - (back ? 0 : shadowHeight))
        }
        func footDistance(back: Bool, female: Bool) -> Int? {
            spriteYOffset(back: back, female: female).map { 40 - $0 }
        }
    }
    let version: Int
    let sourceCommit: String
    let recordSize: Int
    let records: [String: Record]
    static let shared = load(bundle: .main)

    func record(speciesID: Int) -> Record? { records[String(speciesID)] }

    @MainActor private static var catalogs: [String: Self] = [:]
    @MainActor static func loadCached(bundle: Bundle = .main) -> Self? {
        if let catalog = catalogs[bundle.bundlePath] { return catalog }
        guard let catalog = load(bundle: bundle) else { return nil }
        catalogs[bundle.bundlePath] = catalog
        return catalog
    }
    @MainActor static func footDistance(pokemon: GamePokemon, back: Bool, bundle: Bundle = .main) -> Double? {
        guard let dex = KantoSpecies.species(named: pokemon.battleAppearanceName)?.dexNumber,
              let record = loadCached(bundle: bundle)?.record(speciesID: dex),
              let value = record.footDistance(back: back, female: pokemon.battleAppearanceGender == .female) else { return nil }
        return Double(value)
    }

    @MainActor static func bodyCenter(pokemon: GamePokemon, back: Bool, bundle: Bundle = .main) -> CGPoint? {
        guard let dex = KantoSpecies.species(named: pokemon.battleAppearanceName)?.dexNumber,
              let center = loadCached(bundle: bundle)?.record(speciesID: dex)?.bodyCenterDS(back: back, female: pokemon.battleAppearanceGender == .female) else { return nil }
        return CGPoint(x: center.x * 2, y: center.y * 2)
    }

    @MainActor static func shadowHeight(pokemon: GamePokemon, back: Bool, bundle: Bundle = .main) -> Int? {
        if back { return 0 }
        guard let dex = KantoSpecies.species(named: pokemon.battleAppearanceName)?.dexNumber else { return nil }
        return loadCached(bundle: bundle)?.record(speciesID: dex)?.shadowHeight
    }

    @MainActor static func picturePoint(pokemon: GamePokemon, back: Bool, bundle: Bundle = .main) -> CGPoint? {
        guard let dex = KantoSpecies.species(named: pokemon.battleAppearanceName)?.dexNumber,
              let record = loadCached(bundle: bundle)?.record(speciesID: dex),
              let offset = record.spriteYOffset(back: back, female: pokemon.battleAppearanceGender == .female) else { return nil }
        return CGPoint(x: back ? 128 : 384, y: ((back ? 112 : 50) + offset) * 2)
    }

    static func load(bundle: Bundle) -> Self? {
        guard let url = bundle.url(forResource: "HGSSPokemonPictureMetadata", withExtension: "json", subdirectory: "HGSSPokemonPictureMetadata")
                ?? bundle.url(forResource: "HGSSPokemonPictureMetadata", withExtension: "json"),
              let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(Self.self, from: data),
              value.version == 1, value.recordSize == 89 else { return nil }
        return value
    }
}
