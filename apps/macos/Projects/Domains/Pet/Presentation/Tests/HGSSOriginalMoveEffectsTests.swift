import AppKit
import SwiftUI
import Testing
@testable import PetPresentation

private final class OriginalEffectsTestResources: NSObject {}

@MainActor
struct HGSSOriginalMoveEffectsTests {
    @Test func scriptMappingsAreNotMoveNumbersAndEveryTextureLoads() throws {
        let bundle = Bundle(for: OriginalEffectsTestResources.self)
        let catalog = try #require(HGSSOriginalMoveEffects.load(bundle: bundle))
        #expect(catalog.moves["22"] == 53)
        #expect(catalog.moves["33"] == 64)
        #expect(catalog.moves["103"] == 132)
        #expect(catalog.program(for: nil) == nil)
        #expect(catalog.program(for: 9999) == nil)
        for index in catalog.moves.values { #expect(catalog.programs[String(index)] != nil) }
        for program in catalog.programs.values {
            #expect(program.duration > 0 && program.duration <= 240)
            for texture in program.textures {
                let url = try #require(bundle.url(forResource: texture, withExtension: "png"))
                let image = try #require(NSImage(contentsOf: url))
                #expect(image.size.width > 0 && image.size.height > 0)
            }
        }
    }

    @Test func flamethrowerKeepsEmittingBeyondThirtyTwoFrames() throws {
        let bundle = Bundle(for: OriginalEffectsTestResources.self)
        let catalog = try #require(HGSSOriginalMoveEffects.load(bundle: bundle))
        let program = try #require(catalog.program(for: 53))
        #expect(program.emitters[1].life == 60)
        #expect(program.emitters[1].colorCurve != nil)
        let view = HGSSOriginalParticleOverlay(program: program, progress: 0.8,
            source: CGPoint(x: 190, y: 180), target: CGPoint(x: 384, y: 120),
            reducedMotion: false, moveID: 53, tick: 58, bundle: bundle).frame(width: 512, height: 384)
        let renderer = ImageRenderer(content: view)
        let image = try #require(renderer.cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)
        var visible = false
        for y in stride(from: 80, to: 240, by: 2) {
            for x in stride(from: 160, to: 440, by: 2) {
                if (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.01 { visible = true; break }
            }
            if visible { break }
        }
        #expect(visible)
    }

    @Test func fractionalEmissionCountsCarryBetweenBursts() throws {
        let bundle = Bundle(for: OriginalEffectsTestResources.self)
        let catalog = try #require(HGSSOriginalMoveEffects.load(bundle: bundle))
        let program = try #require(catalog.program(for: 84))
        let emitter = program.emitters[1]
        let frames = HGSSOriginalMoveEffects.emissionFrames(for: emitter)
        let bursts = (emitter.life - 1) / max(1, emitter.interval) + 1
        #expect(frames.count == Int(Double(bursts) * emitter.emissionCount))
        #expect(frames.count > bursts)
        #expect(frames.allSatisfy { $0 >= 0 && $0 < emitter.life })
    }

    @Test func originalParticleLayersRenderAtDifferentPhases() throws {
        let bundle = Bundle(for: OriginalEffectsTestResources.self)
        let catalog = try #require(HGSSOriginalMoveEffects.load(bundle: bundle))
        for move in [22, 33, 52, 55, 84, 103] {
            let program = try #require(catalog.program(for: move))
            let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID:move,actorPoint:CGPoint(x:110,y:280),targetPoint:CGPoint(x:380,y:170),bundle:bundle))
            let peak = try #require(receipt.motion.frames.indices.max { a,b in
                receipt.samples(at:a).filter { $0.particle.alpha * $0.particle.animatedAlpha > 0 }.count < receipt.samples(at:b).filter { $0.particle.alpha * $0.particle.animatedAlpha > 0 }.count
            })
            var hasVisiblePixels = false
            for phase in [0.2, 0.5, 0.8, Double(peak) / Double(max(1,receipt.duration))] {
                let view = HGSSOriginalParticleOverlay(program: program, progress: phase,
                    source: CGPoint(x: 110, y: 280), target: CGPoint(x: 380, y: 170),
                    reducedMotion: false, moveID: move, bundle: bundle).frame(width: 512, height: 384)
                let renderer = ImageRenderer(content: view)
                let image = try #require(renderer.cgImage)
                #expect(image.width == 512 && image.height == 384)
                let bitmap = NSBitmapImageRep(cgImage: image)
                for y in stride(from: 0, to: 384, by: 2) {
                    for x in stride(from: 0, to: 512, by: 2) {
                        if (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.01 { hasVisiblePixels = true }
                    }
                }
                let folder = URL(fileURLWithPath: "/tmp/poke-move-review", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("move-\(move)-\(phase).png"))
            }
            #expect(hasVisiblePixels, "No visible particles for move \(move)")
        }
    }
}
