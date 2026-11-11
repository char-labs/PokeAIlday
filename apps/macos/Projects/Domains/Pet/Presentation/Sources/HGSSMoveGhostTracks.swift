import AppKit
import Foundation

/// Original native tasks7/22 use copied Pokémon cells, not generic particle sprites.
enum HGSSMoveGhostTracks {
    struct Ghost: Equatable {
        var offset = CGPoint.zero // App pixels (DS×2).
        var scale = CGSize(width: 1, height: 1)
        var opacity = 1.0
        var paletteTone: Int?
        var blendAlphaA: Int?
        var blendAlphaB: Int?
        var usesNativeFootCorrection = false
        /// The interpolator's fx accumulator as a scale; ov07_02222674 reads it for the foot correction.
        var footScale: Double? = nil
    }
    struct Frame {
        var ghosts: [Ghost] = []
        var actorHidden = false
        var completed = false
    }
    static func duration(taskID: Int) -> Int? {
        switch taskID { case 7: return 89; case 22: return 71; default: return nil }
    }
    static func frame(taskID: Int, at tick: Int, actorIsPlayer: Bool = true) -> Frame? {
        guard let duration = duration(taskID: taskID), tick >= 0 else { return nil }
        guard tick < duration else { return Frame(completed: true) }
        if taskID == 7 {
            if tick == 0 { return Frame() }
            let fast = [7, 6, 6, 5, 5, 4, 4, 3, 3], slow = [10, 9, 9, 8, 8, 7, 7, 6, 6]
            var age = tick - 1, cycle = 0
            while cycle < 9, age >= slow[cycle] + 1 { age -= slow[cycle] + 1; cycle += 1 }
            // The capture starts the 7/7 fade on the last tick of the ninth sweep.
            let fade = tick - 79
            let alphaA = fade < 0 ? 8 : max(0, 7 - fade), alphaB = fade < 0 ? 6 : min(15, 7 + fade)
            var ghosts: [Ghost] = []
            for index in 0..<4 {
                let tone = index < 2 ? 196 : 128
                let endpoint = index % 2 == 0 ? -32 : 32
                // On the player's side the darker front pair is the fast one; the foe's side keeps the
                // lighter pair fast. The last sweep's fixed-point end stays while fading.
                let sweep = min(cycle, 8)
                let count = (index < 2) == actorIsPlayer ? slow[sweep] : fast[sweep]
                let from = sweep % 2 == 0 ? 0 : endpoint
                let to = sweep % 2 == 0 ? endpoint : 0
                let increment = HGSSMoveFixedMath.increment(delta: to - from, count: count)
                let x = (from * 4096 + increment * (cycle < 9 ? min(count, age + 1) : count)) >> 12
                ghosts.append(Ghost(offset: CGPoint(x: x * 2, y: 0),
                    opacity: Double(alphaA) / 16, paletteTone: tone,
                    blendAlphaA: alphaA, blendAlphaB: alphaB, usesNativeFootCorrection: true))
            }
            return Frame(ghosts: ghosts)
        }
        // 28834: hide, three delayed shrinks, repeat3groups, restore, show.
        if tick == 0 || tick == 70 { return Frame() }
        var ghosts: [Ghost] = []
        if tick < 63 {
            let local = tick % 21
            // The earliest copy is composited in front (commands are back-to-front).
            for delay in [13, 7, 2] {
                let step = min(5, max(0, local - delay - 1))
                // ov07_0222260C truncates the 8.8 scale from the fx accumulator.
                let accumulator = 256 * 4096 + HGSSMoveFixedMath.increment(delta: 12 - 256, count: 5) * step
                let scale = Double(accumulator >> 12) / 256
                ghosts.append(Ghost(scale: CGSize(width: scale, height: scale), opacity: 0.75, blendAlphaA: 12, blendAlphaB: 6,
                    usesNativeFootCorrection: true, footScale: Double(accumulator) / 4096 / 256))
            }
        } else {
            let step = min(5, max(0, tick - 64))
            let accumulator = 12 * 4096 + HGSSMoveFixedMath.increment(delta: 256 - 12, count: 5) * step
            let scale = Double(accumulator >> 12) / 256
            ghosts = Array(repeating: Ghost(scale: CGSize(width: scale, height: scale), usesNativeFootCorrection: true,
                footScale: Double(accumulator) / 4096 / 256), count: 3)
        }
        return Frame(ghosts: ghosts, actorHidden: true)
    }
}

@MainActor
final class HGSSGhostPalette {
    static let shared = HGSSGhostPalette()
    private final class Entry: NSObject {
        let source: NSImage
        let image: NSImage
        init(source: NSImage,image: NSImage) { self.source = source; self.image = image }
    }
    private let images: NSCache<NSString, Entry> = {
        let result = NSCache<NSString, Entry>(); result.countLimit = 24; return result
    }()
    func image(_ source: NSImage, tone: Int) -> NSImage {
        let key = "\(ObjectIdentifier(source)):\(tone)" as NSString
        if let image = images.object(forKey: key) { return image.image }
        guard let data = source.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data) else { return source }
        for y in 0..<bitmap.pixelsHigh { for x in 0..<bitmap.pixelsWide {
            guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0 else { continue }
            let r = Int((color.redComponent * 31).rounded()), g = Int((color.greenComponent * 31).rounded()), b = Int((color.blueComponent * 31).rounded())
            let gray = (((76 * r + 151 * g + 29 * b) >> 8) * tone) >> 8
            let value = Double(gray) / 31
            bitmap.setColor(NSColor(deviceRed: value, green: value, blue: value, alpha: color.alphaComponent), atX: x, y: y)
        } }
        let image = NSImage(size: source.size); image.addRepresentation(bitmap)
        images.setObject(Entry(source:source,image:image), forKey:key)
        return image
    }
}
