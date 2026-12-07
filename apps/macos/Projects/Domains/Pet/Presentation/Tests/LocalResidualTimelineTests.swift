import AppKit
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

@MainActor
struct LocalResidualTimelineTests {
    private final class Anchor {}
    private var bundle: Bundle { Bundle(for: Anchor.self) }
    private let player = GamePokemon(species: "Bulbasaur", level: 30)
    private let opponent = GamePokemon(species: "Rattata", level: 30)

    private func page(_ animationID: Int, order: LocalBattleResidualFeedback.Order) -> LocalBattleStep {
        var hurt = opponent, healed = player
        hurt.hp -= 6
        return LocalBattleStep(player: healed, opponent: hurt, message: "잔여 효과", initialPlayerHP: order == .drainBeforeMessage ? player.hp - 6 : player.hp,
            initialOpponentHP: opponent.hp, residual: .init(battleAnimationID: animationID, isPlayer: false, order: order))
    }

    @Test(arguments: [2, 3, 14, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40])
    func everyResidualAnimationIsBundledAndPlays(animationID: Int) throws {
        let source = try #require(HGSSCommonBattleAnimations.load(bundle: bundle)?.scripts[String(animationID)])
        #expect(source.targetsActor == (animationID != 32))
        let timeline = try #require(LocalResidualTimeline(step: page(animationID, order: .animationFirst), reducedMotion: false, bundle: bundle))
        let playback = try #require(timeline.playback)
        #expect(playback.duration > 0)
        #expect(timeline.frame(at: 1).originalBattleAnimationID == animationID)
    }

    @Test func poisonShowsTheMessageThenAnimatesThenScrollsHP() throws {
        let step = page(2, order: .messageFirst)
        let timeline = try #require(LocalResidualTimeline(step: step, reducedMotion: false, bundle: bundle))
        let animation = try #require(timeline.playback).duration
        let wait = LocalResidualTimeline.messageWait
        #expect(timeline.frame(at: 0).message == step.message && timeline.frame(at: 0).originalBattleAnimationID == nil)
        let playing = timeline.frame(at: wait + 1)
        #expect(playing.originalBattleAnimationID == 2 && playing.originalPlayerActs == false)
        #expect(playing.opponent.hp == opponent.hp)
        #expect(timeline.frame(at: wait + animation + LocalResidualTimeline.hpDuration / 2).opponent.hp < opponent.hp)
        // NO_BLINK: the battler never flickers.
        #expect((0...timeline.duration).allSatisfy { timeline.frame(at: $0).opponentOpacity == 1 })
        #expect(timeline.frame(at: timeline.duration).opponent.hp == step.opponent.hp)
    }

    @Test(arguments: [true, false])
    func poisonKeepsTheDefeatedOpponentOffscreen(reducedMotion: Bool) throws {
        var poisoned = player, defeated = opponent
        poisoned.status = .poison
        poisoned.hp = 0
        defeated.hp = 0
        let step = LocalBattleStep(player: poisoned, opponent: defeated, message: "독에 의해 데미지를 입었다!",
            initialPlayerHP: 1, initialOpponentHP: 0, residual: .init(battleAnimationID: 2, isPlayer: true, order: .messageFirst))
        let timeline = try #require(LocalResidualTimeline(step: step, reducedMotion: reducedMotion, bundle: bundle))
        if !reducedMotion { _ = try #require(timeline.playback) }
        let frames = (0...timeline.duration).map { timeline.frame(at: $0) }
        #expect(frames.allSatisfy { $0.opponentOpacity == 0 && $0.opponentHUDX == -256 })
        #expect(frames.allSatisfy { $0.playerOpacity == 1 && $0.playerHUDX == 0 })
        #expect(frames.first?.player.hp == 1)
        #expect(frames.last?.player.hp == 0)
    }

    @Test func leechSeedDrainsBothBarsBeforeTheMessage() throws {
        let step = page(32, order: .drainBeforeMessage)
        let timeline = try #require(LocalResidualTimeline(step: step, reducedMotion: false, bundle: bundle))
        let animation = try #require(timeline.playback).duration
        let first = timeline.frame(at: 1)
        // Seeder (player) acts; the seeded opponent is the target.
        #expect(first.originalBattleAnimationID == 32 && first.originalPlayerActs == true)
        #expect(first.message.isEmpty)
        let bars = timeline.frame(at: animation + LocalResidualTimeline.hpDuration)
        #expect(bars.opponent.hp == step.opponent.hp && bars.player.hp == step.player.hp)
        #expect(bars.message == step.message)
        #expect(timeline.frame(at: animation + LocalResidualTimeline.hpDuration - 1).message.isEmpty)
    }

    @Test func bindAnimatesThenShowsTheMessageBeforeHP() throws {
        let step = page(33, order: .animationFirst)
        let timeline = try #require(LocalResidualTimeline(step: step, reducedMotion: false, bundle: bundle))
        let animation = try #require(timeline.playback).duration
        #expect(timeline.frame(at: 1).message.isEmpty)
        let message = timeline.frame(at: animation)
        #expect(message.message == step.message && message.opponent.hp == opponent.hp)
        #expect(timeline.frame(at: timeline.duration).opponent.hp == step.opponent.hp)
    }

    /// Renders each residual mid-animation next to its idle frame: the original particles must actually draw.
    @Test(arguments: [2, 3, 14, 30, 31, 32, 33, 38, 40])
    func residualAnimationsDrawOnTheBattleScene(animationID: Int) throws {
        let timeline = try #require(LocalResidualTimeline(step: page(animationID, order: .animationFirst), reducedMotion: false, bundle: bundle))
        let duration = try #require(timeline.playback).duration
        let idle = try pixels(timeline.frame(at: timeline.duration))
        let ticks = [duration / 4, duration / 2, duration * 3 / 4]
        let frames = try ticks.map { try pixels(timeline.frame(at: $0)) }
        #expect(frames.contains { $0.data != idle.data }, "animation \(animationID) drew nothing")
        let sheet = NSImage(size: NSSize(width: 512 * 4, height: 384))
        sheet.lockFocus()
        for (index, image) in ([idle] + frames).enumerated() {
            NSGraphicsContext.current?.cgContext.draw(image.cg, in: CGRect(x: index * 512, y: 0, width: 512, height: 384))
        }
        sheet.unlockFocus()
        let rep = try #require(sheet.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        try #require(rep.representation(using: .png, properties: [:]))
            .write(to: try directory().appendingPathComponent("residual-\(animationID).png"))
    }

    private func pixels(_ frame: BattleAnimationFrame) throws -> (cg: CGImage, data: Data) {
        let renderer = ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle)
            .environment(\.hgssAssetBundle, bundle))
        renderer.scale = 1
        let cg = try #require(renderer.cgImage)
        let data = try #require(cg.dataProvider?.data as Data?)
        return (cg, data)
    }

    private func directory() throws -> URL {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) {
            guard root.path != "/" else { throw CocoaError(.fileNoSuchFile) }
            root.deleteLastPathComponent()
        }
        let url = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func reducedMotionSkipsTheAnimation() throws {
        let timeline = try #require(LocalResidualTimeline(step: page(2, order: .messageFirst), reducedMotion: true, bundle: bundle))
        #expect(timeline.duration == 8)
        #expect((0...8).allSatisfy { timeline.frame(at: $0).originalBattleAnimationID == nil })
    }
}
