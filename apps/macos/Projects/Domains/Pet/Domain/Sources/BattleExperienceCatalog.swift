import Foundation

/// Pinned original HGSS data; independent of modern experience-yield changes.
enum BattleExperienceCatalog {
    struct Species: Decodable {
        let dexNumber: Int
        let baseExperienceYield: Int
        let growthRate: String
        let effortYield: [Int]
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
    static let file = BattleCatalogFile<Definition>("local-battle-experience-v1")
    static let definition = try! file.read()
    static func species(dex: Int) -> Species? {
        definition.species.first { $0.dexNumber == dex }
    }
}
