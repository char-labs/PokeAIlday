import AppKit
import ImageIO

@MainActor
final class SpriteAnimation {
    static let cache: NSCache<NSString, SpriteAnimation> = {
        let cache = NSCache<NSString, SpriteAnimation>()
        cache.countLimit = 16
        cache.totalCostLimit = 8 * 1_024 * 1_024
        return cache
    }()
    private let frames: [NSImage]
    private let durations: [Double]
    private let totalDuration: Double

    init(frames: [NSImage], durations: [Double]) {
        self.frames = frames
        self.durations = durations
        totalDuration = durations.reduce(0, +)
    }

    func image(tick: Int) -> NSImage {
        guard frames.count > 1 else { return frames[0] }
        let elapsed = (Double(max(0, tick)) / 60).truncatingRemainder(dividingBy: totalDuration)
        var boundary = 0.0
        for index in frames.indices {
            boundary += durations[index]
            if elapsed < boundary { return frames[index] }
        }
        return frames[0]
    }

    static func load(name: String, directory: String, bundle: Bundle) -> SpriteAnimation? {
        let key = bundle.bundleURL.appending(path: directory).appending(path: name).absoluteString as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let url = bundle.url(forResource: name, withExtension: "png", subdirectory: directory)
                ?? bundle.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else { return nil }
        var frames: [NSImage] = []
        var durations: [Double] = []
        var cost = 0
        for index in 0..<CGImageSourceGetCount(source) {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { return nil }
            // Explicit pixels preserve the original canvas regardless of DPI metadata.
            frames.append(NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)))
            cost += image.bytesPerRow * image.height
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let png = properties?[kCGImagePropertyPNGDictionary] as? [CFString: Any]
            let delay = (png?[kCGImagePropertyAPNGUnclampedDelayTime] as? NSNumber)?.doubleValue
                ?? (png?[kCGImagePropertyAPNGDelayTime] as? NSNumber)?.doubleValue ?? 0.1
            durations.append(delay > 0 ? delay : 1.0 / 60)
        }
        let animation = SpriteAnimation(frames: frames, durations: durations)
        cache.setObject(animation, forKey: key, cost: cost)
        return animation
    }
}
