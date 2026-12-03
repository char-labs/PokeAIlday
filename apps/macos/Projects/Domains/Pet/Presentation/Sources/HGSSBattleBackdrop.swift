import AppKit
import PetDomain
import SwiftUI

/// Shared backdrop pixels for direct display and the native BG colour-target compositor.
struct HGSSBattleBackdrop: View {
    private let bundle: Bundle
    let resource: String
    init(bundle: Bundle = .main, resource: String = "battlefield-general-0") {
        self.bundle = bundle
        self.resource = resource
    }

    static func resource(trainerID: String?, palette: Int?) -> String {
        switch trainerID {
        case "green": return "battlefield-building-0"
        // The Colosseum's BATTLE_BG_BUILDING_1 is the same picture.
        case LinkBattleContext.gymID: return "battlefield-building-0"
        case "red": return "battlefield-snow-\(min(2, max(0, palette ?? 0)))"
        default: return "battlefield-general-0"
        }
    }

    var body: some View {
        if let image = Self.backgroundImage(bundle: bundle, resource: resource) {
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
    @MainActor private static var backgrounds: [String: NSImage] = [:]
    @MainActor private static var platforms: [String: NSImage] = [:]
    @MainActor private static var maps: [String: NSImage] = [:]

    /// Post-intro GENERAL BG3, including BattleSystem_SetBackground's relocated platforms.
    /// NARC7 character3/screen2/palette176 plus NARC8 terrain pixels/palette bank7. This app has
    /// no overworld time policy, so the source day palette is deliberately fixed.
    @MainActor static func texture(bundle: Bundle = .main, resource: String = "battlefield-general-0") -> NSImage? {
        let key = bundle.bundlePath + "/" + resource
        if let image = textures[key] { return image }
        guard let url = bundle.url(forResource: resource, withExtension: "png", subdirectory: "HGSSBattlefieldArtwork")
                ?? bundle.url(forResource: resource, withExtension: "png"),
              let artwork = NSImage(contentsOf: url) else { return nil }
        let image = HGSSSpritePalette.display(artwork)
        textures[key] = image
        return image
    }

    /// The whole 512×256 BG3 map with transparent texels black, as `backgroundImage` draws them. A
    /// shifted BG3 wraps around this map rather than around the 256-pixel screen (move 457 capture).
    @MainActor static func mapImage(bundle: Bundle = .main, resource: String = "battlefield-general-0") -> NSImage? {
        let key = bundle.bundlePath + "/" + resource
        if let image = maps[key] { return image }
        guard let texture = texture(bundle: bundle, resource: resource), let cg = texture.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(NSColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard let made = context.makeImage() else { return nil }
        let image = NSImage(cgImage: made, size: CGSize(width: cg.width * 2, height: cg.height * 2))
        maps[key] = image
        return image
    }

    /// The original moves platform texels into BG3 before move playback.
    @MainActor static func backgroundImage(bundle: Bundle = .main, resource: String = "battlefield-general-0") -> NSImage? {
        let key = bundle.bundlePath + "/" + resource
        if let image = backgrounds[key] { return image }
        guard let texture = texture(bundle: bundle, resource: resource),
              let sampled = HGSSNativeBackgroundSampler.sample(image: texture, scrollDS: .zero),
              let cg = sampled.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = canvas() else { return nil }
        context.setFillColor(NSColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 256, height: 192))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 256, height: 192))
        guard let image = output(context) else { return nil }
        backgrounds[key] = image
        return image
    }

    /// Original intro OBJ artwork; post-intro move playback uses the relocated BG3 texture.
    @MainActor static func platformsImage(bundle: Bundle = .main) -> NSImage? {
        if let image = platforms[bundle.bundlePath] { return image }
        guard let context = canvas() else { return nil }
        // Original GRASS terrain2 platform OBJs: NARC8 character127/130,
        // cells128/131, palette1. The exporter also relocates these into the BG3 texture.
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

    /// The BG3 before `BattleSystem_SetBackground` moves the platforms into it: the battle start shows it while the
    /// platform OBJs slide in. Only the general field has intro platforms here (`HGSSBattleIntroPlatforms`).
    @MainActor static func introBackground(bundle: Bundle = .main, resource: String) -> NSImage? {
        guard HGSSBattleIntroPlatforms.variant(resource) != nil else { return nil }
        return backgroundImage(bundle: bundle, resource: resource + "-intro")
    }

    @MainActor static func image(bundle: Bundle = .main) -> NSImage? {
        backgroundImage(bundle: bundle)
    }

    @MainActor private static func canvas() -> CGContext? {
        CGContext(data: nil, width: 256, height: 192, bitsPerComponent: 8, bytesPerRow: 256 * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
    @MainActor private static func output(_ context: CGContext) -> NSImage? {
        context.makeImage().map { NSImage(cgImage: $0, size: CGSize(width: 512, height: 384)) }
    }
    @MainActor static var image: NSImage? { image(bundle: .main) }
}

/// The grass platform OBJs (`ov12_02265E28`, NARC8 characters 127/130) at their sliding x, centred like the original:
/// the player's 256 × 32 cell at (x − 128, 120), the opponent's 128 × 64 cell at (x − 64, 56), in DS px at 2×.
struct HGSSBattleIntroPlatforms: View {
    let bundle: Bundle
    let resource: String
    let opponentX: CGFloat
    let playerX: CGFloat

    /// `battlefield-general-N` uses grass platforms of palette variant N.
    static func variant(_ resource: String) -> Int? {
        guard resource.hasPrefix("battlefield-general-") else { return nil }
        return Int(resource.dropFirst("battlefield-general-".count))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let variant = Self.variant(resource) {
                platform("platform-grass-player-\(variant)", x: playerX - 128, y: 120, width: 256, height: 32)
                platform("platform-grass-opponent-\(variant)", x: opponentX - 64, y: 56, width: 128, height: 64)
            }
        }
        .frame(width: 512, height: 384, alignment: .topLeading)
        .clipped()
    }

    @MainActor private static var images: [String: NSImage] = [:]

    @MainActor private func image(_ name: String) -> NSImage? {
        let key = bundle.bundlePath + "/" + name
        if let image = Self.images[key] { return image }
        guard let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "HGSSBattlefieldArtwork")
                ?? bundle.url(forResource: name, withExtension: "png"),
              let artwork = NSImage(contentsOf: url) else { return nil }
        let image = HGSSSpritePalette.display(artwork)
        Self.images[key] = image
        return image
    }

    @ViewBuilder private func platform(_ name: String, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        if let image = image(name) {
            Image(nsImage: image).resizable().interpolation(.none)
                .frame(width: width * 2, height: height * 2)
                .offset(x: x * 2, y: y * 2)
        }
    }
}
