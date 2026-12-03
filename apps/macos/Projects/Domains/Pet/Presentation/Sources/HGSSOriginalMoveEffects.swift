import AppKit
import SwiftUI

/// Original SPA textures and emitter timing. Does not emulate the full Nitro battle VM.
struct HGSSOriginalMoveEffects: Decodable {
    struct Emitter: Decodable {
        let texture: Int
        let delay: Int
        let life: Int
        let particleLife: Int
        let scale: Double
        let alpha: Double
        let interval: Int
        let flags: Int
        let color: Int
        let emissionCount: Double
        let colorCurve: [Int]?
        let scaleCurve: [Int]?
        let alphaCurve: [Int]?
        let textureFrames: [Int]?
        let textureStep: Int?
        let basePosition: [Int]
        let radius: Int
        let length: Int
        let axis: [Int]
        let velocityPosition: Int
        let velocityAxis: Int
        let aspectRatio: Int
        let rotation: [Int]
        let attenuation: [Int]
        let airResistance: Int
        let loopFrames: Int
        let scaleFlags: Int
        let textureFlags: Int
        let alphaFlags: Int
        let polygonOffset: [Int]
        let scaleDirection: Int
        let flipS: Bool
        let flipT: Bool
        let behaviors: [[Int]]
        let child: [Int]?
        let childTexture: [Int]?
        let dbbScale: Int
        let tileS: Int
        let tileT: Int
        let faceEmitter: Bool
    }
    /// SPL carries fractional emission counts between bursts; zero does not emit.
    static func emissionFrames(for emitter: Emitter) -> [Int] {
        guard emitter.emissionCount > 0, emitter.life > 0 else { return [] }
        var frames: [Int] = []
        var carried = 0.0
        for frame in stride(from: 0, to: emitter.life, by: max(1, emitter.interval)) {
            carried += emitter.emissionCount
            let count = min(256 - frames.count, Int(carried))
            frames.append(contentsOf: repeatElement(frame, count: count))
            carried -= Double(Int(carried))
            if frames.count == 256 { break }
        }
        return frames
    }

    struct Program: Decodable {
        let textures: [String]
        var textureParameters: [Int]? = nil
        let emitters: [Emitter]
        var duration: Int { max(24, emitters.map { $0.delay + $0.life + $0.particleLife + ($0.child?[3] ?? 0) + 2 }.max() ?? 24) }
    }
    let version: Int
    let sourceCommit: String
    let moves: [String: Int]
    let programs: [String: Program]
    let scripts: [String: HGSSMoveScript]?

    static let shared: Self? = load(bundle: .main)
    static func load(bundle: Bundle) -> Self? {
        guard let url = bundle.url(forResource: "HGSSOriginalMoveEffects", withExtension: "json"),
              let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(Self.self, from: data),
              value.version == 1 else { return nil }
        return value
    }
    @MainActor static func loadCached(bundle: Bundle) -> Self? {
        if bundle.bundleURL == Bundle.main.bundleURL { return shared }
        return HGSSOriginalCatalogCache.load(bundle: bundle)
    }
    func program(for move: Int?) -> Program? {
        guard let move, let index = moves[String(move)] else { return nil }
        return programs[String(index)]
    }
}

@MainActor
private enum HGSSOriginalCatalogCache {
    static var catalogs: [String: HGSSOriginalMoveEffects] = [:]
    static func load(bundle: Bundle) -> HGSSOriginalMoveEffects? {
        if let value = catalogs[bundle.bundlePath] { return value }
        guard let value = HGSSOriginalMoveEffects.load(bundle: bundle) else { return nil }
        catalogs[bundle.bundlePath] = value
        return value
    }
}

