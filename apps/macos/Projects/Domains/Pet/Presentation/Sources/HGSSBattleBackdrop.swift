import AppKit
import SwiftUI

/// Shared backdrop pixels for direct display and the native BG colour-target compositor.
struct HGSSBattleBackdrop: View {
    private let bundle: Bundle
    init(bundle: Bundle = .main) { self.bundle = bundle }

    var body: some View {
        if let image = Self.image(bundle: bundle) {
            Image(nsImage: image).interpolation(.none).resizable().frame(width: 512, height: 384)
        } else { fallback }
    }

    private var fallback: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 232 / 255, green: 240 / 255, blue: 208 / 255)))
            for y in stride(from: 0, to: 128, by: 16) {
                context.fill(Path(CGRect(x: 0, y: y, width: 512, height: 6)), with: .color(Color(red: 240 / 255, green: 248 / 255, blue: 224 / 255)))
            }
            context.fill(Path(CGRect(x: 0, y: 128, width: 512, height: 160)), with: .color(Color(red: 224 / 255, green: 232 / 255, blue: 184 / 255)))
            context.fill(Path(CGRect(x: 0, y: 128, width: 512, height: 4)), with: .color(Color(red: 208 / 255, green: 224 / 255, blue: 160 / 255)))
            platform(context, center: CGPoint(x: 384, y: 184), width: 196, height: 32)
            platform(context, center: CGPoint(x: 112, y: 280), width: 256, height: 48)
        }.frame(width: 512, height: 384)
    }
    private func platform(_ context: GraphicsContext, center: CGPoint, width: CGFloat, height: CGFloat) {
        for y in stride(from: -height / 2, through: height / 2, by: 2) {
            let radius = floor(width / 2 * sqrt(max(0, 1 - pow(y / (height / 2), 2))) / 2) * 2
            context.fill(Path(CGRect(x: center.x - radius, y: center.y + y, width: radius * 2, height: 2)),
                with: .color(y > height / 2 - 6 ? Color(red: 0.42, green: 0.57, blue: 0.28) : Color(red: 0.66, green: 0.80, blue: 0.39)))
        }
    }
    @MainActor private static var textures: [String: NSImage] = [:]
    @MainActor private static var viewports: [String: NSImage] = [:]
    @MainActor private static var backgrounds: [String: NSImage] = [:]
    @MainActor private static var platforms: [String: NSImage] = [:]

    /// Original GENERAL BG3, NARC7 character3/screen2/palette176. This app has
    /// no overworld time policy, so the source day palette is deliberately fixed.
    @MainActor static func texture(bundle: Bundle = .main) -> NSImage? {
        if let image = textures[bundle.bundlePath] { return image }
        guard let url = bundle.url(forResource: "battlefield-general-0", withExtension: "png", subdirectory: "HGSSBattlefieldArtwork")
                ?? bundle.url(forResource: "battlefield-general-0", withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return nil }
        textures[bundle.bundlePath] = image
        return image
    }

    /// BG3+backdrop only: palette effects and scrolling must not modify platform OBJs.
    @MainActor static func backgroundImage(bundle: Bundle = .main) -> NSImage? {
        if let image = backgrounds[bundle.bundlePath] { return image }
        guard let texture = texture(bundle: bundle),
              let sampled = HGSSNativeBackgroundSampler.sample(image: texture, scrollDS: .zero),
              let cg = sampled.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = canvas() else { return nil }
        context.setFillColor(NSColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 256, height: 192))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 256, height: 192))
        guard let image = output(context) else { return nil }
        backgrounds[bundle.bundlePath] = image
        return image
    }

    /// Transparent native OBJ plane, independent from BG3 colour effects/window masks.
    @MainActor static func platformsImage(bundle: Bundle = .main) -> NSImage? {
        if let image = platforms[bundle.bundlePath] { return image }
        guard let context = canvas() else { return nil }
        // Original GRASS terrain2 platform OBJs: NARC8 character127/130,
        // cells128/131, palette1. They are separate from BG3 and therefore
        // deliberately absent from texture(bundle:) used by native55/56.
        context.interpolationQuality = .none
        for (name, rect) in [
            ("platform-grass-opponent-0", CGRect(x: 128, y: 56, width: 128, height: 64)),
            ("platform-grass-player-0", CGRect(x: -64, y: 120, width: 256, height: 32))
        ] {
            guard let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "HGSSBattlefieldArtwork")
                    ?? bundle.url(forResource: name, withExtension: "png"),
                  let platform = NSImage(contentsOf: url),
                  let cg = platform.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
            let cgRect = CGRect(x: rect.minX, y: 192 - rect.maxY, width: rect.width, height: rect.height)
            context.draw(cg, in: cgRect)
        }
        guard let image = output(context) else { return nil }
        platforms[bundle.bundlePath] = image
        return image
    }

    @MainActor static func image(bundle: Bundle = .main) -> NSImage? {
        if let image = viewports[bundle.bundlePath] { return image }
        guard let background = backgroundImage(bundle: bundle), let platforms = platformsImage(bundle: bundle),
              let context = canvas() else { return nil }
        for image in [background, platforms] {
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: 256, height: 192))
        }
        guard let image = output(context) else { return nil }
        viewports[bundle.bundlePath] = image
        return image
    }

    @MainActor private static func canvas() -> CGContext? {
        CGContext(data: nil, width: 256, height: 192, bitsPerComponent: 8, bytesPerRow: 256 * 4,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
    @MainActor private static func output(_ context: CGContext) -> NSImage? {
        context.makeImage().map { NSImage(cgImage: $0, size: CGSize(width: 512, height: 384)) }
    }
    @MainActor static var image: NSImage? { image(bundle: .main) }
}
