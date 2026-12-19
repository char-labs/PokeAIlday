import AppKit
import PetDomain
import SwiftUI

/// The case opening, built from the pre-rendered plates (Task 5 ruling 2026-12-18): the camera moves in on the chosen
/// case of the choose plate, then cuts to that region's half-open plate and to its open plate, each cut hidden under a
/// warm light that blooms from the case (the plates' cameras differ, so a cross-fade would double the lid), and the
/// balls pop in. Only one plate is ever drawn.
/// Played in real time; closing plays the same frames backwards. App-authored timing (spec "연출 시간").
struct StarterCaseOpening: Equatable {
    /// Choose-plate camera: 1 at rest, larger as it moves in on the case.
    var zoom: CGFloat = 1
    /// 0...1 of the way the case centre travels to `caseTarget`.
    var pan: CGFloat = 0
    /// The case's 1 DS-pixel shake while the clasps spring.
    var shake: CGFloat = 0
    /// The one plate drawn in this frame.
    var plate: StarterCasePlates.Kind = .choose
    /// 0 none ... 1 the light covers the whole panel (the plate is swapped only under full cover).
    var bloom: Double = 0
    /// Per ball, 0 hidden ... 1 settled in its loop.
    var balls: [Double] = [0, 0, 0]

    static let clasps: TimeInterval = 0.25
    static let duration: TimeInterval = 1.6
    static let reducedDuration: TimeInterval = 0.25

    static func duration(reducedMotion: Bool) -> TimeInterval { reducedMotion ? reducedDuration : duration }

    static let finished = StarterCaseOpening(zoom: 1.75, pan: 1, plate: .open, balls: [1, 1, 1])
    /// The two cuts: choose → half-open, half-open → open. Around each, the light covers the panel for `bloomHold`
    /// on either side (two frames at 30 fps), and rises before and falls after over `bloomRise` (the blooms meet,
    /// never overlap, midway between the cuts).
    static let cuts: [TimeInterval] = [0.85, 1.15]
    static let bloomHold: TimeInterval = 0.07
    static let bloomRise: TimeInterval = 0.08

    static func frame(elapsed: TimeInterval, reducedMotion: Bool) -> StarterCaseOpening {
        guard elapsed.isFinite else { return finished }
        let t = max(0, elapsed)
        if reducedMotion {
            // The open plate at once; only the balls fade in.
            let fade = min(1, t / reducedDuration)
            return StarterCaseOpening(plate: .open, balls: Array(repeating: fade, count: 3))
        }
        func progress(_ start: TimeInterval, _ length: TimeInterval) -> Double { min(1, max(0, (t - start) / length)) }
        let camera = 1 - pow(1 - progress(clasps, 0.7), 2) // ease out
        var frame = StarterCaseOpening()
        frame.shake = t < clasps && Int(t / 0.05) % 2 == 1 ? 1 : 0
        // Zoom until the closed case is about as large as on the half-open plate.
        frame.zoom = 1 + (maxZoom - 1) * camera
        frame.pan = camera
        frame.plate = t < cuts[0] ? .choose : t < cuts[1] ? .opening : .open
        frame.bloom = cuts.map { 1 - min(1, max(0, abs(t - $0) - bloomHold) / bloomRise) }.max() ?? 0
        frame.balls = (0..<3).map { progress(1.3 + 0.1 * Double($0), 0.1) }
        return frame
    }

    static let maxZoom: CGFloat = 1.75
    /// Where the camera brings the chosen case's centre: matched to the handle on each half-open plate.
    static func caseTarget(_ region: StarterRegion) -> CGPoint {
        region == .kanto ? CGPoint(x: 255, y: 221) : CGPoint(x: 261, y: 235)
    }

    /// The choose plate's offset for this frame, kept so the scaled plate always covers the whole panel.
    func offset(region: StarterRegion, canvas: CGSize) -> CGSize {
        let c = StarterCasePlates.caseCenter(region)
        let target = Self.caseTarget(region)
        let scale = plateScale
        func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { min(high, max(low, value)) }
        let x = (target.x - c.x) * pan + shake * HGSS.ds(1) * (c.x < canvas.width / 2 ? -1 : 1)
        let y = (target.y - c.y) * pan
        return CGSize(width: clamp(x, -(canvas.width - c.x) * (scale - 1), c.x * (scale - 1)),
                      height: clamp(y, -(canvas.height - c.y) * (scale - 1), c.y * (scale - 1)))
    }
    /// The shake also scales the plate by 2%, so its 2-point offset never shows an edge.
    var plateScale: CGFloat { max(zoom, shake > 0 ? 1.02 : 1) }
}

