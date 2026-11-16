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

    private static let columnTopCache: NSCache<NSImage, NSArray> = {
        let cache = NSCache<NSImage, NSArray>(); cache.countLimit = 512; return cache
    }()

    /// For every pixel column with visible pixels: its left edge and highest visible row, in image points.
    static func columnTops(_ image: NSImage) -> [CGPoint] {
        if let cached = columnTopCache.object(forKey: image) as? [NSValue] { return cached.map(\.pointValue) }
        guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
              bitmap.pixelsWide > 0, bitmap.pixelsHigh > 0 else { return [] }
        let sx = image.size.width / CGFloat(bitmap.pixelsWide), sy = image.size.height / CGFloat(bitmap.pixelsHigh)
        var tops: [CGPoint] = []
        for x in 0..<bitmap.pixelsWide {
            if let y = (0..<bitmap.pixelsHigh).first(where: { (bitmap.colorAt(x: x, y: $0)?.alphaComponent ?? 0) > 0.1 }) {
                tops.append(CGPoint(x: CGFloat(x) * sx, y: CGFloat(y) * sy))
            }
        }
        columnTopCache.setObject(tops.map { NSValue(point: $0) } as NSArray, forKey: image)
        return tops
    }

    public static func image(name: String, back: Bool, tick: Int = 0, bundle: Bundle = .main) -> NSImage? {
        if let original = HGSSPokemonEntry.image(name: name, back: back, bundle: bundle) { return original }
        guard let dex = KantoSpecies.species(named: name)?.dexNumber else { return nil }
        let number = String(format: "%03d", dex)
        return SpriteAnimation.load(name: "hgss-\(back ? "back" : "front")-\(number)", directory: "BattleSprites", bundle: bundle)?.image(tick: 0)
    }

}