@MainActor
final class HGSSOriginalTextureCache {
    static let shared = HGSSOriginalTextureCache()
    private static let referenceAlpha3To5 = [0, 4, 8, 13, 17, 22, 26, 31]
    private let images: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>(); cache.countLimit = 512; cache.totalCostLimit = 32 * 1024 * 1024; return cache
    }()
    func image(_ name: String, color: Int, tileS: Int = 0, tileT: Int = 0,
               parameter: Int? = nil, flipS: Bool = false, flipT: Bool = false, polygonAlpha: Int = 31, bundle: Bundle) -> NSImage? {
        let key = bundle.bundlePath + name + String(color) + "-\(tileS)-\(tileT)-\(parameter ?? -1)-\(flipS)-\(flipT)-\(polygonAlpha)"
        if let image = images.object(forKey: key as NSString) { return image }
        guard let url = bundle.url(forResource: name, withExtension: "png"),
              let data = try? Data(contentsOf: url), let bitmap = NSBitmapImageRep(data: data) else { return nil }
        let repeatS = 1 << min(3, max(0, tileS)), repeatT = 1 << min(3, max(0, tileT))
        let size = CGSize(width: bitmap.pixelsWide * repeatS, height: bitmap.pixelsHigh * repeatT)
        guard let sampled = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width),
                pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bitmapFormat: .alphaNonpremultiplied, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        let repeatMask = parameter.map { ($0 >> 12) & 3 } ?? 3
        let mirrorMask = parameter.map { ($0 >> 14) & 3 } ?? 0
        for y in 0..<sampled.pixelsHigh { for x in 0..<sampled.pixelsWide {
            let sx = HGSSParticleTextureSampler.index(x, dimension: bitmap.pixelsWide,
                repeats: repeatMask & 1 != 0, mirrors: mirrorMask & 1 != 0, negative: flipS)
            let sy = HGSSParticleTextureSampler.index(y, dimension: bitmap.pixelsHigh,
                repeats: repeatMask & 2 != 0, mirrors: mirrorMask & 2 != 0, negative: flipT)
            var texel = [Int](repeating: 0, count: 4)
            bitmap.getPixel(&texel, atX: sx, y: sy)
            // The reference core widens A3I5's 3-bit alpha with its own table, one step below
            // the (a << 2) + (a >> 1) the exported PNG carries for 2, 4 and 6.
            if parameter.map({ $0 & 15 == 1 }) ?? false {
                texel[3] = (Self.referenceAlpha3To5[(texel[3] * 7 + 127) / 255] * 255 + 15) / 31
            }
            var modulated = HGSSParticleTextureSampler.modulate(texel, vertexColor: color, polygonAlpha: polygonAlpha)
            sampled.setPixel(&modulated, atX: x, y: y)
        } }
        let tinted = NSImage(size: size)
        tinted.addRepresentation(sampled)
        images.setObject(tinted, forKey: key as NSString, cost: Int(size.width * size.height * 4))
        return tinted
    }
}

struct HGSSOriginalParticleOverlay: View {
    var program: HGSSOriginalMoveEffects.Program? = nil
    let progress: Double
    let source: CGPoint
    let target: CGPoint
    let reducedMotion: Bool
    var moveID: Int? = nil
    var actorIsPlayer = true
    var animationVariant = 0
    var tick: Int? = nil
    var bundle: Bundle = .main
    var drawsParticles = true
    var drawsSprites = true
    var spriteBehindActor: Bool? = nil
    var pokepics: [HGSSParticleCompositor.PokepicCommand] = []
    var actorFootDistanceDS: Double? = nil
    var targetFootDistanceDS: Double? = nil
    var movePower: Int? = nil
    var actorPicturePoint: CGPoint? = nil
    var targetPicturePoint: CGPoint? = nil
    var actorShadowHeightDS: Int? = nil
    var targetShadowHeightDS: Int? = nil
    var bg0WindowMask: NSImage? = nil
    var bg0UnblendedMask: NSImage? = nil
    var bg0UnblendedObjectMask: NSImage? = nil
    var bg0Underlay: NSImage? = nil
    var bg0Brightness = 0
    var originalPlayback: HGSSOriginalMovePlayback? = nil

