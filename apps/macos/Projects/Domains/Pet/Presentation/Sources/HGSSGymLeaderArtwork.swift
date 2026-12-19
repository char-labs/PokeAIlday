import AppKit
import PetDomain
import SwiftUI

/// `HGSSGymLeaderArtwork/gym-leader-artwork-manifest.json` from `scripts/export-hgss-gym-leader-artwork.py`:
/// leader front pictures (a/0/5/8), the gym cut-in (a/1/0/9) and the party gauge (a/0/0/8). DS pixels.
struct HGSSGymLeaderArtwork: Decodable {
    struct Cell: Decodable { let image: String; let originX: CGFloat; let originY: CGFloat; let width: CGFloat; let height: CGFloat }
    struct Step: Decodable { let cell: Int; let duration: Int; let x: CGFloat; let y: CGFloat }
    struct Sequence: Decodable { let frames: [Step] }
    struct Sprite: Decodable { let cells: [Cell]; let sequences: [Sequence] }
    struct Leader: Decodable { let bannerSlot: Int?; let front: Sprite; let mugshot: Sprite? }
    struct Banner: Decodable { let image: String; let top: CGFloat; let width: CGFloat; let height: CGFloat }
    let leaders: [String: Leader]
    let banners: [Banner]
    let vs: Sprite
    let redTransition: Sprite?
    /// The trainer encounter transitions' Poké Balls (`HGSSTrainerEncounterTransition`).
    let trainerDayTransition: Sprite?
    let trainerNightTransition: Sprite?
    let partyGauge: Sprite

    /// Whether the battle start shows the VS cut-in: a mugshot to slide in, or Red's own wipe. Silver, the Elite Four
    /// and Lance have no HGSS mugshot and start like any trainer (user decision 2026-12-19).
    func hasCutIn(_ gymId: String) -> Bool {
        gymId == SpecialTrainer.red.rawValue || leaders[gymId]?.mugshot != nil
    }

    @MainActor private static var cache: [URL: HGSSGymLeaderArtwork] = [:]
    @MainActor private static var images: [String: NSImage] = [:]

    @MainActor static func load(bundle: Bundle) -> HGSSGymLeaderArtwork? {
        guard let url = bundle.url(forResource: "gym-leader-artwork-manifest", withExtension: "json", subdirectory: "HGSSGymLeaderArtwork")
            ?? bundle.url(forResource: "gym-leader-artwork-manifest", withExtension: "json") else { return nil }
        if let cached = cache[url] { return cached }
        guard let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        cache[url] = value
        return value
    }

    @MainActor static func image(_ name: String, bundle: Bundle) -> NSImage? {
        let key = bundle.bundlePath + "/" + name
        if let cached = images[key] { return cached }
        guard let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "HGSSGymLeaderArtwork")
            ?? bundle.url(forResource: name, withExtension: "png"), let image = NSImage(contentsOf: url) else { return nil }
        images[key] = image
        return image
    }

    /// The step of a sequence at a 60 Hz tick (NANR durations are 60 Hz units); holds the last step.
    static func step(_ sequence: Sequence, at tick: Int) -> Step? {
        var remaining = max(0, tick)
        for step in sequence.frames {
            if remaining < step.duration { return step }
            remaining -= step.duration
        }
        return sequence.frames.last
    }

    static func duration(_ sequence: Sequence) -> Int { sequence.frames.reduce(0) { $0 + $1.duration } }
}

/// Draws one cell with its NCER origin at a DS position, two points per DS pixel.
struct HGSSArtworkCell: View {
    let cell: HGSSGymLeaderArtwork.Cell
    let x: CGFloat
    let y: CGFloat
    let bundle: Bundle
    var scale: CGFloat = 1
    /// Clockwise, around the same point as `scale`.
    var rotation: Angle = .zero

    var body: some View {
        if let image = HGSSGymLeaderArtwork.image(cell.image, bundle: bundle) {
            let anchor = UnitPoint(x: -cell.originX / cell.width, y: -cell.originY / cell.height)
            Image(nsImage: image).resizable().interpolation(.none)
                .frame(width: cell.width * 2, height: cell.height * 2)
                .scaleEffect(scale, anchor: anchor)
                .rotationEffect(rotation, anchor: anchor)
                .position(x: (x + cell.originX + cell.width / 2) * 2, y: (y + cell.originY + cell.height / 2) * 2)
        }
    }
}
