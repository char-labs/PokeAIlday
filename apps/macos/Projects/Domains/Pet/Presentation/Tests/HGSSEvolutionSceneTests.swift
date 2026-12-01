import AppKit
import CoreText
import PetDomain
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
            if name == "intro" {
                let pixels = PixelMeasure(image)
                let interior = pixels.columns(inRows: 350..<351) {
                    $0.redComponent > 0.98 && $0.greenComponent > 0.98 && $0.blueComponent > 0.98
                }
                let left = try #require(interior.first), right = try #require(interior.last)
                #expect(left == 20)
                #expect(image.width - 1 - right == left)
            }
            try write(image, name: "evolution-\(name)")
        }
    }

    /// 2026-11-28 request: after an evolution the "wants to learn" lines showed on an empty panel. In HGSS the
    /// evolution scene itself asks (asm/unk_020755E8.s calls MonTryLearnMoveOnLevelUp before it closes), so the
    /// evolved Pokémon and its background stay behind the dialogue until the learning is settled.
    @Test func learningAfterTheCongratulationsKeepsTheSceneUntilItIsSettled() async throws {
        let bundle = try resources()
        let messages = HGSSEvolutionScene.Messages(evolving: "오잉..? 파이리의 상태가...!",
            congratulations: "축하합니다! 리자드로 진화했습니다!", stopped: "어라…? 파이리의 변화가 멈췄다!")
        let end = HGSSEvolutionScreen.timeline(sourceName: "Charmander", targetName: "Charmeleon", messages: messages,
                                               reduced: false, bundle: bundle).endFrame
        let host = EvolutionLearningHost()
        let view = NSHostingView(rootView: EvolutionLearningHostView(host: host, messages: messages, startTick: end)
            .environment(\.hgssAssetBundle, bundle).environment(\.colorScheme, .light))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 512, height: 384), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        // The scene's playback runs on the main actor: wait by suspending, not by spinning the run loop.
        func settle(_ seconds: Double) async throws { window.contentView?.layoutSubtreeIfNeeded(); try await Task.sleep(for: .seconds(seconds)) }
        func learningShown() -> Bool {
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
            view.cacheDisplay(in: view.bounds, to: rep)
            return rep.colorAt(x: 256, y: 192)?.usingColorSpace(.sRGB).map { $0.redComponent > 0.8 && $0.greenComponent < 0.4 && $0.blueComponent < 0.4 } ?? false
        }
        try await settle(0.3)
        #expect(!learningShown())
        host.confirm += 1
        try await settle(0.5)
        #expect(learningShown())
        #expect(host.finished == nil)
        host.learning = false
        try await settle(1)
        #expect(host.finished == true)
        let timeline = HGSSEvolutionScreen.timeline(sourceName: "Charmander", targetName: "Charmeleon", messages: messages,
                                                    reduced: false, bundle: bundle)
        var pokemon = GamePokemon(species: "Charmeleon")
        pokemon.moves = [.init(name: "Scratch", power: 40, pp: 35, maxPP: 35, moveId: 10)]
        let shot = HGSSEvolutionScene(frame: timeline.frame(at: end), sourceName: "Charmander", targetName: "Charmeleon",
                                      messages: messages, showsPrompt: false)
            .overlay { MoveLearningPanel(pokemon: pokemon, move: .init(name: "Ember", power: 40, pp: 25, maxPP: 25, moveId: 52),
                                         onLearn: { _, _ in }, onLater: {}) }
            .environment(\.hgssAssetBundle, bundle)
        // The panel registers its keys through an AppKit view, which ImageRenderer cannot draw.
        let shotView = NSHostingView(rootView: shot.environment(\.colorScheme, .light))
        shotView.frame = CGRect(x: 0, y: 0, width: 512, height: 384)
        window.contentView = shotView
        try await settle(0.3)
        let rep = try #require(shotView.bitmapImageRepForCachingDisplay(in: shotView.bounds))
        shotView.cacheDisplay(in: shotView.bounds, to: rep)
        try write(try #require(rep.cgImage), name: "evolution-learning")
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
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent("\(name).png"))
    }
}

@MainActor private final class EvolutionLearningHost: ObservableObject {
    @Published var confirm = 0
    @Published var learning = true
    var finished: Bool?
}

private struct EvolutionLearningHostView: View {
    @ObservedObject var host: EvolutionLearningHost
    let messages: HGSSEvolutionScene.Messages
    let startTick: Int
    var body: some View {
        // Pure sRGB red: the system `Color.red` is a different shade on each macOS (macOS 27: 0.82, 0.36, 0.27).
        HGSSEvolutionScreen(sourceName: "Charmander", targetName: "Charmeleon", messages: messages,
                            confirmSignal: host.confirm, cancelSignal: 0, onCommit: {}, onFinish: { host.finished = $0 },
                            learning: host.learning ? AnyView(Color(red: 1, green: 0, blue: 0).frame(width: 512, height: 384)) : nil,
                            startTick: startTick)
    }
}
