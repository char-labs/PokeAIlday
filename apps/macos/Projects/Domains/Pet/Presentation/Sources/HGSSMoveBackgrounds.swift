import AppKit
import Foundation

/// NARC7 graphics; command timing follows the palette-fade branches in overlay07.
struct HGSSMoveBackgrounds: Decodable {
    struct Variant: Decodable {
        let image: String
        let width: Int
        let height: Int
        let screenID: Int
    }
    struct Resource: Decodable {
        let characterID: Int
        let paletteID: Int
        let variants: [Variant]
    }
    struct Sample {
        let resource: Resource?
        let variant: Int
        let tint: Int
        let tintAmount: Double
        var scroll: CGPoint
        var underlayResource: Resource? = nil
        var underlayVariant: Int = 0
        var foregroundLayer = 3
        var underlayLayer = 2
        var alpha: HGSSMoveScreenTracks.AlphaSample? = nil
        var scanlineOffsets: [CGPoint]? = nil
        var diagnostics: [String] = []
        var paletteOverride: [Int]? = nil
        var paletteIndexImage: String? = nil
        var underlayPaletteOverride: [Int]? = nil
        var underlayPaletteIndexImage: String? = nil
        var paletteCycleActive = false
        /// The scroll task rewrites this BG3 axis every frame, replacing other writers' offsets.
        var scrollWritesX = false
        var scrollWritesY = false
    }
    let version: Int
    let sourceCommit: String
    let resources: [String: Resource]
    var paletteCatalog: HGSSBackgroundPaletteCycles? = nil

    static func load(bundle: Bundle) -> Self? {
        guard let url = bundle.url(forResource: "HGSSMoveBackgrounds", withExtension: "json", subdirectory: "HGSSBattleBackgrounds")
                ?? bundle.url(forResource: "HGSSMoveBackgrounds", withExtension: "json"),
              let data = try? Data(contentsOf: url), var catalog = try? JSONDecoder().decode(Self.self, from: data),
              catalog.version == 1 else { return nil }
        catalog.paletteCatalog = HGSSBackgroundPaletteCycles.load(bundle: bundle)
        return catalog
    }

    static func timing(_ event: HGSSMoveScript.BackgroundEvent, phase: Int) -> Int? {
        guard [16, 18, 86].contains(event.opcode), event.arguments.count >= 2 else { return nil }
        let kind = event.arguments[1] & 65535
        if kind == 0, let configuration = configuration(event) {
            // Type0 never writes global phase2; only palette transition1 does.
            guard phase == 0 else { return nil }
            return HGSSMoveScreenTracks.alpha0Completion(configuration: configuration, returning: event.opcode == 18)
                + (event.opcode == 18 ? 4 : 1)
        }
        if kind == 1, let config = configuration(event) {
            let returning = event.opcode == 18
            let speed = returning ? config.fadeOutSpeed : config.fadeInSpeed
            if phase == 2 { return returning ? nil : HGSSMoveScreenTracks.palette1SwapFrame(speed: speed, returning: false) + 1 }
            return HGSSMoveScreenTracks.palette1Duration(speed: speed, returning: returning)
        }
        return kind == 2 && phase == 0 ? 1 : nil
    }

    private static func configuration(_ event: HGSSMoveScript.BackgroundEvent) -> HGSSMoveScreenTracks.BackgroundConfiguration? {
        guard event.arguments.count >= 2 else { return nil }
        return HGSSMoveScreenTracks.background86(args: event.opcode == 86 ? event.arguments : [event.id, event.arguments[1], 0], variables: event.variables)
    }

    private static func mirrored(setting: Int, actorIsPlayer: Bool, targetIsActor: Bool) -> Bool {
        let actorRole = actorIsPlayer ? 3 : 4
        let targetRole = targetIsActor ? actorRole : (actorIsPlayer ? 4 : 3)
        return setting == 2 ? (actorRole == targetRole ? targetRole != 3 : targetRole == 3) : setting != 0 && targetRole == 3
    }

