import Foundation

// Retain script wait lengths without bundling or playing audio clips.
struct HGSSMoveTimingCatalog: Decodable {
    let sourceCommit: String
    let soundFrames: [String: Int]
    let soundPlayers: [String: Int]?
    let cryFrames: [String: Int]
    let cryVariantFrames: [String: Int]

    static func load(bundle: Bundle) -> Self? {
        guard let url = bundle.url(forResource: "HGSSMoveTiming", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func soundDuration(id: Int) -> Int? {
        // Native SE spans count display frames. The script task advances every two frames.
        soundFrames[String(id)].map { $0 < 0 ? Int.max : ($0 + 1) / 2 }
    }

    func soundPlayer(id: Int) -> Int? {
        soundPlayers?[String(id)]
    }

    func cryDuration(dex: Int, mode: Int) -> Int? {
        // Cry spans include startup and the wait callback's observation tick.
        mode == 0 ? cryFrames[String(dex)] : cryVariantFrames["\(dex):\(mode)"]
    }
}
