import AppKit
import PetDomain

/// Offline, original-canvas HGSS sprites. Back art is never replaced with front art.
@MainActor
public struct HGSSBattleSpriteStore {
    private static let footRows: NSCache<NSImage, NSNumber> = {
        let cache = NSCache<NSImage, NSNumber>(); cache.countLimit = 512; return cache
    }()

    private static let pictures: NSCache<NSString, NSImage> = {
        let result = NSCache<NSString, NSImage>(); result.countLimit = 8; return result
    }()
    static func picture(named name: String, bundle: Bundle) -> NSImage? {
        let key = "\(bundle.bundlePath):\(name)" as NSString
        if let hit = pictures.object(forKey: key) { return hit }
        guard let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "HGSSPictureEffects")
            ?? bundle.url(forResource: name, withExtension: "png"), let image = NSImage(contentsOf: url) else { return nil }
        pictures.setObject(image, forKey: key); return image
    }

    /// Anchor visible pixels, not transparent padding in the original canvas.
    static func footRow(_ image: NSImage) -> CGFloat {
        if let cached = footRows.object(forKey: image) { return CGFloat(cached.doubleValue) }
        guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data) else { return image.size.height }
        var bottom = bitmap.pixelsHigh
        outer: for y in stride(from: bitmap.pixelsHigh - 1, through: 0, by: -1) {
            for x in 0..<bitmap.pixelsWide where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 {
                bottom = y + 1; break outer
            }
        }
        let row = CGFloat(bottom) * image.size.height / CGFloat(bitmap.pixelsHigh)
        footRows.setObject(NSNumber(value: Double(row)), forKey: image)
        return row
    }

    public static func image(name: String, back: Bool, tick: Int = 0, bundle: Bundle = .main) -> NSImage? {
        guard let dex = KantoSpecies.species(named: name)?.dexNumber else { return nil }
        let number = String(format: "%03d", dex)
        if !back, let animated = SpriteAnimation.load(name: "hgss-front-animated-\(number)", directory: "BattleSprites", bundle: bundle) {
            return animated.image(tick: tick)
        }
        return SpriteAnimation.load(name: "hgss-\(back ? "back" : "front")-\(number)", directory: "BattleSprites", bundle: bundle)?.image(tick: 0)
    }

}
