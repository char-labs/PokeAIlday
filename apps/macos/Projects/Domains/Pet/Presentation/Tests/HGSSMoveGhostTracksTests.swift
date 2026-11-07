import Foundation
import Testing
@testable import PetPresentation

struct HGSSMoveGhostTracksTests {
    @Test func doubleTeamUsesFourCopiesAndFadesWithoutHidingActor() throws {
        let opening = try #require(HGSSMoveGhostTracks.frame(taskID: 7, at: 2))
        #expect(opening.ghosts.count == 4)
        #expect(opening.ghosts.allSatisfy { $0.blendAlphaA == 8 && $0.blendAlphaB == 6 })
        #expect(HGSSMoveGhostTracks.frame(taskID: 7, at: 79)?.ghosts.first?.blendAlphaA == 7)
        #expect(HGSSMoveGhostTracks.frame(taskID: 7, at: 79)?.ghosts.first?.blendAlphaB == 7)
        #expect(HGSSMoveGhostTracks.frame(taskID: 7, at: 87)?.ghosts.first?.blendAlphaB == 15)
        #expect(HGSSMoveGhostTracks.frame(taskID: 7, at: 88)?.ghosts.isEmpty == true)
        #expect(!opening.actorHidden)
        #expect(opening.ghosts[0].offset.x == -opening.ghosts[1].offset.x)
        #expect(opening.ghosts[0].paletteTone == 128)
        #expect(HGSSMoveGhostTracks.frame(taskID: 7, at: 87)?.ghosts.allSatisfy { $0.opacity == 0 } == true)
        #expect(HGSSMoveGhostTracks.frame(taskID: 7, at: 89)?.completed == true)
    }
    @Test func minimizeStaggersThreeCopiesThenRestoresActor() throws {
        let shrinking = try #require(HGSSMoveGhostTracks.frame(taskID: 22, at: 8))
        #expect(shrinking.actorHidden)
        #expect(shrinking.ghosts.count == 3)
        #expect(shrinking.ghosts.allSatisfy { $0.blendAlphaA == 12 && $0.blendAlphaB == 6 })
        #expect(HGSSMoveGhostTracks.frame(taskID: 22, at: 63)?.ghosts.allSatisfy { $0.blendAlphaA == nil && $0.blendAlphaB == nil } == true)
        #expect(shrinking.ghosts[0].scale.width < shrinking.ghosts[2].scale.width)
        let restored = try #require(HGSSMoveGhostTracks.frame(taskID: 22, at: 70))
        #expect(!restored.actorHidden && restored.ghosts.isEmpty)
    }
}
