import Foundation
import Testing
@testable import PetPresentation

struct HGSSMoveSnatchTracksTests {
    @Test func sourceStagesChangeDepthAndJumpRowsWithoutVerticalInterpolation() throws {
        let first = try #require(HGSSMoveSnatchTracks.frame(args: [2], at: 0, actorIsPlayer: true))
        #expect(first.actorZ == 10 && first.actorOffset.y == 0)
        let second = try #require(HGSSMoveSnatchTracks.frame(args: [2], at: 16, actorIsPlayer: true))
        #expect(second.actorZ == -650 && second.actorOffset.y == -128)
        let third = try #require(HGSSMoveSnatchTracks.frame(args: [2], at: 32, actorIsPlayer: true))
        #expect(third.actorZ == -512 && third.actorOffset.y == 0)
    }
    @Test func enemyReversesOffscreenPassesAndRestoresItsOwnDepth() throws {
        let first = try #require(HGSSMoveSnatchTracks.frame(args: [2], at: 0, actorIsPlayer: false))
        #expect(first.actorZ == -650 && first.actorOffset.x < 0)
        let second = try #require(HGSSMoveSnatchTracks.frame(args: [2], at: 16, actorIsPlayer: false))
        #expect(second.actorZ == 10 && second.actorOffset.y == 128)
        let third = try #require(HGSSMoveSnatchTracks.frame(args: [2], at: 32, actorIsPlayer: false, originalZ: -700))
        #expect(third.actorZ == -700)
    }
    @Test func sourceFixedPointKeepsThePositiveEndpointOnePixelShort() throws {
        let lastUpdate = try #require(HGSSMoveSnatchTracks.frame(args: [2], at: 14, actorIsPlayer: true))
        let completionCheck = try #require(HGSSMoveSnatchTracks.frame(args: [2], at: 15, actorIsPlayer: true))
        #expect(lastUpdate.actorOffset.x == 540) // Native334, not335.
        #expect(completionCheck == lastUpdate)
        let final = try #require(HGSSMoveSnatchTracks.frame(args: [2], at: 48, actorIsPlayer: true))
        #expect(final.actorOffset.x == 0 && final.actorZ == -512)
        #expect(final.stage == 3 && final.completed)
        #expect(HGSSMoveSnatchTracks.frame(args: [2], at: 31, actorIsPlayer: true)?.actorOffset.x == -290)
        #expect(HGSSMoveSnatchTracks.frame(args: [2], at: 48, actorIsPlayer: false)?.actorOffset.x == -2)
    }
    @Test func sameActorTargetKeepsItsCurrentRow() {
        #expect(HGSSMoveSnatchTracks.frame(args: [2], at: 20, actorIsPlayer: true, targetIsActor: true)?.actorOffset.y == 0)
    }
    @Test func currentInitialXIsCapturedButFinalSourceReferenceRemainsCanonical() throws {
        let first = try #require(HGSSMoveSnatchTracks.frame(args: [2], at: 0, actorIsPlayer: true, actorPoint: .init(x: 160, y: 220)))
        #expect(first.actorOffset.x == 34)
    }
    @Test func unsupportedMasksAndOutsideLifetimeAreExplicitlyAbsent() {
        #expect(HGSSMoveSnatchTracks.frame(args: [8], at: 0, actorIsPlayer: true) == nil)
        #expect(HGSSMoveSnatchTracks.frame(args: [2], at: -1, actorIsPlayer: true) == nil)
        #expect(HGSSMoveSnatchTracks.frame(args: [2], at: 49, actorIsPlayer: true) == nil)
    }
    @Test func internalPushAndPopUseTargetSpeciesInActorFacingAtPhaseBoundaries() {
        let events = HGSSMoveSnatchTracks.pictureEvents(startFrame: 10, args: [2], targetIsActor: false)
        #expect(events.map(\.frame) == [25, 41])
        let initial = HGSSMovePictureTracks.frame(events: events, at: 24, actorIsPlayer: true)
        let replaced = HGSSMovePictureTracks.frame(events: events, at: 25, actorIsPlayer: true)
        let restored = HGSSMovePictureTracks.frame(events: events, at: 41, actorIsPlayer: true)
        #expect(initial.actor == .init(source: .actor, back: true))
        #expect(replaced.actor == .init(source: .target, back: true))
        #expect(restored.actor == initial.actor && restored.diagnostics.isEmpty)
        let enemy = HGSSMovePictureTracks.frame(events: events, at: 25, actorIsPlayer: false)
        #expect(enemy.actor == .init(source: .target, back: false))
    }
    @Test func sameActorTargetAndUnsupportedSelectorDoNotPushPictureState() {
        #expect(HGSSMoveSnatchTracks.pictureEvents(startFrame: 0, args: [2], targetIsActor: true).isEmpty)
        #expect(HGSSMoveSnatchTracks.pictureEvents(startFrame: 0, args: [8], targetIsActor: false).isEmpty)
    }

}
