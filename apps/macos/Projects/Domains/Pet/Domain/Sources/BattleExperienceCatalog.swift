import Foundation

/// Pinned original HGSS data; independent of modern experience-yield changes.
enum BattleExperienceCatalog {
    struct Species: Decodable {
        let dexNumber: Int
        let baseExperienceYield: Int
        let growthRate: String
    }
    struct SourceFile: Decodable {
        let path: String
        let sha256: String
    }
    struct Definition: Decodable {
        let sourceRepository: String
        let sourceCommit: String
        let generation: Int
        let sourceFiles: [SourceFile]
        let species: [Species]
        let growthTables: [String: [Int]]
    }
    private final class ResourceAnchor {}
    static let definition: Definition = {
        let url = Bundle(for: ResourceAnchor.self).url(forResource:"local-battle-experience-v1",withExtension:"json")!
        return try! JSONDecoder().decode(Definition.self,from:Data(contentsOf:url))
    }()
    static func species(dex: Int) -> Species? {
        definition.species.first { $0.dexNumber == dex }
    }
}
