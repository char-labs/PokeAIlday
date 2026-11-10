import Foundation
import Testing
@testable import PetPresentation

struct HGSSMoveGhostTracksTests {
    @Test func doubleTeamUsesFourCopiesAndFadesWithoutHidingActor() throws {
        let opening = try #require(HGSSMoveGhostTracks.frame(taskID: 7, at: 2))
        #expect(opening.ghosts.count == 4)
        #expect(opening.ghosts.allSatisfy { $0.blendAlphaA == 8 && $0.blendAlphaB == 6 })
        #expect(HGSSMoveGhostTracks.frame(taskID: 7, at: 0)?.ghosts.isEmpty == true)
        #expect(HGSSMoveGhostTracks.frame(taskID: 7, at: 79)?.ghosts.first?.blendAlphaA == 7)
        #expect(HGSSMoveGhostTracks.frame(taskID: 7, at: 79)?.ghosts.first?.blendAlphaB == 7)
        #expect(HGSSMoveGhostTracks.frame(taskID: 7, at: 86)?.ghosts.first?.blendAlphaB == 14)
        #expect(HGSSMoveGhostTracks.frame(taskID: 7, at: 88)?.ghosts.first?.blendAlphaB == 15)
        #expect(!opening.actorHidden)
        // Measured on the move 104 capture: the darker pair is the fast one on the player's side only.
        #expect(opening.ghosts.map { $0.offset.x } == [-14, 12, -20, 18])
        let foe = try #require(HGSSMoveGhostTracks.frame(taskID: 7, at: 2, actorIsPlayer: false))
        #expect(foe.ghosts.map { $0.offset.x } == [-20, 18, -14, 12])
        #expect(opening.ghosts.map(\.paletteTone) == [196, 196, 128, 128])
        #expect(HGSSMoveGhostTracks.frame(taskID: 7, at: 87)?.ghosts.allSatisfy { $0.opacity == 0 } == true)
        #expect(HGSSMoveGhostTracks.frame(taskID: 7, at: 89)?.completed == true)
    }
    @Test func minimizeStaggersThreeCopiesThenRestoresActor() throws {
        let issued = try #require(HGSSMoveGhostTracks.frame(taskID: 22, at: 0))
        #expect(!issued.actorHidden && issued.ghosts.isEmpty)
        let shrinking = try #require(HGSSMoveGhostTracks.frame(taskID: 22, at: 8))
        #expect(shrinking.actorHidden)
        #expect(shrinking.ghosts.count == 3)
        #expect(shrinking.ghosts.allSatisfy { $0.blendAlphaA == 12 && $0.blendAlphaB == 6 })
        #expect(HGSSMoveGhostTracks.frame(taskID: 22, at: 63)?.ghosts.allSatisfy { $0.blendAlphaA == nil && $0.blendAlphaB == nil } == true)
        // The earliest copy is submitted last so it stays in front.
        #expect(shrinking.ghosts[0].scale.width > shrinking.ghosts[2].scale.width)
        #expect(HGSSMoveGhostTracks.frame(taskID: 22, at: 68)?.ghosts.first?.scale.width != 1)
        #expect(HGSSMoveGhostTracks.frame(taskID: 22, at: 69)?.ghosts.first?.scale.width == 1)
        let restored = try #require(HGSSMoveGhostTracks.frame(taskID: 22, at: 70))
        #expect(!restored.actorHidden && restored.ghosts.isEmpty)
    }
}
