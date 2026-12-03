import Foundation
import PetDomain
import Testing
@testable import PetPresentation

private final class BattleTimelineResources: NSObject {}

struct BattleTimelineTests {
    @Test func legacyMoveNamesAndServerMessagesAreDisplayedInKorean() {
        let value = presentation(events: [
            .init(kind: "move", side: "player", hpBefore: 30, hpAfter: 20, maxHP: 30,
                  move: "Ice Beam", message: "Ice Beam! 급소에 맞았다!"),
        ])
        let frame = BattleTimeline(value, catalog: nil, reducedMotion: false).frame(at: 12)
        #expect(frame.message.contains("냉동빔"))
        #expect(!frame.message.contains("Ice Beam"))
        #expect(frame.move == "Ice Beam")
    }

    @Test func missesAndImmunityNeverAnimateAHit() throws {
        let catalog = try #require(BattleAnimationCatalog.load(bundle: Bundle(for: BattleTimelineResources.self)))
        let cases: [BattleVisualEvent] = [
            .init(kind: "move", side: "player", hpBefore: 30, hpAfter: 30, maxHP: 30, move: "Tackle", missed: true),
            .init(kind: "move", side: "player", hpBefore: 30, hpAfter: 30, maxHP: 30, move: "Tackle", effectiveness: 0),
        ]
        for event in cases {
            let timeline = BattleTimeline(presentation(events: [event]), catalog: catalog, reducedMotion: false)
            for index in 0...timeline.totalFrames {
                let frame = timeline.frame(at: index)
                #expect(frame.effect.isEmpty && frame.playerX == 0 && frame.opponentX == 0)
                #expect(frame.opponent.hp == 30)
            }
        }
    }

    @Test func effectivenessAndRanksAreDisplayedWithoutRecalculatingDamage() {
        let events: [BattleVisualEvent] = [
            .init(kind: "move", side: "player", hpBefore: 30, hpAfter: 9, maxHP: 30,
                move: "Tackle", message: "효과가 굉장했다! 4배", effectiveness: 400, critical: true),
            .init(kind: "stat", side: "opponent", hpBefore: 9, hpAfter: 9, maxHP: 30,
                message: "방어가 떨어졌다!", stat: "defense", stages: -1),
        ]
        let value = presentation(events: events)
        #expect(value.isPlayable)
        let timeline = BattleTimeline(value, catalog: nil, reducedMotion: false)
        #expect(timeline.frame(at: 0).message.contains("4배"))
        let frame = timeline.frame(at: timeline.totalFrames - 10)
        #expect(frame.effect == "stat" && frame.statDelta == -1)
        #expect(frame.opponent.hp == 9)
    }
    private func presentation(events: [BattleVisualEvent]) -> BattlePresentation {
        BattlePresentation(id: UUID(), player: GamePokemon(species: "Bulbasaur", level: 5),
            opponent: GamePokemon(species: "Pidgey", level: 5), events: events)
    }

    @Test func orderedAttacksApplyOnlyServerHPAndKeepFinalOpponent() {
        let value = presentation(events: [
            .init(kind: "move", side: "player", hpBefore: 30, hpAfter: 20, maxHP: 30, move: "Tackle"),
            .init(kind: "move", side: "opponent", hpBefore: 30, hpAfter: 24, maxHP: 30, move: "Tackle"),
        ])
        let timeline = BattleTimeline(value, catalog: nil, reducedMotion: false)
        #expect(timeline.frame(at: 0).opponent.hp == 30)
        #expect(timeline.frame(at: 18).opponent.hp == 30)
        #expect(timeline.frame(at: timeline.totalFrames).opponent.hp == 20)
        #expect(timeline.frame(at: timeline.totalFrames).player.hp == 24)
        #expect(timeline.frame(at: timeline.totalFrames).opponent.id == value.opponent.id)
    }

    @Test func faintKeepsSpriteUntilItsOwnEventThenHidesIt() {
        let value = presentation(events: [
            .init(kind: "move", side: "player", hpBefore: 30, hpAfter: 0, maxHP: 30, move: "Tackle"),
            .init(kind: "faint", side: "opponent", hpBefore: 0, hpAfter: 0, maxHP: 30),
        ])
        let timeline = BattleTimeline(value, catalog: nil, reducedMotion: false)
        #expect(timeline.frame(at: 0).opponentOpacity == 1)
        #expect(timeline.frame(at: timeline.totalFrames).opponentOpacity == 0)
        #expect(timeline.frame(at: timeline.totalFrames).opponent.hp == 0)
    }

    @Test func reducedMotionHasNoShakeLungeOrEffects() {
        let value = presentation(events: [.init(kind: "move", side: "player", hpBefore: 30, hpAfter: 10, maxHP: 30, move: "Tackle")])
        let timeline = BattleTimeline(value, catalog: nil, reducedMotion: true)
        for index in 0...timeline.totalFrames {
            let frame = timeline.frame(at: index)
            #expect(frame.effect.isEmpty)
            #expect(frame.playerX == 0 && frame.playerY == 0 && frame.opponentX == 0 && frame.opponentY == 0)
            #expect(frame.playerOpacity == 1 && frame.opponentOpacity == 1)
            #expect(frame.spriteTick == 0)
        }
        #expect(timeline.frame(at: timeline.totalFrames).opponent.hp == 10)
    }

