import AppKit
import CoreText
import SwiftUI
import Testing
@testable import PetPresentation

private final class EvolutionFixtureResources: NSObject {}

@MainActor
@Suite(.serialized)
struct HGSSEvolutionSceneTests {
    private let timeline = HGSSEvolutionTimeline(introLength: 40, swirlLength: 202, finaleLength: 74, revealLength: 40)

    @Test func paletteAndSpriteFadesFollowTheOriginalStepping() {
        // PaletteData_BeginPaletteFade: first level at once, then two levels every wait + 1 frames.
        #expect((0...4).map { HGSSEvolutionTimeline.paletteFade(elapsed: $0, wait: 2, rising: true) } == [0, 2, 2, 2, 4])
        #expect(HGSSEvolutionTimeline.paletteFade(elapsed: HGSSEvolutionTimeline.paletteFadeLength(wait: 2), wait: 2, rising: true) == 16)
        #expect(HGSSEvolutionTimeline.paletteFade(elapsed: HGSSEvolutionTimeline.paletteFadeLength(wait: 2) - 1, wait: 2, rising: true) == 14)
        #expect(HGSSEvolutionTimeline.paletteFade(elapsed: 0, wait: 1, rising: false) == 16)
        // Pokepic_StartPaletteFade: one level every delay + 1 frames.
        #expect([0, 4, 5, 79, 80].map { HGSSEvolutionTimeline.spriteFade(elapsed: $0, delay: 4, rising: true) } == [0, 0, 1, 15, 16])
    }

