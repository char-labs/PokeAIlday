import Foundation

/// NARC9 controller/palette pairs from overlay07 E9D4/E914.
struct HGSSBackgroundPaletteCycles: Decodable {
    struct Cycle: Decodable {
        let controllerID: Int
        let paletteID: Int
        let sequence: [Int]
        let durations: [Int]
        let palettes: [[Int]]
        let indexImages: [String]

        /// Age0 is construction. On first callback the source's counter255
        /// forces sequence0 to load; later waits use the NEXT sequence duration.
        func palette(at age: Int) -> [Int]? {
            guard age >= 1, !sequence.isEmpty, sequence.count == durations.count else { return nil }
            let holds = sequence.indices.map { max(1, durations[($0 + 1) % durations.count] - 1) }
            let total = holds.reduce(0, +)
            guard total > 0 else { return nil }
            var position = (age - 1) % total
            for index in sequence.indices {
                if position < holds[index] {
                    let palette = sequence[index]
                    return palettes.indices.contains(palette) ? palettes[palette] : nil
                }
                position -= holds[index]
            }
            return nil
        }
    }
    let version: Int
    let sourceCommit: String
    let cycles: [String: Cycle]

    static func load(bundle: Bundle) -> Self? {
        guard let url = bundle.url(forResource: "HGSSBackgroundPaletteCycles", withExtension: "json", subdirectory: "HGSSBattleBackgrounds")
                ?? bundle.url(forResource: "HGSSBackgroundPaletteCycles", withExtension: "json"),
              let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(Self.self, from: data), value.version == 1 else { return nil }
        return value
    }
}
