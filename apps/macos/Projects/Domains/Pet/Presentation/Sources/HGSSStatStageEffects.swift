import AppKit

/// Common battle animations (not move scripts): animMode1 selects NARC61
/// a/0/6/1, members12/13. Source61B80→C01C and native31874/318A0.
@MainActor
struct HGSSStatStageEffects {
    enum Direction: Equatable { case increase, decrease }
    struct Timeline: Equatable {
        let direction: Direction
        let scriptMember: Int
        let nativeTask: Int
        let artworkGroup: Int
        let soundID: Int
        let duration = 37
        func sample(at frame: Int) -> HGSSMoveObjectWindowTracks.Sample? {
            guard (0..<duration).contains(frame) else { return nil }
            return HGSSMoveObjectWindowTracks.sample(taskID: nativeTask, args: [artworkGroup, 0], at: frame)
        }
    }
    static func timeline(direction: Direction) -> Timeline {
        switch direction {
        case .increase: return Timeline(direction: direction, scriptMember: 12, nativeTask: 80, artworkGroup: 0, soundID: 2059)
        case .decrease: return Timeline(direction: direction, scriptMember: 13, nativeTask: 81, artworkGroup: 1, soundID: 2058)
        }
    }

    /// The source replaces BG0 inside the copied picture's OBJ window with
    /// normal clone0 and scrolling BG2. Return that actor+effect plane, transparent
    /// outside the actor; centre is the original80×80 picture centre in app pixels.
    static func image(direction: Direction, picture: NSImage, center: CGPoint, at frame: Int,
                      bundle: Bundle = .main) -> NSImage? {
        guard let sample = timeline(direction: direction).sample(at: frame),
              !sample.clonesHidden,
              let artwork = HGSSNativeWindowArtworkStore.image(group: String(sample.artworkGroup), bundle: bundle),
              let texture = HGSSNativeBackgroundSampler.sample(image: artwork, scrollDS: sample.scrollDS),
              let empty = transparentImage() else { return nil }
        let corners = [CGPoint(x: center.x - 80, y: center.y - 80),
                       CGPoint(x: center.x + 80, y: center.y - 80),
                       CGPoint(x: center.x + 80, y: center.y + 80),
                       CGPoint(x: center.x - 80, y: center.y + 80)]
        let actor = HGSSSpritePlaneCompositor.Command(image: picture, corners: corners, alphaA: 16, alphaB: 0)
        guard let base = HGSSSpritePlaneCompositor.render(base: empty, commands: [actor]) else { return nil }
        // Native's first callback enables the blend registers; setup frame0
        // retains the copied picture while the source window becomes active.
        guard let a = sample.alphaA, let b = sample.alphaB, sample.backgroundVisible,
              let mask = HGSSSpritePlaneCompositor.objectWindowMask(commands: [actor]),
              let clipped = HGSSSpritePlaneCompositor.applyWindowMask(image: texture, mask: mask, inside: true) else { return base }
        let full = [CGPoint.zero, CGPoint(x: 512, y: 0), CGPoint(x: 512, y: 384), CGPoint(x: 0, y: 384)]
        return HGSSSpritePlaneCompositor.render(base: base,
            commands: [.init(image: clipped, corners: full, alphaA: a, alphaB: b, bgPriority: sample.backgroundPriority)])
    }

    private static var empty: NSImage?
    private static func transparentImage() -> NSImage? {
        if let empty { return empty }
        guard let context = CGContext(data: nil, width: 256, height: 192, bitsPerComponent: 8, bytesPerRow: 256 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let cg = context.makeImage() else { return nil }
        let image = NSImage(cgImage: cg, size: CGSize(width: 512, height: 384))
        empty = image; return image
    }
}