    @Test func pokemonAlternateFasterEachCycleUntilTheStepReachesSixtyFour() {
        func scales(_ elapsed: Int) -> [Int] {
            let value = HGSSEvolutionTimeline.alternation(elapsed: elapsed)
            return [value.source, value.target]
        }
        #expect(scales(0) == [256, 0])
        #expect(scales(1) == [248, 8])
        #expect(scales(32) == [0, 256])
        #expect(scales(64) == [256, 0])   // step 8 → 16
        #expect(scales(96) == [256, 0])   // 16 frames each way
        #expect(scales(112) == [256, 0])  // step 32 → 64
        #expect(scales(116) == [0, 256])
        #expect(scales(120) == [256, 0])
        for elapsed in 0...240 { #expect(scales(elapsed).reduce(0, +) == 256) }
    }

    @Test func sceneRunsWhitenClampAlternateFlashRestoreAndCongratulations() {
        let start = timeline.frame(at: 0)
        #expect(start.black == 16 && start.message == nil && start.sourceScale == 256 && start.targetScale == 0)
        let whiten = timeline.frame(at: timeline.whitenFrame + 20)
        #expect(whiten.windowTop == 40 && whiten.windowBottom == 120 && whiten.spriteWhite == 4 && whiten.particleFrame == 20)
        #expect(whiten.sourceScale == 256 && whiten.message == .evolving)
        #expect(timeline.frame(at: timeline.alternateFrame + 32).targetScale == 256)
        let flash = timeline.frame(at: timeline.flashFrame)
        #expect(flash.sourceScale == 0 && flash.targetScale == 256 && flash.windowTop == 40 && flash.spriteWhite == 16)
        #expect(timeline.frame(at: timeline.restoreFrame - 1).backgroundWhite == 16)
        #expect(timeline.frame(at: timeline.restoreFrame - 1).windowTop == 0)
        let reveal = timeline.frame(at: timeline.revealFrame)
        #expect(reveal.backgroundWhite == 0 && reveal.spriteWhite == 0 && reveal.targetAnimationTick == 0)
        let end = timeline.frame(at: timeline.endFrame)
        #expect(end.message == .congratulations && end.black == 0 && end.targetScale == 256)
        #expect(timeline.frame(at: timeline.endFrame + 100, closedAt: timeline.endFrame + 90).black > 0)
    }

    @Test func openingMessageHoldsTheSceneUntilConfirmationInBothMotionModes() {
        for reduced in [false, true] {
            var scene = timeline
            scene.reduced = reduced
            let heldTick = scene.playbackTick(proposed: scene.commitFrame + 100, openingConfirmed: false)
            let waiting = scene.frame(at: heldTick)
            #expect(heldTick == scene.introEndFrame)
            #expect(waiting.message == .evolving && waiting.targetScale == 0 && waiting.particleFrame == nil)
            #expect(scene.playbackTick(proposed: scene.commitFrame, openingConfirmed: true) == scene.commitFrame)
        }
    }

    @Test func cancelWaitsForTheAlternationAndRestoresTheSourcePokemon() throws {
        #expect(timeline.cancelFrame(requestedAt: 0) == timeline.alternateFrame)
        #expect(timeline.cancelFrame(requestedAt: timeline.flashFrame) == nil)
        let cancel = try #require(timeline.cancelFrame(requestedAt: timeline.alternateFrame + 50))
        #expect(timeline.frame(at: cancel + 4, cancelledAt: cancel).backgroundWhite == 8)
        let restored = timeline.frame(at: timeline.cancelRestoreFrame(cancel), cancelledAt: cancel)
        #expect(restored.sourceScale == 256 && restored.targetScale == 0 && restored.windowTop == 0 && restored.particleFrame == nil)
        #expect(restored.backgroundWhite == 16 && restored.spriteWhite == 16)
        let message = timeline.frame(at: timeline.cancelMessageFrame(cancel), cancelledAt: cancel)
        #expect(message.message == .stopped && message.spriteWhite == 0 && message.backgroundWhite == 0)
        #expect(timeline.frame(at: timeline.cancelEndFrame(cancel), cancelledAt: cancel).black == 16)
    }

    @Test func reducedMotionSwapsThePokemonWithoutFlashBarsOrParticles() {
        var reduced = timeline
        reduced.reduced = true
        for tick in 0...reduced.endFrame {
            let frame = reduced.frame(at: tick)
            #expect(frame.backgroundWhite == 0 && frame.spriteWhite == 0 && frame.windowTop == 0 && frame.particleFrame == nil)
            #expect([frame.sourceScale, frame.targetScale].sorted() == [0, 256])
        }
        #expect(reduced.frame(at: reduced.endFrame).message == .congratulations)
    }

    @Test func originalParticleProgramDrivesTheSceneLengthsAndRendersEveryPhase() throws {
        let bundle = try resources()
        let artwork = HGSSEvolutionArtwork.shared(in: bundle)
        #expect(artwork.programs[0]?.emitters.count == 13)
        #expect(artwork.background != nil && artwork.messageWindow != nil)
        // The alternation lasts until the last swirl emitter dies: about 200 frames in the original.
        #expect((190...215).contains(artwork.swirlLength))
        #expect((60...90).contains(artwork.finaleLength))
        let messages = HGSSEvolutionScene.Messages(evolving: "오잉..? 파이리의 상태가...!",
            congratulations: "축하합니다! 리자드로 진화했습니다!", stopped: "어라…? 파이리의 변화가 멈췄다!")
        let timeline = HGSSEvolutionScreen.timeline(sourceName: "Charmander", targetName: "Charmeleon", messages: messages,
                                                    reduced: false, bundle: bundle)
        #expect(!artwork.samples(at: 10).isEmpty)
        #expect(!artwork.samples(at: timeline.alternateFrame - timeline.whitenFrame + 60).isEmpty)
        #expect(!artwork.samples(at: timeline.restoreFrame - timeline.whitenFrame + 10).isEmpty)
        let cancel = try #require(timeline.cancelFrame(requestedAt: timeline.alternateFrame + 70))
        let shots: [(String, Int, Int?)] = [
            ("intro", timeline.introEndFrame, nil), ("whiten", timeline.whitenFrame + 30, nil),
            ("swirl-early", timeline.alternateFrame + 20, nil), ("swirl-mid", timeline.alternateFrame + 100, nil),
            ("swirl-late", timeline.alternateFrame + 180, nil), ("flash", timeline.flashFrame + 12, nil),
            ("restore", timeline.restoreFrame + 12, nil), ("end", timeline.endFrame, nil),
            ("cancelled", timeline.cancelMessageFrame(cancel) + 30, cancel),
        ]
        for (name, tick, cancelled) in shots {
            let view = HGSSEvolutionScene(frame: timeline.frame(at: tick, cancelledAt: cancelled), sourceName: "Charmander",
                targetName: "Charmeleon", messages: messages, showsPrompt: name == "end")
                .environment(\.hgssAssetBundle, bundle)
            let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light))
            renderer.scale = 1
            let image = try #require(renderer.cgImage)
            #expect(image.width == 512 && image.height == 384)
            try write(image, name: "evolution-\(name)")
        }
    }

    private func resources() throws -> Bundle {
        let bundle = Bundle(for: EvolutionFixtureResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return bundle
    }

    private func write(_ image: CGImage, name: String) throws {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) {
            guard root.path != "/" else { throw CocoaError(.fileNoSuchFile) }
            root.deleteLastPathComponent()
        }
        let directory = root.appendingPathComponent("docs/generated/hgss-audit", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
