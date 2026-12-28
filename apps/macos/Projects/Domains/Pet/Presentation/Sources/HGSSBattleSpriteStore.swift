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

    private static let drawnBoundsCache = NSCache<NSImage, NSValue>()

    /// The box around the image's visible pixels, in image points from the top-left; nil when nothing is drawn.
    /// The one measurement for centring or aligning art by its pixels (hgss-ui-layout): don't re-derive it per screen.
    static func drawnBounds(_ image: NSImage) -> CGRect? {
        if let cached = drawnBoundsCache.object(forKey: image) { return cached.rectValue }
        guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
              bitmap.pixelsWide > 0, bitmap.pixelsHigh > 0 else { return nil }
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        // Pixel size comes from the bitmap's own width and height, never from a count of drawn columns or rows.
        let sx = image.size.width / CGFloat(bitmap.pixelsWide), sy = image.size.height / CGFloat(bitmap.pixelsHigh)
        let rect = CGRect(x: CGFloat(minX) * sx, y: CGFloat(minY) * sy,
                          width: CGFloat(maxX - minX + 1) * sx, height: CGFloat(maxY - minY + 1) * sy)
        drawnBoundsCache.setObject(NSValue(rect: rect), forKey: image)
        return rect
    }

    /// Anchor visible pixels, not transparent padding in the original canvas.
    static func footRow(_ image: NSImage) -> CGFloat {
        if let cached = footRows.object(forKey: image) { return CGFloat(cached.doubleValue) }
        guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              picture.width > 0, picture.height > 0 else { return image.size.height }
        let width = picture.width, height = picture.height
        // Only the alpha plane, top row first.
        var alpha = [UInt8](repeating: 0, count: width * height)
        let drawn = alpha.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
            context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return image.size.height }
        // Visible is more than a tenth opaque: 26 of 255 and up.
        let bottom = alpha.lastIndex { $0 > 25 }.map { $0 / width + 1 } ?? height
        let row = CGFloat(bottom) * image.size.height / CGFloat(height)
        footRows.setObject(NSNumber(value: Double(row)), forKey: image)
        return row
    }

    private final class ColumnProfile {
        let tops: [CGPoint]
        let body: [CGPoint]
        let centreX: CGFloat?
        init(tops: [CGPoint], body: [CGPoint], centreX: CGFloat?) { self.tops = tops; self.body = body; self.centreX = centreX }
    }

    private static let columnProfileCache: NSCache<NSImage, ColumnProfile> = {
        let cache = NSCache<NSImage, ColumnProfile>(); cache.countLimit = 512; return cache
    }()

    /// For every pixel column with visible pixels: its left edge and highest visible row, in image points.
    static func columnTops(_ image: NSImage) -> [CGPoint] {
        columnProfile(image)?.tops ?? []
    }

    static func encounterBodyColumns(_ image: NSImage) -> [CGPoint] {
        columnProfile(image)?.body ?? []
    }

    /// Mean x of the visible pixels' centres, in image points: where the body sits, however long the tail.
    static func bodyCentreX(_ image: NSImage) -> CGFloat? {
        columnProfile(image)?.centreX
    }

    private static func columnProfile(_ image: NSImage) -> ColumnProfile? {
        if let cached = columnProfileCache.object(forKey: image) { return cached }
        guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
              bitmap.pixelsWide > 0, bitmap.pixelsHigh > 0 else { return nil }
        let sx = image.size.width / CGFloat(bitmap.pixelsWide), sy = image.size.height / CGFloat(bitmap.pixelsHigh)
        var columns: [(top: CGPoint, coverage: Int)] = []
        var weightedX: CGFloat = 0
        for x in 0..<bitmap.pixelsWide {
            var top: Int?
            var coverage = 0
            for y in 0..<bitmap.pixelsHigh where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 {
                top = top ?? y
                coverage += 1
            }
            weightedX += (CGFloat(x) + 0.5) * sx * CGFloat(coverage)
            if let top {
                columns.append((CGPoint(x: CGFloat(x) * sx, y: CGFloat(top) * sy), coverage))
            }
        }
        // Center the anchor on the denser middle half of the sprite's opaque area.
        let peak = columns.map(\.coverage).max() ?? 0
        let total = columns.reduce(0) { $0 + $1.coverage }
        var covered = 0
        let body = columns.filter { column in
            let before = covered
            covered += column.coverage
            return covered * 4 >= total && before * 4 <= 3 * total && column.coverage * 5 >= peak * 2
        }.map(\.top)
        let profile = ColumnProfile(tops: columns.map(\.top), body: body, centreX: total > 0 ? weightedX / CGFloat(total) : nil)
        columnProfileCache.setObject(profile, forKey: image)
        return profile
    }

    public static func image(name: String, back: Bool, shiny: Bool = false, tick: Int = 0, bundle: Bundle = .main) -> NSImage? {
        if let original = HGSSPokemonEntry.image(name: name, back: back, shiny: shiny, bundle: bundle) { return original }
        guard let dex = KantoSpecies.species(named: PokemonAppearance.speciesName(name))?.dexNumber else { return nil }
        let number = String(format: "%03d", dex)
        return SpriteAnimation.load(name: "hgss-\(back ? "back" : "front")-\(number)", directory: "BattleSprites", bundle: bundle)?.image(tick: 0)
    }

}
