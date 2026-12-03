import AppKit
import PetDomain

/// A shiny desktop pet's first frame (`PokemonSprites/<dex>-shiny.png`, made by `scripts/export-shiny-pet-colors.py`
/// from PokeAPI/sprites' Black/White normal and shiny animations).
@MainActor enum ShinyPetSprite {
    private static let cache: NSCache<NSNumber, NSImage> = {
        let cache = NSCache<NSNumber, NSImage>()
        cache.countLimit = 16
        return cache
    }()

    static func image(name: String, bundle: Bundle) -> NSImage? {
        guard let dex = KantoSpecies.species(named: name)?.dexNumber else { return nil }
        let key = NSNumber(value: dex)
        if let image = cache.object(forKey: key) { return image }
        guard let url = bundle.url(forResource: "\(dex)-shiny", withExtension: "png")
                ?? bundle.url(forResource: "\(dex)-shiny", withExtension: "png", subdirectory: "PokemonSprites"),
              let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}
