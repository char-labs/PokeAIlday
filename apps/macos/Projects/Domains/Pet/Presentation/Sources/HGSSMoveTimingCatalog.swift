import Foundation

// Retain script wait lengths without bundling or playing audio clips.
struct HGSSMoveTimingCatalog: Decodable {
    let sourceCommit: String
    let soundFrames: [String: Int]
    let cryFrames: [String: Int]
    let cryVariantFrames: [String: Int]

    static func load(bundle: Bundle) -> Self? {
        guard let url = bundle.url(forResource: "HGSSMoveTiming", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func soundDuration(id: Int) -> Int? {
        // Exported PCM lengths use60 video frames/sec; the script task runs at30Hz.
        soundFrames[String(id)].map { $0 < 0 ? Int.max : ($0 + 1) / 2 }
    }

    func cryDuration(dex: Int, mode: Int) -> Int? {
        mode == 0 ? cryFrames[String(dex)] : cryVariantFrames["\(dex):\(mode)"]
    }
}