/// The seven plates (1024×768, 2× the panel) and where their cases and loops are, in panel points.
/// Measured on the plates in private-assets on 2026-12-18; the plates hold no balls, cursor, rings or text.
enum StarterCasePlates {
    enum Kind { case choose, opening, open, reward }

    static func name(_ kind: Kind, _ region: StarterRegion) -> String {
        switch kind {
        case .choose: "starter-case-choose"
        case .opening: "starter-case-opening-\(region.rawValue)"
        case .open: "starter-case-open-\(region.rawValue)"
        case .reward: "starter-case-reward-\(region.rawValue)"
        }
    }

    /// Centre of each closed case on the choose plate (Kanto left, Johto right).
    static func caseCenter(_ region: StarterRegion) -> CGPoint {
        region == .kanto ? CGPoint(x: 139, y: 155) : CGPoint(x: 375, y: 151)
    }
    /// Centre of the selection ring on the grass: under the middle of each case's front base edge, measured on the
    /// choose plate (Kanto front edge 120…490 px, Johto 542…932 px, of 1024).
    static func caseBase(_ region: StarterRegion) -> CGPoint {
        region == .kanto ? CGPoint(x: 152, y: 202) : CGPoint(x: 368, y: 196)
    }
    /// The middle of each case's top edge on the choose plate, where the hand's fingertip touches.
    static func caseTop(_ region: StarterRegion) -> CGPoint {
        region == .kanto ? CGPoint(x: 139, y: 92) : CGPoint(x: 375, y: 93)
    }
    /// The closed case's body on the choose plate (lid top to base), for the ring mask and click target.
    static func caseFootprint(_ region: StarterRegion) -> CGRect {
        region == .kanto ? CGRect(x: 30, y: 82, width: 218, height: 144) : CGRect(x: 269, y: 80, width: 212, height: 140)
    }
    /// Centre of the three leather loops: the open plates (both regions) and the reward plates (both regions).
    static let openLoops = [CGPoint(x: 141, y: 163), CGPoint(x: 226, y: 216), CGPoint(x: 354, y: 175)]
    static let rewardLoops = [CGPoint(x: 179, y: 222), CGPoint(x: 252, y: 252), CGPoint(x: 328, y: 222)]

    /// Without private-assets (public source) the plates are missing; the scene draws a flat ground instead.
    static func fallback(_ kind: Kind) -> Color {
        kind == .reward ? Color(red: 0.42, green: 0.36, blue: 0.66) : Color(red: 0.27, green: 0.52, blue: 0.20)
    }

    @MainActor static func image(_ kind: Kind, _ region: StarterRegion, bundle: Bundle) -> NSImage? {
        artwork(name(kind, region), folder: "StarterBriefcaseArtwork", bundle: bundle)
    }

    /// Misses are kept too (nil), so a missing file is looked up once, not on every animation frame.
    @MainActor private static var cache: [String: NSImage?] = [:]

    /// One picture of the starter screens (plates, the capture ball, the PC hand), loaded once per bundle; the folder
    /// is tried first, then the bundle root (the app bundle flattens resources).
    @MainActor static func artwork(_ name: String, folder: String, bundle: Bundle) -> NSImage? {
        let key = bundle.bundlePath + "/" + folder + "/" + name
        if let cached = cache[key] { return cached }
        // The plates are lossless WebP (a smaller download); the ball and the hand are PNG.
        let url = ["webp", "png"].lazy.compactMap {
            bundle.url(forResource: name, withExtension: $0, subdirectory: folder) ?? bundle.url(forResource: name, withExtension: $0)
        }.first
        let image = url.flatMap(NSImage.init(contentsOf:))
        cache.updateValue(image, forKey: key) // stores nil too (a plain subscript assignment of nil would remove the key)
        return image
    }
}

/// One plate filling the panel, or its flat stand-in.
struct StarterCasePlate: View {
    @Environment(\.hgssAssetBundle) private var bundle
    let kind: StarterCasePlates.Kind
    let region: StarterRegion

    var body: some View {
        Group {
            if let image = StarterCasePlates.image(kind, region, bundle: bundle) {
                Image(nsImage: image).resizable().interpolation(.none)
            } else {
                StarterCasePlates.fallback(kind)
            }
        }
        .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height)
        .accessibilityHidden(true)
    }
}