    func sample(events: [HGSSMoveScript.BackgroundEvent], at frame: Int,
                actorIsPlayer: Bool, targetIsActor: Bool) -> Sample? {
        let started = events.filter { $0.frame <= frame }
        guard !started.isEmpty else { return nil }
        // Type2 performs flag actions only; it does not load a new tilemap.
        let loads = started.filter { $0.opcode == 21 || ([16, 18, 86].contains($0.opcode) && $0.arguments.count >= 2 && $0.arguments[1] & 65535 != 2) }
        let event = loads.last
        let elapsed = event.map { frame - $0.frame } ?? 0
        let kind = event.flatMap { $0.arguments.count > 1 ? $0.arguments[1] & 65535 : nil } ?? 2
        let returning = event?.opcode == 18
        let prior = loads.dropLast().last { $0.opcode != 18 }
        let oldResource = prior.flatMap { resources[String($0.id)] }
        var resource = event.flatMap { returning ? nil : resources[String($0.id)] }
        var underlay: Resource?
        var alpha: HGSSMoveScreenTracks.AlphaSample?
        var tintAmount = 0.0
        if kind == 0, let event, let configuration = Self.configuration(event) {
            // The capture shows each coefficient update one display frame earlier than the VM clock.
            alpha = HGSSMoveScreenTracks.alpha0(configuration: configuration, at: elapsed + 1, returning: returning)
            underlay = returning ? oldResource : nil
            // The new tilemap is not loaded yet, so nothing is blended (move 433 capture).
            if !returning && elapsed < 2 { resource = nil; alpha = nil }
            let completion = HGSSMoveScreenTracks.alpha0Completion(configuration: configuration, returning: returning)
            if returning && elapsed >= completion + 1 { alpha = nil; underlay = nil }
        } else if kind == 1 {
            if let event, let config = Self.configuration(event),
               let transition = HGSSMoveScreenTracks.palette1(speed: returning ? config.fadeOutSpeed : config.fadeInSpeed, returning: returning, at: elapsed) {
                resource = transition.swapped ? (returning ? nil : resources[String(event.id)]) : (returning ? oldResource : nil)
                tintAmount = Double(transition.amount) / 16
            }
        }
        let setting = event?.variables[7, default: 0] ?? 0
        let flipped = Self.mirrored(setting: setting, actorIsPlayer: actorIsPlayer, targetIsActor: targetIsActor)
        // A velocity written on VM tick n already moves the step displayed on tick n-1 (see motion()).
        let motionEvents = events.filter { $0.frame <= frame
            || ($0.opcode == 17 && $0.arguments.count == 2 && $0.arguments[0] < 2 && $0.frame - 1 <= frame) }
        let motion = Self.motion(events: motionEvents, at: frame, actorIsPlayer: actorIsPlayer, targetIsActor: targetIsActor)
        let cycle = motion.palette.flatMap { paletteCatalog?.cycles[String($0.group)] }
        let colors = motion.palette.flatMap { state in cycle?.palette(at: (state.stop.map { min(frame, $0 - 1) } ?? frame) - state.start) }
        let underlayVariant = Self.mirrored(setting: prior?.variables[7, default: 0] ?? 0, actorIsPlayer: actorIsPlayer, targetIsActor: targetIsActor) ? 1 : 0
        var notes = motion.notes
        if motion.palette != nil && cycle == nil { notes.append("Missing original background palette-cycle assets") }
        let indexImages = cycle?.indexImages ?? []
        return Sample(resource: resource, variant: flipped ? 1 : 0,
            tint: UInt8(truncatingIfNeeded: event?.variables[4, default: 0] ?? 0) == 0 ? 0 : 32767,
            tintAmount: tintAmount, scroll: motion.scroll, underlayResource: underlay,
            underlayVariant: underlayVariant,
            foregroundLayer: returning && kind == 0 && alpha != nil ? 2 : 3,
            underlayLayer: returning && kind == 0 && alpha != nil ? 3 : 2,
            alpha: alpha, scanlineOffsets: motion.offsets, diagnostics: notes,
            paletteOverride: resource != nil ? colors : nil,
            paletteIndexImage: resource != nil && indexImages.indices.contains(flipped ? 1 : 0) ? indexImages[flipped ? 1 : 0] : nil,
            underlayPaletteOverride: underlay != nil ? colors : nil,
            underlayPaletteIndexImage: underlay != nil && indexImages.indices.contains(underlayVariant) ? indexImages[underlayVariant] : nil,
            paletteCycleActive: colors != nil && (motion.palette?.stop.map { frame < $0 } ?? true),
            scrollWritesX: motion.writes.x, scrollWritesY: motion.writes.y)
    }

