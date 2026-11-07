import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveBatonPassTracksTests {
    @Test func sourceExitUsesAsymmetricOffscreenBounds() throws {
        let player = try #require(HGSSMoveBatonPassTracks.frame(args: [0, 2, 10], at: 9, selectedIsPlayer: true))
        let opponent = try #require(HGSSMoveBatonPassTracks.frame(args: [0, 8, 10], at: 9, selectedIsPlayer: false))
        #expect(player.offset.x == -288)
        #expect(opponent.offset.x == 286)
        #expect(opponent.selector == 8)
    }
    @Test func sourceEnterStartsOffscreenAndRetainsCompletionPosition() throws {
        let first = try #require(HGSSMoveBatonPassTracks.frame(args: [1, 2, 10], at: 0, selectedIsPlayer: true))
        let lastUpdate = try #require(HGSSMoveBatonPassTracks.frame(args: [1, 2, 10], at: 9, selectedIsPlayer: true))
        let completion = try #require(HGSSMoveBatonPassTracks.frame(args: [1, 2, 10], at: 10, selectedIsPlayer: true))
        #expect(first.offset.x == -260)
        #expect(completion.offset == lastUpdate.offset)
        #expect(HGSSMoveBatonPassTracks.frame(args: [1, 2, 10], at: 12, selectedIsPlayer: true) == nil)
    }
    @Test func sourceWindowSetupAndCleanupAreSeparateCallbacks() throws {
        let setup = try #require(HGSSMoveSuperpowerTracks.frame(at: 0))
        let cleanup = try #require(HGSSMoveSuperpowerTracks.frame(at: 1))
        #expect(setup.windowEnabled)
        #expect(setup.outsidePlanes == 0x1b)
        #expect(setup.insideObjectPlanes == 7)
        #expect(Double(setup.cloneScale.width) == Double(Float(bitPattern: 0x3f99999a)))
        #expect(!cleanup.windowEnabled)
        #expect(cleanup.backgroundPriority == 1)
    }
}
