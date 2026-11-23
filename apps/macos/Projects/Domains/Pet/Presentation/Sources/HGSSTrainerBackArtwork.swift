import AppKit
import PetDomain
import SwiftUI

/// The player's HGSS back picture (NARC a/0/0/6, Ethan 0 / Lyra 1) as exported by
/// `scripts/export-hgss-trainer-back-artwork.py`. Positions are DS pixels of the sprite centre.
struct HGSSTrainerBackPose: Equatable {
    let appearance: TrainerProfile.Appearance
    var cell = 0
    var x: CGFloat = HGSSTrainerBackPose.restX
    static let restX: CGFloat = 64
    static let y: CGFloat = 112

    /// Cell top-left offsets from the sprite centre (NCER bounding boxes), per appearance.
    static func origin(cell: Int, appearance: TrainerProfile.Appearance) -> CGPoint {
        let male: [(CGFloat, CGFloat)] = [(-40, -40), (-40, -40), (-40, -40), (-24, -40), (-24, -40), (-25, -39), (-26, -38), (-27, -37)]
        let female: [(CGFloat, CGFloat)] = [(-40, -40), (-40, -40), (-40, -40), (-24, -40), (-30, -40), (-29, -39), (-28, -38), (-28, -37)]
        let value = (appearance == .female ? female : male)[max(0, min(7, cell))]
        return CGPoint(x: value.0, y: value.1)
    }

    /// NANR sequence 1 (the throw); the native sprite advances it one step per 60 Hz tick.
    static let throwSequence: [(cell: Int, duration: Int)] = [(0, 8), (1, 16), (2, 6), (3, 2), (4, 4), (5, 2), (6, 2), (7, 52), (0, 2)]

    static func throwCell(at tick: Int) -> Int {
        var remaining = max(0, tick)
        for step in throwSequence {
            if remaining < step.duration { return step.cell }
            remaining -= step.duration
        }
        return 0
    }
}

struct HGSSTrainerBackSprite: View {
    let pose: HGSSTrainerBackPose
    let bundle: Bundle

    var body: some View {
        let name = "trainer-back-\(pose.appearance.rawValue)-\(pose.cell)"
        if let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "HGSSTrainerBackArtwork")
            ?? bundle.url(forResource: name, withExtension: "png"), let image = NSImage(contentsOf: url) {
            let origin = HGSSTrainerBackPose.origin(cell: pose.cell, appearance: pose.appearance)
            let width = image.size.width * 2, height = image.size.height * 2
            Image(nsImage: image).resizable().interpolation(.none)
                .frame(width: width, height: height)
                .position(x: (pose.x + origin.x) * 2 + width / 2, y: (HGSSTrainerBackPose.y + origin.y) * 2 + height / 2)
        }
    }
}
