import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class CaptureTestResources: NSObject {}

@MainActor
struct HGSSCaptureTimelineTests {
    private func attempt(shakes: Int, ball: InventoryItem = .pokeBall) throws -> LocalCaptureAttempt {
        for seed in 0..<10_000 {
            let result = CapturePolicy.resolve(currentHP: 1, maxHP: 30, baseCatchRate: 45, ball: ball, seed: String(seed))
            if result.shakes == shakes { return .init(ball: ball, result: result, initialPartyCount: 1) }
        }
        throw CocoaError(.coderValueNotFound)
    }

    @Test func receiptsSelectAllPhasesAndKeepEachOutcomeConsistent() throws {
        let player = GamePokemon(species: "Bulbasaur"), opponent = GamePokemon(species: "Rattata")
        for checks in 0...4 {
            let timeline = HGSSCaptureTimeline(attempt: try attempt(shakes: checks))
            #expect(timeline.visibleShakes == min(3, checks))
            var phases = Set<String>()
            for tick in 0...timeline.duration {
                let v = timeline.visual(at: tick)
                phases.insert(String(describing: v.phase))
                let frame = timeline.frame(player: player, opponent: opponent, message: "test", at: tick)
                #expect(frame.player.hp == player.hp && frame.opponent.hp == opponent.hp)
                #expect(frame.playerOpacity == 1)
                if v.phase == .shaking { #expect(frame.opponentOpacity == 0) }
            }
            #expect(phases.isSuperset(of: ["throwing", "opening", "absorbing", "closing", "falling", "outcome", "finished"]))
            #expect(phases.contains("shaking") == (checks > 0))
            let final = timeline.visual(at: timeline.duration)
            #expect(final.ballOpacity == 0)
            #expect(final.opponentOpacity == (checks == 4 ? 0 : 1))
        }
    }

    @Test func reducedMotionKeepsOutcomeAndRemovesArcShakeRotationAndFlashes() throws {
        for checks in 0...4 {
            let timeline = HGSSCaptureTimeline(attempt: try attempt(shakes: checks), reducedMotion: true)
            #expect(timeline.duration <= 54)
            #expect(timeline.visibleShakes == min(3, checks))
            for tick in 0...timeline.duration {
                let v = timeline.visual(at: tick)
                #expect(v.angle == 0 && v.flash == 0 && v.sparkle == 0)
                #expect(v.point.x == 384)
            }
            #expect(timeline.visual(at: timeline.duration).opponentOpacity == (checks == 4 ? 0 : 1))
        }
    }

    @Test func trainerDeflectsMasterBallBeforeItCanOpen() {
        let attempt = LocalCaptureAttempt(deflectedBall: .masterBall, initialPartyCount: 1)
        for reducedMotion in [false, true] {
            let timeline = HGSSCaptureTimeline(attempt: attempt, reducedMotion: reducedMotion)
            let frames = (0...timeline.duration).map { timeline.visual(at: $0) }
            #expect(frames.allSatisfy { $0.cell < 8 && $0.opponentOpacity == 1 && !$0.locked })
            #expect(frames.last?.ballOpacity == 0)
        }
    }

    @Test func masterBallPlaysTheSourceSpinAndOpeningCells() throws {
        struct Sequence: Decodable {
            struct Frame: Decodable { let cell: Int; let duration: Int }
            let frames: [Frame]
        }
        struct Manifest: Decodable { let sequences: [Sequence] }
        let bundle = Bundle(for: CaptureTestResources.self)
        let url = try #require(bundle.url(forResource: "HGSSMasterBall", withExtension: "json"))
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: url))
        let timeline = HGSSCaptureTimeline(attempt: try attempt(shakes: 4, ball: .masterBall))
        let expected = manifest.sequences.flatMap { sequence in
            sequence.frames.flatMap { Array(repeating: $0.cell, count: $0.duration) }
        }
        let actual = (0...timeline.duration).map { timeline.visual(at: $0) }
            .prefix { [.throwing, .opening, .absorbing].contains($0.phase) }.map(\.cell)
        #expect(actual == expected)
    }

    @Test func ballCellsLoadAndCaptureScenesRenderForEveryBall() throws {
        let bundle = Bundle(for: CaptureTestResources.self)
        let player = GamePokemon(species: "Bulbasaur"), opponent = GamePokemon(species: "Rattata")
        var root = URL(fileURLWithPath: #filePath)
        while root.path != "/" && !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let folder = root.appendingPathComponent("build/ux-review/capture")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for ball in InventoryItem.allCases.filter({ $0.category == .balls }) {
            let icon = try #require(bundle.url(forResource: ball.hgssSpriteName, withExtension: "png"))
            #expect(NSImage(contentsOf: icon) != nil)
            for cell in 0..<10 {
                let url = try #require(bundle.url(forResource: String(format: "capture-%@-%02d", ball.rawValue, cell), withExtension: "png"))
                #expect(NSImage(contentsOf: url)?.size == (cell == 9 ? CGSize(width: 32, height: 32) : CGSize(width: 16, height: 16)))
            }
            let timeline = HGSSCaptureTimeline(attempt: try attempt(shakes: 4, ball: ball))
            #expect(timeline.visual(at: 8).ball == ball)
            let openingCells = (0...timeline.duration).map { timeline.visual(at: $0) }
                .filter { $0.phase == .opening }.map(\.cell)
            #expect(Set(openingCells) == [0, 8, 9])
            for tick in [8, 44, 60, 100, timeline.shakeStart + 6, timeline.outcomeStart + 22] {
                let frame = timeline.frame(player: player, opponent: opponent, message: CaptureDialogue.use(ball), at: tick)
                let renderer = ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle).environment(\.hgssAssetBundle, bundle))
                let cg = try #require(renderer.cgImage)
                #expect(cg.width == 512 && cg.height == 384)
                let data = try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
                try data.write(to: folder.appendingPathComponent("render-\(ball.rawValue)-\(tick).png"))
            }
        }
    }
}