    @Test func captureUsesActualChecksAndSuccessShowsThreePhysicalShakes() {
        for checks in 0...4 {
            let value = presentation(events: [.init(kind: "capture", side: "opponent", hpBefore: 30, hpAfter: 30,
                maxHP: 30, move: "greatBall", shakes: checks, caught: checks == 4)])
            #expect(value.isPlayable)
            let timeline = BattleTimeline(value, catalog: nil, reducedMotion: false)
            #expect(timeline.frame(at: 20).captureShakeFrames == min(3, checks) * 12)
            #expect(timeline.frame(at: timeline.totalFrames).opponentOpacity == (checks == 4 ? 0 : 1))
        }
    }

    @Test func malformedMetadataIsNotPlayableAndDuplicateReceiptsAreIgnored() {
        let invalid = presentation(events: [.init(kind: "capture", side: "opponent", hpBefore: 40, hpAfter: 40,
            maxHP: 30, shakes: 4, caught: false)])
        #expect(!invalid.isPlayable)
        var gate = BattlePlaybackGate()
        let id = UUID()
        let first = gate.claim(id)
        let duplicate = gate.claim(id)
        let another = gate.claim(UUID())
        let olderDuplicate = gate.claim(id)
        #expect(first && !duplicate && another && !olderDuplicate)
    }

    @Test func unknownMovesPreserveNameAndUseSafeFallback() {
        let value = presentation(events: [.init(kind: "move", side: "player", hpBefore: 30, hpAfter: 15, maxHP: 30, move: "Future Move")])
        let timeline = BattleTimeline(value, catalog: nil, reducedMotion: false)
        #expect(timeline.frame(at: 12).message.contains("알 수 없는 기술"))
        #expect(timeline.frame(at: 12).move == "Future Move")
        #expect(timeline.frame(at: 12).playerX == 0)
    }

    @Test func damageHitBlinksInDiscreteFramesThenRestoresTheSprite() {
        let value = presentation(events: [.init(kind: "move", side: "player", hpBefore: 30, hpAfter: 10, maxHP: 30, move: "Future Move")])
        let timeline = BattleTimeline(value, catalog: nil, reducedMotion: false)
        #expect(timeline.frame(at: 12).opponentOpacity == 0)
        #expect(timeline.frame(at: 15).opponentOpacity == 1)
        #expect(timeline.frame(at: 30).opponentOpacity == 1)
        #expect(timeline.frame(at: 12).spriteTick == 12)
        #expect(timeline.frame(at: timeline.totalFrames).opponentOpacity == 1)
        #expect(timeline.frame(at: timeline.totalFrames).opponent.hp == 10)
    }

    @Test func entranceUsesQuantizedSlidesAndReturnsToCanonicalGeometry() {
        let value = presentation(events: [])
        let timeline = BattleEntranceTimeline(player: value.player, opponent: value.opponent, reducedMotion: false)
        // Both start off-screen on their platforms and are in place on arrival (HGSS ov12_0225B494).
        let offScreen: CGFloat = (-80 - 192) * 2
        #expect(timeline.frame(at: 0).opponentX == offScreen)
        #expect(timeline.frame(at: 0).playerTrainer?.x == 336)
        #expect(timeline.frame(at: BattleEntranceTimeline.arrival).opponentX == 0)
        #expect(timeline.frame(at: BattleEntranceTimeline.arrival).playerTrainer?.x == HGSSTrainerBackPose.restX)
        #expect(timeline.frame(at: 0).playerOpacity == 0)
        for tick in 0...timeline.totalFrames {
            let frame = timeline.frame(at: tick)
            for offset in [frame.playerX, frame.playerY, frame.opponentX, frame.opponentY, frame.playerHUDX, frame.opponentHUDX] {
                #expect(offset.truncatingRemainder(dividingBy: 2) == 0)
            }
            #expect(frame.player.hp == value.player.hp && frame.opponent.hp == value.opponent.hp)
            #expect(frame.opponentOpacity == 1)
        }
        #expect(timeline.frame(at: timeline.totalFrames).playerOpacity == 1)
        #expect(timeline.frame(at: timeline.totalFrames).playerTrainer == nil)
        let final = timeline.frame(at: timeline.totalFrames + 100)
        #expect(final.playerX == 0 && final.playerY == 0 && final.opponentX == 0 && final.opponentY == 0)
        #expect(final.playerHUDX == 0 && final.opponentHUDX == 0)
    }

    @Test func reducedEntranceNeverMovesOrFlashesAndLinkModeNeverClaimsWildEncounter() {
        let value = presentation(events: [])
        let timeline = BattleEntranceTimeline(player: value.player, opponent: value.opponent, reducedMotion: true, mode: .link)
        for tick in 0...timeline.totalFrames {
            let frame = timeline.frame(at: tick)
            #expect(frame.playerX == 0 && frame.playerY == 0 && frame.opponentX == 0 && frame.opponentY == 0)
            #expect(frame.opponentHUDX == 0 && frame.opponentOpacity == 1 && frame.opponentDarkness == 0)
            #expect(frame.pokemonTransition == nil && (frame.playerTrainer?.x ?? HGSSTrainerBackPose.restX) == HGSSTrainerBackPose.restX)
            // The player appears at "Go!" without growing or tinting.
            #expect(frame.playerOpacity == (tick >= BattleEntranceTimeline.reducedAnnouncement ? 1 : 0))
            #expect(frame.effect.isEmpty && frame.spriteTick == 0)
            #expect(!frame.message.contains("야생"))
        }
    }
}
