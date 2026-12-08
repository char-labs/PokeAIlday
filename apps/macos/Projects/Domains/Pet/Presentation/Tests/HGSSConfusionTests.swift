import Foundation
import PetDomain
import Testing
@testable import PetPresentation

@MainActor
struct HGSSConfusionTests {
    private final class Anchor {}
    private var bundle: Bundle { Bundle(for: Anchor.self) }

    @Test(arguments: [true, false]) func originalCommonScriptUsesConfusedActorAndFiniteParticles(isPlayer: Bool) throws {
        let catalog = try #require(HGSSCommonBattleAnimations.load(bundle: bundle))
        #expect(catalog.sourceCommit == "e1d5a4606640e31c44d36714ad0b5cdd9c8763fd")
        let source = try #require(catalog.scripts["6"])
        #expect(source.targetsActor)
        let command = try #require(source.commands.first { $0.opcode == 46 })
        #expect(command.arguments == [0, 5, 17])
        #expect(command.callback == [[0, 1, 5, 0, 0, 0], [1, 0, 8256, 0]])
        let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID: 0, battleAnimationID: 6,
            actorIsPlayer: isPlayer, bundle: bundle))
        #expect(receipt.targetIsActor && receipt.actorPoint == receipt.targetPoint)
        #expect(receipt.script.emitters.count == 1)
        #expect(receipt.script.emitters.first?.resourceIndex == 27)
        #expect(receipt.script.emitters.first?.emitterIndex == 5)
        #expect(receipt.duration > 30 && receipt.duration < 150)
        #expect(receipt.motion.frames.contains { !$0.isEmpty })
        #expect(receipt.samples(at: receipt.duration + 2).isEmpty)
        #expect(receipt.diagnostics == ["Pokémon clone palette snapshot not frame-validated"])
        #expect(receipt.script.sounds.contains { $0.opcode == 25 && $0.arguments == [2001, -117, 4, 4] })
        #expect(HGSSOriginalMovePlayback.cached(moveID: 6, bundle: bundle)?.sourceScriptID == 6)
    }

    @Test(arguments: [true, false]) func phaseOrderingCleanupAndReducedMotion(isPlayer: Bool) throws {
        let player = GamePokemon(species: "Bulbasaur", level: 30)
        let opponent = GamePokemon(species: "Snorlax", level: 30)
        for phase in [LocalBattleConfusion.Phase.inflicted, .active] {
            let step = LocalBattleStep(player: player, opponent: opponent, message: "混乱",
                confusion: .init(isPlayer: isPlayer, phase: phase))
            let timeline = try #require(LocalConfusionTimeline(step: step, reducedMotion: false, bundle: bundle))
            #expect(timeline.frame(at: 0).message == (phase == .inflicted ? "" : "混乱"))
            #expect(timeline.frame(at: timeline.leadIn + 1).originalPlayerActs == isPlayer)
            #expect(timeline.frame(at: timeline.duration).message == "混乱")
            #expect(timeline.frame(at: timeline.duration).originalBattleAnimationID == nil)
            let reduced = try #require(LocalConfusionTimeline(step: step, reducedMotion: true, bundle: bundle))
            #expect(reduced.duration == 8)
            #expect(reduced.frame(at: 0).originalFrame == reduced.frame(at: 7).originalFrame)
            #expect(reduced.frame(at: 0).playerX == 0 && reduced.frame(at: 0).opponentX == 0)
        }
    }

    @Test(arguments: [true, false]) func originalSelfHitBlinkFinishesBeforeHPAndRestoresVisibility(isPlayer: Bool) throws {
        var player = GamePokemon(species: "Charizard", level: 42)
        var opponent = GamePokemon(species: "Venusaur", level: 50)
        player.hp = 1; opponent.hp = 1
        if isPlayer { player.hp = 0 } else { opponent.hp = 0 }
        let step = LocalBattleStep(player: player, opponent: opponent, message: "자해",
            initialPlayerHP: 1, initialOpponentHP: 1, confusion: .init(isPlayer: isPlayer, phase: .selfHit))
        let timeline = try #require(LocalConfusionTimeline(step: step, reducedMotion: false, bundle: bundle))
        #expect(timeline.playback == nil)
        for age in 0..<LocalConfusionTimeline.blinkDuration {
            let frame = timeline.frame(at: timeline.leadIn + age)
            #expect(frame.player.hp == 1 && frame.opponent.hp == 1)
            let expected = age < 16 && age / 3 % 2 == 0 ? 0.0 : 1.0
            #expect((isPlayer ? frame.playerOpacity : frame.opponentOpacity) == expected)
            #expect(frame.originalBattleAnimationID == nil)
        }
        let final = timeline.frame(at: timeline.duration)
        #expect(final.playerOpacity == 1 && final.opponentOpacity == 1)
        #expect((isPlayer ? final.player.hp : final.opponent.hp) == 0)
        let reduced = try #require(LocalConfusionTimeline(step: step, reducedMotion: true, bundle: bundle))
        #expect(reduced.frame(at: 0).playerOpacity == 1 && reduced.frame(at: 0).opponentOpacity == 1)
        #expect((isPlayer ? reduced.frame(at: reduced.duration).player.hp : reduced.frame(at: reduced.duration).opponent.hp) == 0)
    }

    /// A last Thrash that knocks out a trainer's Pokémon confuses its user after the foe's faint page (deferred end of
    /// turn): the withdrawn foe must not come back with an empty HP bar while the confusion plays.
    @Test(arguments: [false, true]) func fatigueAfterAKnockoutKeepsTheFaintedFoeWithdrawn(reducedMotion: Bool) throws {
        let player = GamePokemon(species: "Gyarados", level: 30)
        var opponent = GamePokemon(species: "Pidgey", level: 5)
        opponent.hp = 0
        let step = LocalBattleStep(player: player, opponent: opponent, message: "갸라도스는 지쳐서 혼란에 빠졌다!",
            confusion: .init(isPlayer: true, phase: .inflicted))
        let timeline = try #require(LocalConfusionTimeline(step: step, reducedMotion: reducedMotion, bundle: bundle))
        for tick in 0...timeline.duration {
            let frame = timeline.frame(at: tick)
            #expect(frame.opponentOpacity == 0 && frame.opponentHUDX == -256, "tick \(tick)")
            #expect(frame.playerOpacity == 1, "tick \(tick)")
        }
    }

}
