import AppKit
import PetDomain

/// Finite pose + affine tracks from original NARC180/NARC90. Entry clocks never use battle ticks.
struct HGSSPokemonEntry: Decodable {
    struct Record: Decodable {
        let front: Animation
        let back: Animation
    }
    struct Animation: Decodable {
        let animation: Int
        let delay: Int
        let poses: [[Int]]
        /// x,y,rotationZ,xPivot,affineW,affineH,paletteAmount,paletteColor (DS units).
        let motion: [[Int]]
        let sheets: [String: String]
        var duration: Int { max(poses.count, motion.count) }
        func sample(at tick: Int?) -> Sample {
            guard let tick, tick >= 0, tick < duration else { return .init() }
            let pose = tick < poses.count ? poses[tick] : [0, 0]
            let affine = tick < motion.count ? motion[tick] : [0, 0, 0, 0, 256, 256, 0, 0]
            return Sample(pose: pose[0], x: affine[0] + pose[1], y: affine[1],
                rotation: Double(affine[2]) * 360 / 65536, pivotX: affine[3],
                scaleX: Double(affine[4]) / 256, scaleY: Double(affine[5]) / 256,
                tint: affine[6], color: affine[7])
        }
    }
    struct Sample: Equatable {
        var pose = 0, x = 0, y = 0
        var rotation = 0.0
        var pivotX = 0
        var scaleX = 1.0, scaleY = 1.0
        var tint = 0, color = 0
    }
    let version: Int
    let sourceCommit: String
    let records: [String: Record]
    static let shared = load(bundle: .main)

    func animation(name: String, back: Bool) -> Animation? {
        guard let dex = KantoSpecies.species(named: name)?.dexNumber, let record = records[String(dex)] else { return nil }
        return back ? record.back : record.front
    }
    func duration(pokemon: GamePokemon, back: Bool) -> Int {
        animation(name: pokemon.battleAppearanceName, back: back)?.duration ?? 0
    }
    static func load(bundle: Bundle) -> Self? {
        guard let url = bundle.url(forResource: "HGSSPokemonEntry", withExtension: "json", subdirectory: "HGSSPokemonEntry")
            ?? bundle.url(forResource: "HGSSPokemonEntry", withExtension: "json"),
              let data = try? Data(contentsOf: url), let catalog = try? JSONDecoder().decode(Self.self, from: data),
              catalog.version == 1, catalog.records.count == 251,
              catalog.records.values.allSatisfy({ record in
                  [record.front, record.back].allSatisfy { animation in
                      (1...4096).contains(animation.duration) && animation.sheets["male"] != nil &&
                      animation.poses.allSatisfy { $0.count == 2 && (0...1).contains($0[0]) } &&
                      animation.motion.allSatisfy { $0.count == 8 }
                  }
              }) else { return nil }
        return catalog
    }
    @MainActor private static var catalogs: [String: Self] = [:]
    @MainActor static func cached(bundle: Bundle) -> Self? {
        if let catalog = catalogs[bundle.bundlePath] { return catalog }
        guard let catalog = load(bundle: bundle) else { return nil }
        catalogs[bundle.bundlePath] = catalog
        return catalog
    }
    @MainActor static func sample(pokemon: GamePokemon, back: Bool, tick: Int?, bundle: Bundle) -> Sample {
        cached(bundle: bundle)?.animation(name: pokemon.battleAppearanceName, back: back)?.sample(at: tick) ?? .init()
    }
    @MainActor private static let images: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>(); cache.countLimit = 512; return cache
    }()
    @MainActor static func image(pokemon: GamePokemon, back: Bool, tick: Int?, bundle: Bundle) -> NSImage? {
        image(name: pokemon.battleSpeciesName == nil ? pokemon.appearanceName : pokemon.battleAppearanceName, back: back, female: pokemon.battleAppearanceGender == .female,
              shiny: pokemon.isShiny, tick: tick, bundle: bundle)
    }
    /// `shiny` picks the `-shiny` sheet: the same characters with the shiny palette (`GetMonSpriteCharAndPlttNarcIdsEx`).
    @MainActor static func image(name: String, back: Bool, female: Bool = false, shiny: Bool = false, tick: Int? = nil, bundle: Bundle) -> NSImage? {
        guard let animation = cached(bundle: bundle)?.animation(name: PokemonAppearance.speciesName(name), back: back),
              var normal = animation.sheets[female ? "female" : "male"] ?? animation.sheets["male"] else { return nil }
        // Unown's forms share the species animation; only the sheet differs (`201-front-male` → `201-k-front-male`).
        if let form = PokemonAppearance.form(name), let dash = normal.firstIndex(of: "-") {
            normal.insert(contentsOf: "-\(form)", at: dash)
        }
        let sheet = shiny ? normal + "-shiny" : normal
        let pose = animation.sample(at: tick).pose
        let key = "\(bundle.bundlePath):\(sheet):\(pose)" as NSString
        if let hit = images.object(forKey: key) { return hit }
        guard let url = bundle.url(forResource: sheet, withExtension: "png", subdirectory: "HGSSPokemonEntry")
            ?? bundle.url(forResource: sheet, withExtension: "png"), let source = NSImage(contentsOf: url),
              let cg = source.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let crop = cg.cropping(to: CGRect(x: pose * 80, y: 0, width: 80, height: 80)) else { return nil }
        let result = NSImage(cgImage: crop, size: NSSize(width: 80, height: 80))
        images.setObject(result, forKey: key)
        return result
    }
}