    var body: some View {
        let receipt = originalPlayback ?? moveID.flatMap {
            HGSSOriginalMovePlayback.cached(moveID: $0, actorIsPlayer: actorIsPlayer, animationVariant: animationVariant,
                actorPoint: source, targetPoint: target, actorFootDistanceDS: actorFootDistanceDS,
                targetFootDistanceDS: targetFootDistanceDS, movePower: movePower, actorPicturePoint: actorPicturePoint, targetPicturePoint: targetPicturePoint, actorShadowHeightDS: actorShadowHeightDS, targetShadowHeightDS: targetShadowHeightDS, bundle: bundle)
        }
        ZStack(alignment: .topLeading) {
            // An Image layer keeps nearest-neighbour sampling when the shell scales the screen down; a Canvas
            // layer is resampled linearly and blurs the Pokémon (user report 2026-12-03).
            if let receipt, let plane = plane(receipt) {
                Image(nsImage: plane).resizable().interpolation(.none).frame(width: 512, height: 384)
            }
            Canvas { context, _ in
                if let receipt {
                    let requested = tick ?? Int(progress * Double(receipt.duration))
                    let frame = reducedMotion ? receipt.duration / 2 : requested
                    if drawsSprites, let catalog = receipt.spriteCatalog {
                        for task in receipt.script.tasks where task.sprite {
                            guard let resource = catalog.resource(for: task.spriteResources) else { continue }
                            let points = receipt.spritePoints(taskID:task.id)
                            let samples = HGSSMoveSpriteTracks.samples(for: task, at: frame,
                                actor: points.actor, target: points.target,
                                attackerIsPlayer: receipt.actorIsPlayer, animationDuration: resource.duration(), sequenceDuration: { resource.duration(sequence: $0) },
                                siblings: receipt.script.tasks)
                            for sample in samples where spriteBehindActor.map({ $0 == sample.behindActor }) ?? true {
                                guard let cell = resource.frame(at: sample.tick, sequence: sample.sequence),
                                      let originalImage = catalog.image(for: cell, bundle: bundle) else { continue }
                                let image = sample.tintRGB555.map { HGSSSpritePalette.image(originalImage, tint: $0, amount: sample.tintAmount) } ?? originalImage
                                var layer = context
                                layer.blendMode = .normal; layer.opacity = sample.opacity
                                layer.translateBy(x: sample.position.x + sample.pivot.x, y: sample.position.y + sample.pivot.y)
                                layer.rotate(by: .degrees(sample.rotation))
                                layer.scaleBy(x: sample.scaleX, y: sample.scaleY)
                                layer.translateBy(x: -sample.pivot.x, y: -sample.pivot.y)
                                layer.draw(Image(nsImage: image).interpolation(.none),
                                    in: CGRect(x: cell.originX * 2, y: cell.originY * 2, width: cell.width * 2, height: cell.height * 2))
                            }
                        }
                    }
                } else if let program {
                    // Isolated resource preview only; in-game playback always uses its script-selected instances.
                    let timeline = HGSSParticleSimulation.simulate(program)
                    let frame = min(timeline.duration, max(0, Int(progress * Double(timeline.duration))))
                    for sample in timeline.frames[frame] {
                        HGSSParticlePainter.draw(sample, program: program, emitter: program.emitters[sample.emitter],
                            projection: HGSSParticleProjection(), mirror: false, context: &context, bundle: bundle)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Pokémon pictures and particles composited on the DS planes, as the screen shows them.
    private func plane(_ receipt: HGSSOriginalMovePlayback) -> NSImage? {
        let requested = tick ?? Int(progress * Double(receipt.duration))
        let frame = reducedMotion ? receipt.duration / 2 : requested
        // The presented SPL buffer trails the background palette by one main tick.
        let particleFrame = reducedMotion ? frame : frame - 1
        let brightnessEvent = receipt.script.backgrounds.last { $0.opcode == 85 && $0.frame <= frame }
        let brightnessUnblended = brightnessEvent.flatMap { event in
            event.arguments.first.flatMap { HGSSMoveScreenTracks.brightness85(argument: $0, at: frame - event.frame) }
        }.map { !$0.completed } ?? false
        // Tasks 44 and 45 select BG2 alone as the first blend target until their cleanup frame.
        // BG0 still blends with BG3 above the wave but replaces the BG2 wave pixels beneath it
        // (move 57 and 330 captures).
        let waveUnblended = receipt.script.tasks.contains {
            !$0.sprite && [44, 45].contains($0.id) && $0.frame <= frame && frame < $0.frame + $0.duration - 1
        }
        // Task 12 keeps the Acid Armor picture on BG2 the same way for as long as its layer exists
        // (move 151 capture); `bg0UnblendedMask` is nil outside that window.
        let acidArmorUnblended = receipt.script.tasks.contains { !$0.sprite && $0.id == 12 }
        let waveMask = waveUnblended || acidArmorUnblended ? bg0UnblendedMask.flatMap { HGSSSpritePlaneCompositor.coverage($0) } : nil
        let objectMask = bg0UnblendedObjectMask.flatMap { HGSSSpritePlaneCompositor.coverage($0) }
        let unblendedMask = waveMask.map { wave in objectMask.map { zip(wave, $0).map { $0 || $1 } } ?? wave } ?? objectMask
        // The script's end clears BLDCNT before the last SPL buffer leaves the screen, so its
        // particles replace the 2D layers on that frame (move 292 capture).
        let unblended = brightnessUnblended || frame >= receipt.duration
        guard drawsParticles, let plane = HGSSParticleCompositor.render(samples: receipt.presentedSamples(at: particleFrame), programs: receipt.programs,
            projection: { receipt.projection(for: $0, at: particleFrame) }, pokepics: pokepics, unblended: unblended, unblendedMask: unblendedMask,
            underlay: bg0Underlay.flatMap { HGSSSpritePlaneCompositor.pixels($0) }, brightness: bg0Brightness, bundle: bundle) else { return nil }
        return bg0WindowMask.flatMap { HGSSSpritePlaneCompositor.applyWindowMask(image:plane,mask:$0,inside:false) } ?? plane
    }
}
