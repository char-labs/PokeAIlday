import AppKit
import ImageIO
import PetDomain

/// Offline, original-canvas HGSS sprites. `tick` is a deterministic 60 Hz clock.
/// Back-facing artwork is never substituted with a front-facing asset.
@MainActor
public struct HGSSBattleSpriteStore {
    private struct Key: Hashable {
        let bundleURL: URL
        let name: String
    }

    private struct Animation {
        let frames: [NSImage]
        let durations: [Double]

        func image(tick: Int) -> NSImage {
            guard frames.count > 1 else { return frames[0] }
            let duration = durations.reduce(0, +)
            let elapsed = (Double(max(0, tick)) / 60).truncatingRemainder(dividingBy: duration)
            var boundary = 0.0
            for index in frames.indices {
                boundary += durations[index]
                if elapsed < boundary { return frames[index] }
            }
            return frames[0]
        }
    }

    private static var cache: [Key: Animation] = [:]
    private static var accessOrder: [Key] = []
    private static var missing = Set<Key>()

    public static func image(name: String, back: Bool, tick: Int = 0, bundle: Bundle = .main) -> NSImage? {
        guard let dex = KantoSpecies.species(named: name)?.dexNumber else { return nil }
        let number = String(format: "%03d", dex)
        if !back, let animated = load(name: "hgss-front-animated-\(number)", bundle: bundle) {
            return animated.image(tick: tick)
        }
        return load(name: "hgss-\(back ? "back" : "front")-\(number)", bundle: bundle)?.image(tick: 0)
    }

    private static func load(name: String, bundle: Bundle) -> Animation? {
        let key = Key(bundleURL: bundle.bundleURL.standardizedFileURL, name: name)
        if let cached = cache[key] {
            recordAccess(key)
            return cached
        }
        guard !missing.contains(key) else { return nil }
        guard let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "BattleSprites")
                ?? bundle.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            missing.insert(key)
            return nil
        }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { missing.insert(key); return nil }
        var frames: [NSImage] = []
        var durations: [Double] = []
        for index in 0..<count {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else {
                missing.insert(key)
                return nil
            }
            // Explicit pixel dimensions avoid DPI metadata changing logical sprite size.
            frames.append(NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)))
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let png = properties?[kCGImagePropertyPNGDictionary] as? [CFString: Any]
            let delay = (png?[kCGImagePropertyAPNGUnclampedDelayTime] as? NSNumber)?.doubleValue
                ?? (png?[kCGImagePropertyAPNGDelayTime] as? NSNumber)?.doubleValue ?? 0.1
            durations.append(delay > 0 ? delay : 1.0 / 60)
        }
        let animation = Animation(frames: frames, durations: durations)
        cache[key] = animation
        recordAccess(key)
        return animation
    }

    private static func recordAccess(_ key: Key) {
        accessOrder.removeAll { $0 == key }
        accessOrder.append(key)
        // A desktop pet should not retain every decoded animation in the Pokédex.
        while accessOrder.count > 16 {
            cache.removeValue(forKey: accessOrder.removeFirst())
        }
    }
}
