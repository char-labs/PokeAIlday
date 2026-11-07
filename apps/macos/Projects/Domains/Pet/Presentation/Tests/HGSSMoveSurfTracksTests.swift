import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveSurfTracksTests {
    private let args = [48, 0, 256, -6, 6, 1, 20, 45]
    @Test func surf57UsesNativeBackgroundVariantsAndSignedScroll() throws {
        let player = try #require(HGSSMoveSurfTracks.sample(taskID: 44, args: args, at: 0, attackerIsPlayer: true))
        let opponent = try #require(HGSSMoveSurfTracks.sample(taskID: 44, args: args, at: 0, attackerIsPlayer: false))
        #expect(player.imageName == "native-surf-0" && player.scrollDS == CGPoint(x: -6, y: 346))
        #expect(opponent.imageName == "native-surf-1" && opponent.scrollDS == CGPoint(x: 6, y: -346))
        #expect(player.alphaA == 2 && player.alphaB == 29)
        #expect(HGSSMoveSurfTracks.sample(taskID: 44, args: args, at: 11, attackerIsPlayer: true)?.alphaA == 20)
    }
    @Test func surfCompletionDependsOnOriginalFacingAndFadeState() throws {
        #expect(HGSSMoveSurfTracks.duration(taskID: 44, args: args, attackerIsPlayer: true) == 44)
        #expect(HGSSMoveSurfTracks.duration(taskID: 44, args: args, attackerIsPlayer: false) == 27)
        let end = try #require(HGSSMoveSurfTracks.sample(taskID: 44, args: args, at: 43, attackerIsPlayer: true))
        #expect(end.completed && !end.backgroundVisible && end.alphaA == 0 && end.alphaB == 31)
        #expect(HGSSMoveSurfTracks.sample(taskID: 44, args: args, at: 0, attackerIsPlayer: true, contest: true)?.artworkVariant == 2)
        #expect(HGSSMoveSurfTracks.duration(taskID: 44, args: [48, 0, 0, 0, 0, 0, 20, 45], attackerIsPlayer: true) == nil)
    }
}