    private static func motion(events: [HGSSMoveScript.BackgroundEvent], at frame: Int,
                               actorIsPlayer: Bool, targetIsActor: Bool) -> (scroll: CGPoint, offsets: [CGPoint]?, notes: [String], palette: (group: Int, start: Int, stop: Int?)?, writes: (x: Bool, y: Bool)) {
        var x = 0, y = 0, vx = 0, vy = 0, actualX = 0, actualY = 0
        var writes = (x: false, y: false)
        var scrollStart: Int?, bandStart: Int?, bandMirror = false
        var paletteState: (group: Int, start: Int, stop: Int?)?
        for tick in 0...max(0, min(frame, 3600)) {
            for event in events where event.opcode == 17 && event.arguments.count == 2 {
                // The displayed scroll step already uses a velocity written on this VM tick.
                let displayTick = event.arguments[0] < 2 ? max(0, event.frame - 1) : event.frame
                guard displayTick == tick else { continue }
                let value = Int(Int16(truncatingIfNeeded: event.arguments[1]))
                switch event.arguments[0] {
                case 0: vx = value
                case 1: vy = value
                case 2, 3: x = value // EEBC also writes X for selector3.
                default: break
                }
            }
            for event in events where [16, 18, 86].contains(event.opcode) {
                guard let configuration = configuration(event) else { continue }
                let delay = configuration.transitionType == 1 && event.opcode != 18
                    ? HGSSMoveScreenTracks.palette1SwapFrame(speed: configuration.fadeInSpeed, returning: false)
                    : configuration.transitionType == 0 && event.opcode != 18 ? 2 : 1
                guard event.frame + delay == tick else { continue }
                let flags = configuration.flags
                let mirror = mirrored(setting: event.variables[6, default: 0], actorIsPlayer: actorIsPlayer, targetIsActor: targetIsActor)
                if flags & 2 != 0 {
                    let sign = mirror ? -1 : 1
                    vx = event.variables[0, default: 0] * sign; vy = event.variables[1, default: 0] * sign
                    x = event.variables[2, default: 0] * sign; y = event.variables[3, default: 0] * sign
                    // Palette transitions publish their first scroll step with the swap.
                    scrollStart = tick + (configuration.transitionType == 1 && event.opcode != 18 ? 0 : 1)
                }
                if flags & 32 != 0 { bandStart = tick; bandMirror = mirror }
                if flags & 128 != 0 { paletteState = (event.id, tick, nil) }
            }
            for event in events where event.opcode == 18 {
                guard let config = configuration(event) else { continue }
                let reset = config.transitionType == 0
                    ? HGSSMoveScreenTracks.alpha0Completion(configuration: config, returning: true) + 1 : config.transitionType == 1 ? HGSSMoveScreenTracks.palette1SwapFrame(speed: config.fadeOutSpeed, returning: true) : 1
                if event.frame + reset == tick {
                    // E664 stops only the first task owned by this transition,
                    // in scroll/bands/palette order. Entry stop bits merely set ownership.
                    if config.flags & 6 != 0 { scrollStart = nil }
                    else if config.flags & 96 != 0 { bandStart = nil }
                    else if config.flags & 384 != 0 { paletteState?.stop = tick }
                    if config.transitionType != 2 { actualX = 0; actualY = 0 }
                }
            }
            writes = (false, false)
            if let start = scrollStart, tick >= start {
                x = Int(Int16(truncatingIfNeeded: x + vx)); y = Int(Int16(truncatingIfNeeded: y + vy))
                if vx != 0 { actualX = x }
                if vy != 0 { actualY = y }
                writes = (vx != 0, vy != 0)
            }
        }
        return (CGPoint(x: actualX * 2, y: actualY * 2),
            bandStart.map { HGSSMoveRasterTracks.bands(at: frame - $0 - 1, mirrored: bandMirror) },
            [], paletteState, writes)
    }

}

@MainActor
final class HGSSBackgroundImageCache {
    static let shared = HGSSBackgroundImageCache()
    private let cache: NSCache<NSString, NSImage> = {
        let result = NSCache<NSString, NSImage>(); result.countLimit = 12; result.totalCostLimit = 16 * 1024 * 1024; return result
    }()
    func image(name: String, bundle: Bundle) -> NSImage? {
        let key = (bundle.bundlePath + name) as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "HGSSBattleBackgrounds")
                ?? bundle.url(forResource: name, withExtension: "png"), let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height * 4))
        return image
    }
}
