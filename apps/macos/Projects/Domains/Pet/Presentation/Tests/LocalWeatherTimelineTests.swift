import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

@MainActor
struct LocalWeatherTimelineTests {
    private final class Anchor {}
    private var bundle: Bundle { Bundle(for: Anchor.self) }
    private let player = GamePokemon(species: "Bulbasaur", level: 30)
    private let opponent = GamePokemon(species: "Snorlax", level: 30)

    @Test(arguments: [("rain", 19, 258), ("hail", 20, 276), ("sandstorm", 21, 220), ("sun", 22, 259)])
    func continuePlaysTheOriginalWeatherAnimationAfterTheMessageWait(kind: String, animationID: Int, particle: Int) throws {
        let source = try #require(HGSSCommonBattleAnimations.load(bundle: bundle)?.scripts[String(animationID)])
        #expect(source.targetsActor)
        #expect(source.commands.contains { $0.opcode == 51 && $0.arguments == [0, particle] })
        let step = LocalBattleStep(player: player, opponent: opponent, message: WeatherDialogue.continues(kind),
            weather: .init(kind: kind, phase: .continues))
        let timeline = try #require(LocalWeatherTimeline(step: step, reducedMotion: false, bundle: bundle))
        let playback = try #require(timeline.playback)
        #expect(playback.targetIsActor && playback.actorIsPlayer)
        #expect(playback.duration > 30)
        #expect(timeline.duration == LocalWeatherTimeline.leadIn + playback.duration)
        #expect(timeline.frame(at: 0).originalBattleAnimationID == nil)
        #expect(timeline.frame(at: 0).message == step.message)
        let playing = timeline.frame(at: LocalWeatherTimeline.leadIn + 1)
        #expect(playing.originalBattleAnimationID == animationID && playing.originalPlayerActs == true)
        #expect(playing.message == step.message)
        #expect(timeline.frame(at: timeline.duration).originalBattleAnimationID == nil)
        #expect(playing.player.hp == player.hp && playing.opponent.hp == opponent.hp)
    }

    /// With more trainer Pokémon left, the weather runs after the foe's faint page: the withdrawn foe stays off the field.
    @Test(arguments: [false, true]) func weatherAfterAKnockoutKeepsTheFaintedFoeWithdrawn(reducedMotion: Bool) throws {
        var fainted = opponent
        fainted.hp = 0
        var hurt = player
        hurt.hp -= 8
        for (phase, initialPlayerHP) in [(LocalBattleWeatherFeedback.Phase.continues, nil), (.damage(isPlayer: true), player.hp)] {
            let step = LocalBattleStep(player: hurt, opponent: fainted, message: WeatherDialogue.continues("sandstorm"),
                initialPlayerHP: initialPlayerHP, weather: .init(kind: "sandstorm", phase: phase))
            let timeline = try #require(LocalWeatherTimeline(step: step, reducedMotion: reducedMotion, bundle: bundle))
            for tick in 0...timeline.duration {
                let frame = timeline.frame(at: tick)
                #expect(frame.opponentOpacity == 0 && frame.opponentHUDX == -256, "\(phase) tick \(tick)")
            }
        }
    }

    @Test(arguments: [true, false]) func healScrollsHPWithoutBlinkThenShowsTheMessage(isPlayer: Bool) throws {
        var startPlayer = player.hp, startOpponent = opponent.hp
        if isPlayer { startPlayer -= 8 } else { startOpponent -= 8 }
        let step = LocalBattleStep(player: player, opponent: opponent, message: "건조피부로 HP를 회복했다!",
            initialPlayerHP: startPlayer, initialOpponentHP: startOpponent, weather: .init(kind: "rain", phase: .heal(isPlayer: isPlayer)))
        let timeline = try #require(LocalWeatherTimeline(step: step, reducedMotion: false, bundle: bundle))
        #expect(timeline.playback == nil)
        #expect(timeline.duration == LocalWeatherTimeline.hpDuration + LocalWeatherTimeline.leadIn)
        let first = timeline.frame(at: 0)
        #expect(first.message.isEmpty && first.player.hp == startPlayer && first.opponent.hp == startOpponent)
        #expect(timeline.frame(at: LocalWeatherTimeline.hpDuration - 1).message.isEmpty)
        let done = timeline.frame(at: LocalWeatherTimeline.hpDuration)
        #expect(done.message == step.message && done.player.hp == player.hp && done.opponent.hp == opponent.hp)
        #expect((0...timeline.duration).allSatisfy { timeline.frame(at: $0).playerOpacity == 1 && timeline.frame(at: $0).opponentOpacity == 1 })
        #expect((0...timeline.duration).allSatisfy { timeline.frame(at: $0).originalBattleAnimationID == nil })
    }

