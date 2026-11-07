import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveMuddyWaterTracksTests {
    private let args = [49, 0, 256, -6, 6, 1, 16, 45]
    @Test func muddyWater330UsesOriginalPaletteAndDistinctBlendClock() throws {
        let player = try #require(HGSSMoveMuddyWaterTracks.sample(taskID: 45, args: args, at: 0, attackerIsPlayer: true))
        #expect(player.imageName == "native-muddy-water-0")
        #expect(player.scrollDS == CGPoint(x: -6, y: 346))
        #expect(player.alphaA == 2 && player.alphaB == 14)
        #expect(HGSSMoveMuddyWaterTracks.sample(taskID: 45, args: args, at: 8, attackerIsPlayer: true)?.alphaA == 16)
        #expect(HGSSMoveMuddyWaterTracks.duration(taskID: 45, args: args, attackerIsPlayer: true) == 40)
        #expect(HGSSMoveMuddyWaterTracks.duration(taskID: 45, args: args, attackerIsPlayer: false) == 23)
        let end = try #require(HGSSMoveMuddyWaterTracks.sample(taskID: 45, args: args, at: 39, attackerIsPlayer: true))
        #expect(end.completed && !end.backgroundVisible && end.alphaA == 0 && end.alphaB == 31)
    }
    @Test func contestMirrorsHorizontalVelocityWithoutEnemyVerticalInversion() {
        #expect(HGSSMoveMuddyWaterTracks.sample(taskID: 45, args: args, at: 0, attackerIsPlayer: false, contest: true)?.scrollDS == CGPoint(x: 6, y: 346))
    }
}
