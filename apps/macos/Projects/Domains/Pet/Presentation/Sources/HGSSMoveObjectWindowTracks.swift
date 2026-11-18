import CoreGraphics
import Foundation

/// Native80–83: original BG2 artwork clipped by a copied Pokémon's OBJ-window pixels.
/// Source31874/318A0/318CC/318F8,3174C,31524 and315C0.
struct HGSSMoveObjectWindowTracks {
    struct Artwork: Decodable, Equatable {
        let image: String
        let characterID: Int
        let paletteID: Int
        let screenID: Int
        let width: Int
        let height: Int
    }
    struct Catalog: Decodable {
        let version: Int
        let sourceCommit: String
        let resources: [String: Artwork]
        static func load(bundle: Bundle) -> Self? {
            guard let url = bundle.url(forResource: "HGSSNativeWindowArtwork", withExtension: "json", subdirectory: "HGSSNativeWindowArtwork")
                    ?? bundle.url(forResource: "HGSSNativeWindowArtwork", withExtension: "json"),
                  let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(Self.self, from: data), value.version == 1 else { return nil }
            return value
        }
    }
    struct Sample: Equatable {
        let artworkGroup: Int
        let scrollDS: CGPoint
        let backgroundVisible: Bool
        let windowEnabled: Bool
        let alphaA: Int?
        let alphaB: Int?
        let animationTick: Int
        let clonesHidden: Bool
        let objectWindowSlot = 1
        let backgroundLayer = 2
        let backgroundPriority = 1
        let cloneBGPriority = 2
        let hiddenSinglesCloneSlot = 2
        let firstTargetPlanes = 0x04
        let secondTargetPlanes = 0x39
        /// WINOUT: outside BG0/BG1/BG3/OBJ/effects; OBJ-window BG1/BG2/OBJ/effects.
        var outsidePlanes: Int { windowEnabled ? 0x3b : 0x1f }
        var insideObjectPlanes: Int { windowEnabled ? 0x36 : 0x1f }
    }
    static func duration(taskID: Int, args: [Int]) -> Int? {
        guard (80...83).contains(taskID), args.count >= 2, (0...3).contains(args[0]), args[1] == 0 || args[1] == 1 else { return nil }
        return 38
    }
    /// The constructor's window, BG2 and clone writes reach the display one
    /// frame later; the reference capture still shows the plain picture at age 0.
    static func sample(taskID: Int, args: [Int], at age: Int) -> Sample? {
        guard age >= 1, duration(taskID: taskID, args: args) != nil else { return nil }
        let velocity = taskID == 83 ? -6 : taskID == 81 ? -3 : 3
        let cleanup = age >= 36, fade = min(12, max(0, age - 23))
        return Sample(artworkGroup: args[0], scrollDS: cleanup ? .zero : CGPoint(x: 0, y: velocity * (age + 1)),
                      backgroundVisible: age < 35, windowEnabled: !cleanup,
                      alphaA: age == 0 ? nil : 12 - fade, alphaB: age == 0 ? nil : 4 + fade,
                      // 315C0 clears the clones' draw flags in the same callback that clears BG2, but
                      // they leave OAM only at the next DrawSprites, so their OBJ window still masks
                      // BG0 for one more tick (move 217 variant 1 capture).
                      animationTick: min(36, age + 1), clonesHidden: age >= 36)
    }
}