    @Test(arguments: [true, false]) func damageWaitsFlickersThenScrollsHP(isPlayer: Bool) throws {
        var hurtPlayer = player, hurtOpponent = opponent
        if isPlayer { hurtPlayer.hp -= 5 } else { hurtOpponent.hp -= 5 }
        let step = LocalBattleStep(player: hurtPlayer, opponent: hurtOpponent, message: "싸라기눈이 덮쳤다!",
            initialPlayerHP: player.hp, initialOpponentHP: opponent.hp, weather: .init(kind: "hail", phase: .damage(isPlayer: isPlayer)))
        let timeline = try #require(LocalWeatherTimeline(step: step, reducedMotion: false, bundle: bundle))
        #expect(timeline.playback == nil)
        func opacity(_ tick: Int) -> Double {
            let frame = timeline.frame(at: tick)
            return isPlayer ? frame.playerOpacity : frame.opponentOpacity
        }
        func hp(_ tick: Int) -> Int { isPlayer ? timeline.frame(at: tick).player.hp : timeline.frame(at: tick).opponent.hp }
        for tick in 0..<LocalWeatherTimeline.leadIn { #expect(opacity(tick) == 1 && hp(tick) == hp(0)) }
        #expect(hp(0) == (isPlayer ? player.hp : opponent.hp))
        #expect(opacity(LocalWeatherTimeline.leadIn) == 0)
        let hpStart = LocalWeatherTimeline.leadIn + LocalConfusionTimeline.blinkDuration
        #expect(hp(hpStart) == hp(0) && opacity(hpStart) == 1)
        #expect(hp(timeline.duration) == hp(0) - 5)
        #expect(timeline.frame(at: timeline.duration).originalBattleAnimationID == nil)
    }

    @Test func overworldHailPlaysBeforeTheStartMessage() throws {
        let step = LocalBattleStep(player: player, opponent: opponent, message: WeatherDialogue.starts("hail"),
            startsBattle: true, weather: .init(kind: "hail", phase: .overworldStart))
        let timeline = try #require(LocalWeatherTimeline(step: step, reducedMotion: false, bundle: bundle))
        let animation = try #require(timeline.playback)
        #expect(timeline.frame(at: 0).originalBattleAnimationID == 20)
        #expect(timeline.frame(at: animation.duration - 1).message.isEmpty)
        #expect(timeline.frame(at: animation.duration).message == step.message)
        #expect(timeline.frame(at: animation.duration).originalBattleAnimationID == nil)
    }

    @Test func reducedMotionAndEndPagesHaveNoAnimation() throws {
        let continueStep = LocalBattleStep(player: player, opponent: opponent, message: "비가 계속 내리고 있다!",
            weather: .init(kind: "rain", phase: .continues))
        let reduced = try #require(LocalWeatherTimeline(step: continueStep, reducedMotion: true, bundle: bundle))
        #expect(reduced.duration == 8)
        for tick in 0...reduced.duration {
            #expect(reduced.frame(at: tick).originalBattleAnimationID == nil)
            #expect(reduced.frame(at: tick).playerOpacity == 1 && reduced.frame(at: tick).opponentOpacity == 1)
        }
        let end = LocalBattleStep(player: player, opponent: opponent, message: "비가 그쳤다!", weather: .init(kind: "rain", phase: .ends))
        #expect(LocalWeatherTimeline(step: end, reducedMotion: false, bundle: bundle) == nil)
    }

    @Test func weatherAnimationsDrawOriginalParticlesInTheBattleScene() throws {
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            if let url = bundle.url(forResource: name, withExtension: "ttf") { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
        }
        var root = URL(fileURLWithPath: #filePath)
        while root.path != "/" && !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let folder = root.appendingPathComponent("build/ux-review/weather")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func render(_ frame: BattleAnimationFrame) throws -> Data {
            let view = HGSSBattleScene(frame: frame, sprite: { _ in nil }, bundle: bundle).environment(\.hgssAssetBundle, bundle)
            let image = try #require(ImageRenderer(content: view).cgImage)
            #expect(image.width == 512 && image.height == 384)
            return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        }
        for kind in ["rain", "hail", "sandstorm", "sun"] {
            let step = LocalBattleStep(player: player, opponent: opponent, message: WeatherDialogue.continues(kind),
                weather: .init(kind: kind, phase: .continues))
            let timeline = try #require(LocalWeatherTimeline(step: step, reducedMotion: false, bundle: bundle))
            let still = try render(timeline.frame(at: 0))
            let middle = try render(timeline.frame(at: LocalWeatherTimeline.leadIn + (timeline.duration - LocalWeatherTimeline.leadIn) / 2))
            #expect(still != middle)
            try middle.write(to: folder.appendingPathComponent("\(kind)-middle.png"))
        }
    }
}
