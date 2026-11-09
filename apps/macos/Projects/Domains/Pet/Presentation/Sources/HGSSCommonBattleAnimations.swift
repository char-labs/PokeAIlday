import Foundation

/// Original archive61 status scripts; distinct from move IDs in archive10.
struct HGSSCommonBattleAnimations: Decodable {
    let version: Int
    let sourceCommit: String
    let sourceSHA256: String
    let memberSHA256: String
    let scripts: [String: HGSSMoveScript]

    @MainActor private static var catalogs: [String: Self] = [:]
    @MainActor static func load(bundle: Bundle) -> Self? {
        if let hit = catalogs[bundle.bundlePath] { return hit }
        guard let url = bundle.url(forResource: "HGSSCommonBattleAnimations", withExtension: "json"),
              let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(Self.self, from: data),
              value.version == 1 else { return nil }
        catalogs[bundle.bundlePath] = value
        return value
    }
}
