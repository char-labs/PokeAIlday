import Testing
@testable import PetPresentation

struct HGSSMoveTailGlowTracksTests {
    @Test func threeIndependentSourceDurationsAndSecondPassDelay() throws {
        let early = try #require(HGSSMoveTailGlowTracks.frame(at: 3))
        #expect(early.actorOffset.x == 96)
        #expect(early.cloneOffsets[0].x == 48)
        #expect(early.cloneOffsets[1].x == 36)
        let setup = try #require(HGSSMoveTailGlowTracks.frame(at: 10))
        #expect(setup.cloneOffsets.allSatisfy { $0.x == 96 })
        let returning = try #require(HGSSMoveTailGlowTracks.frame(at: 13))
        #expect(returning.actorOffset.x == 0)
        #expect(returning.cloneOffsets[0].x == 48)
        #expect(returning.cloneOffsets[1].x == 64)
        #expect(returning.paletteTone == 196)
        #expect(returning.alphaA == 8 && returning.alphaB == 8)
    }
    @Test func returnUsesSDKDivisionAcrossNineUpdates() throws {
        let last = try #require(HGSSMoveTailGlowTracks.frame(at: 20))
        #expect(last.cloneOffsets[1].x == 0)
        #expect(HGSSMoveTailGlowTracks.frame(at: 22) == nil)
    }
    @Test func rolePlayRetainsFloat32ThresholdAndIndependentPaletteFade() throws {
        let near = try #require(HGSSMoveRolePlayTracks.frame(at: 18, actorIsPlayer: true, actorCenter: .init(x: 128, y: 220), targetActorFacingYOffsetDS: 5))
        let hidden = try #require(HGSSMoveRolePlayTracks.frame(at: 19, actorIsPlayer: true, actorCenter: .init(x: 128, y: 220), targetActorFacingYOffsetDS: 5))
        #expect(near.clone0Visible)
        #expect(near.clone0Scale.height > 0.2)
        #expect(!hidden.clone0Visible)
        #expect(near.clone0Center.x == 64)
        #expect(near.clone0Center.y == 234)
        let end = try #require(HGSSMoveRolePlayTracks.frame(at: 35, actorIsPlayer: false, actorCenter: .init(x: 384, y: 100), targetActorFacingYOffsetDS: 0))
        #expect(end.clone2PaletteAmount == 0)
        #expect(end.clone0Center.x == 448)
        #expect(end.clone0BGPriority == 2)
    }
}
