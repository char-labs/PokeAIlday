import AppKit
import SwiftUI

/// The original HGSS evolution scene exported by `scripts/export-hgss-evolution-artwork.py`: the
/// 13-emitter SPA, BG3 and the message window. Missing artwork (a checkout without
/// `make private-assets`) leaves the layers empty rather than failing.
@MainActor
final class HGSSEvolutionArtwork {
    private struct Manifest: Decodable {
        let version: Int
        let program: HGSSOriginalMoveEffects.Program
        let textColors: [String: [Int]]
    }

    /// `sub_0207C854` moves every emitter to (0, 8 · 172, 0).
    static let emitterPosition = HGSSParticleSimulation.Vector(y: 8 * 172)
    /// Emitter 0 starts with the white fade; these join when the Pokémon start alternating, 40 frames later.
    static let swirlEmitters = [1, 2, 7, 8, 9, 11]
    static let swirlDelay = 40
    static let flashEmitters = [3, 4, 5, 6, 10]
    static let finaleEmitter = 12
    /// Used when the particle program is missing: the original scene's lengths.
    static let fallbackSwirlLength = 202
    static let fallbackFinaleLength = 74

    private static var cache: [ObjectIdentifier: HGSSEvolutionArtwork] = [:]
    static func shared(in bundle: Bundle) -> HGSSEvolutionArtwork {
        if let artwork = cache[ObjectIdentifier(bundle)] { return artwork }
        let artwork = HGSSEvolutionArtwork(bundle: bundle)
        cache[ObjectIdentifier(bundle)] = artwork
        return artwork
    }

    let bundle: Bundle
    let programs: [Int: HGSSOriginalMoveEffects.Program]
    let background: NSImage?
    let messageWindow: NSImage?
    let messageForeground: Color
    let messageShadow: Color
    /// Frames from the alternation's start until every emitter is gone.
    let swirlLength: Int
    /// Frames emitter 12 stays active.
    let finaleLength: Int
    /// Particle samples per frame; frame 0 is the timeline's `whitenFrame`.
    private let particles: HGSSParticleSimulation.Timeline?

    private init(bundle: Bundle) {
        self.bundle = bundle
        func image(_ name: String) -> NSImage? {
            (bundle.url(forResource: name, withExtension: "png", subdirectory: "HGSSEvolutionArtwork")
                ?? bundle.url(forResource: name, withExtension: "png")).flatMap(NSImage.init(contentsOf:))
        }
        background = image("evolution-background")
        messageWindow = image("evolution-message-window")
        let manifest = (bundle.url(forResource: "HGSSEvolutionEffects", withExtension: "json", subdirectory: "HGSSEvolutionArtwork")
            ?? bundle.url(forResource: "HGSSEvolutionEffects", withExtension: "json"))
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
        func color(_ role: String, fallback: Color) -> Color {
            guard let rgb = manifest?.textColors[role], rgb.count == 3 else { return fallback }
            return Color(red: Double(rgb[0]) / 255, green: Double(rgb[1]) / 255, blue: Double(rgb[2]) / 255)
        }
        messageForeground = color("messageForeground", fallback: HGSS.ink)
        messageShadow = color("messageShadow", fallback: .gray)
        guard let program = manifest?.program, manifest?.version == 1,
              program.emitters.indices.contains(Self.finaleEmitter) else {
            programs = [:]; particles = nil
            swirlLength = Self.fallbackSwirlLength; finaleLength = Self.fallbackFinaleLength
            return
        }
        programs = [0: program]
        func instance(_ emitter: Int, at frame: Int) -> HGSSParticleSimulation.EmitterInstance {
            .init(emitterIndex: emitter, startFrame: frame, position: Self.emitterPosition)
        }
        // The flash starts on the frame after the last swirl emitter dies, so the swirl is simulated
        // first; emitters created later never change the frames before them.
        let swirl = [instance(0, at: 0)] + Self.swirlEmitters.map { instance($0, at: Self.swirlDelay) }
        let swirlTimeline = HGSSParticleSimulation.simulate(program, instances: swirl)
        let swirlEnd = swirl.indices.compactMap { swirlTimeline.emitterEndFrames[$0] }.max()
        swirlLength = swirlEnd.map { $0 + 1 - Self.swirlDelay } ?? Self.fallbackSwirlLength
        let flash = Self.swirlDelay + swirlLength
        let restore = flash + HGSSEvolutionTimeline.paletteFadeLength(wait: 2) + 8
        let all = swirl + Self.flashEmitters.map { instance($0, at: flash) } + [instance(Self.finaleEmitter, at: restore)]
        let timeline = HGSSParticleSimulation.simulate(program, instances: all)
        finaleLength = timeline.emitterEndFrames[all.count - 1].map { $0 + 1 - restore } ?? Self.fallbackFinaleLength
        particles = timeline
    }

    func samples(at frame: Int) -> [HGSSParticleSimulation.Sample] {
        guard let particles, particles.frames.indices.contains(frame) else { return [] }
        return particles.frames[frame]
    }
}
