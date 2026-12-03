import AppKit
import PetDomain

/// A shiny desktop pet's first frame (`PokemonSprites/<dex>-shiny.png`, made by `scripts/export-shiny-pet-colors.py`
/// from PokeAPI/sprites' Black/White normal and shiny animations), and a shiny mini pet's icon.
@MainActor enum ShinyPetSprite {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 16
        return cache
    }()

    static func image(name: String, bundle: Bundle) -> NSImage? {
        load(name, file: { "\($0)-shiny" }, subdirectory: "PokemonSprites", bundle: bundle)
    }

    /// HGSS icons ignore shininess, so this is the HGSS icon recoloured with the species' battle-picture shiny
    /// colours (`PokemonMenuIcons/menu-<dex>-shiny.png`, `scripts/export-shiny-mini-pet-icons.py`).
    static func menuIcon(name: String, bundle: Bundle) -> NSImage? {
        load(name, file: { "menu-\($0)-shiny" }, subdirectory: "PokemonMenuIcons", bundle: bundle)
    }

    private static func load(_ name: String, file: (Int) -> String, subdirectory: String, bundle: Bundle) -> NSImage? {
        guard let dex = KantoSpecies.species(named: name)?.dexNumber else { return nil }
        let resource = file(dex)
        let key = resource as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let url = bundle.url(forResource: resource, withExtension: "png")
                ?? bundle.url(forResource: resource, withExtension: "png", subdirectory: subdirectory),
              let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}
