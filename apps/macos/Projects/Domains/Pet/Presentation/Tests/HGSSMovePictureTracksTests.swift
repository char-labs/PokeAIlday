import Testing
@testable import PetPresentation

struct HGSSMovePictureTracksTests {
    @Test func transformKeepsActorFacingAndRestoresItsPicture() {
        let events = [HGSSMovePictureTracks.Event(frame: 4, opcode: 68, arguments: [0]), .init(frame: 8, opcode: 69, arguments: [0])]
        #expect(HGSSMovePictureTracks.frame(events: events, at: 4, actorIsPlayer: true).actor == .init(source: .target, back: true))
        #expect(HGSSMovePictureTracks.frame(events: events, at: 8, actorIsPlayer: true).actor == .init(source: .actor, back: true))
    }
    @Test func substituteAndAlternateFacingDoNotChangeDomainIdentity() {
        let events = [HGSSMovePictureTracks.Event(frame: 0, opcode: 68, arguments: [2]), .init(frame: 2, opcode: 68, arguments: [3]), .init(frame: 4, opcode: 69, arguments: [3])]
        #expect(HGSSMovePictureTracks.frame(events: events, at: 0, actorIsPlayer: false).actor == .init(source: .substitute, back: false))
        #expect(HGSSMovePictureTracks.frame(events: events, at: 2, actorIsPlayer: false).actor == .init(source: .actor, back: true))
        #expect(HGSSMovePictureTracks.frame(events: events, at: 4, actorIsPlayer: false).actor.source == .substitute)
    }
    @Test func backgroundCopyTracksPositionOnlyUntilStoppedAndClearsSeparately() {
        let events = [HGSSMovePictureTracks.Event(frame: 2, opcode: 31, arguments: [0, 1]), .init(frame: 5, opcode: 61, arguments: [4]), .init(frame: 9, opcode: 32, arguments: [0])]
        let frozen = HGSSMovePictureTracks.frame(events: events, at: 8, actorIsPlayer: true).copy
        #expect(frozen?.snapshotFrame == 2 && frozen?.positionFrame == 5 && frozen?.follows == false)
        #expect(HGSSMovePictureTracks.frame(events: events, at: 9, actorIsPlayer: true).copy == nil)
    }
}
