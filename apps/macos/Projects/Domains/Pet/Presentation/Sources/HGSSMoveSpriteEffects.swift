import AppKit
import Foundation

/// Original NARC22/23/24/25 move sprites, assembled from NCGR/NCLR/NCER cells
/// and NANR durations. Sprite task choreography is interpreted separately.
struct HGSSMoveSpriteEffects: Decodable {
    struct Frame: Decodable, Equatable {
        let image: String
        let originX: Int
        let originY: Int
        let width: Int
        let height: Int
        let cell: Int
        let duration: Int
    }
    struct Sequence: Decodable {
        let playMode: Int
        let loopStart: Int
        let frames: [Frame]
        var duration: Int { frames.reduce(0) { $0 + $1.duration } }
    }
    struct Resource: Decodable {
        let resourceIDs: [Int]
        let sequences: [Sequence]

        func duration(sequence: Int = 0) -> Int {
            sequences.indices.contains(sequence) ? sequences[sequence].duration : 0
        }
        func loops(sequence: Int = 0) -> Bool {
            sequences.indices.contains(sequence) && sequences[sequence].playMode == 2
        }
        func isFinished(at tick: Int, sequence: Int = 0) -> Bool {
            guard sequences.indices.contains(sequence) else { return true }
            return !loops(sequence: sequence) && tick >= duration(sequence: sequence)
        }
        func frame(at tick: Int, sequence: Int = 0) -> Frame? {
            guard sequences.indices.contains(sequence) else { return nil }
            let animation = sequences[sequence]
            guard !animation.frames.isEmpty, animation.duration > 0 else { return nil }
            var elapsed = max(0, tick)
            if animation.playMode == 2 {
                let prefix = animation.frames.prefix(animation.loopStart).reduce(0) { $0 + $1.duration }
                let loopDuration = animation.duration - prefix
                if elapsed >= prefix, loopDuration > 0 { elapsed = prefix + (elapsed - prefix) % loopDuration }
            } else { elapsed = min(elapsed, animation.duration - 1) }
            for frame in animation.frames {
                if elapsed < frame.duration { return frame }
                elapsed -= frame.duration
            }
            return animation.frames.last
        }
    }
    struct Diagnostic: Decodable {
        let moves: [Int]
        let reason: String
    }
    let version: Int
    let sourceCommit: String
    let sources: [String: String]
    let resources: [String: Resource]
    let moves: [String: [String]]
    let diagnostics: [String: Diagnostic]

    static let shared = load(bundle: .main)

    static func load(bundle: Bundle) -> Self? {
        guard let url = bundle.url(forResource: "HGSSMoveSpriteEffects", withExtension: "json", subdirectory: "HGSSMoveSprites")
                ?? bundle.url(forResource: "HGSSMoveSpriteEffects", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(Self.self, from: data), catalog.version == 1 else { return nil }
        return catalog
    }

    func resource(for ids: [Int]) -> Resource? {
        guard ids.count >= 4 else { return nil }
        return resources[ids.prefix(4).map(String.init).joined(separator: "-")]
    }

    @MainActor
    func image(for frame: Frame, bundle: Bundle = .main) -> NSImage? {
        HGSSMoveSpriteImageCache.shared.image(name: frame.image, bundle: bundle)
    }

    /// The cell's overlapping OBJs side by side in OAM order (exporter `-objects` sheet).
    @MainActor
    func objectSheet(for frame: Frame, bundle: Bundle = .main) -> NSImage? {
        HGSSMoveSpriteImageCache.shared.image(name: frame.image + "-objects", bundle: bundle)
    }
}

@MainActor
private final class HGSSMoveSpriteImageCache {
    static let shared = HGSSMoveSpriteImageCache()
    private let images: NSCache<NSString, NSImage> = {
        let result = NSCache<NSString, NSImage>(); result.countLimit = 128; return result
    }()
    func image(name: String, bundle: Bundle) -> NSImage? {
        let key = (bundle.bundlePath + "/" + name) as NSString
        if let image = images.object(forKey: key) { return image }
        guard let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "HGSSMoveSprites")
                ?? bundle.url(forResource: name, withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return nil }
        images.setObject(image, forKey: key)
        return image
    }
}
