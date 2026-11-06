import AppKit
import ImageIO

/// Eight bundled trainer sprites; source pixels are retained. APNG timing is supported if present.
@MainActor
enum HGSSGymLeaderSpriteStore {
    private struct Key: Hashable { let bundle: URL; let gymId: String }
    private struct Animation {
        let frames: [NSImage]
        let durations: [Double]
        func image(at tick: Int) -> NSImage {
            let total = durations.reduce(0, +)
            let elapsed = (Double(max(0, tick)) / 60).truncatingRemainder(dividingBy: total)
            var end = 0.0
            for index in frames.indices {
                end += durations[index]
                if elapsed < end { return frames[index] }
            }
            return frames[0]
        }
    }
    private static var cache: [Key: Animation] = [:]
    private static let ids: Set<String> = ["boulder", "cascade", "thunder", "rainbow", "soul", "marsh", "volcano", "earth"]

    static func image(gymId: String, tick: Int = 0, bundle: Bundle = .main) -> NSImage? {
        guard ids.contains(gymId) else { return nil }
        let key = Key(bundle: bundle.bundleURL.standardizedFileURL, gymId: gymId)
        if let animation = cache[key] { return animation.image(at: tick) }
        guard let url = bundle.url(forResource: gymId, withExtension: "png", subdirectory: "TrainerSprites")
                ?? bundle.url(forResource: gymId, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else { return nil }
        var frames: [NSImage] = []
        var durations: [Double] = []
        for index in 0..<CGImageSourceGetCount(source) {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { return nil }
            frames.append(NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)))
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let png = properties?[kCGImagePropertyPNGDictionary] as? [CFString: Any]
            let delay = (png?[kCGImagePropertyAPNGUnclampedDelayTime] as? NSNumber)?.doubleValue
                ?? (png?[kCGImagePropertyAPNGDelayTime] as? NSNumber)?.doubleValue ?? 0.1
            durations.append(delay > 0 ? delay : 1.0 / 60)
        }
        let animation = Animation(frames: frames, durations: durations)
        cache[key] = animation
        return animation.image(at: tick)
    }
}
