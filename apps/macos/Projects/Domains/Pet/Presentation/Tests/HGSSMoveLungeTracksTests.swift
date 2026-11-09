import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveLungeTracksTests {
    @Test func actor47ShakesThenMovesWaitsAndRestores() throws {
        func pose(_ age: Int) throws -> CGPoint { try #require(HGSSMoveLungeTracks.frame(taskID: 47, at: age, attackerIsPlayer: true)).offset }
        #expect(try pose(1) == .zero)
        #expect(try pose(2) == CGPoint(x: 8, y: 0))
        #expect(try pose(4) == CGPoint(x: -8, y: 0))
        #expect(try pose(18) == .zero)
        #expect(try pose(19) == CGPoint(x: 20, y: -4))
        #expect(try pose(22) == CGPoint(x: 80, y: -14))
        #expect(try pose(32) == CGPoint(x: 80, y: -14))
        #expect(try pose(36) == .zero)
        #expect(HGSSMoveLungeTracks.duration(taskID: 47) == 38)
    }
    @Test func target48MovesShakesAndRestoresOnBothSides() throws {
        let enemy = try #require(HGSSMoveLungeTracks.frame(taskID: 48, at: 5, attackerIsPlayer: true))
        let player = try #require(HGSSMoveLungeTracks.frame(taskID: 48, at: 5, attackerIsPlayer: false))
        #expect(!enemy.actor && enemy.offset == CGPoint(x: 80, y: -32))
        #expect(player.offset == CGPoint(x: -80, y: 32))
        #expect(HGSSMoveLungeTracks.frame(taskID: 48, at: 1, attackerIsPlayer: true)?.offset == .zero)
        #expect(HGSSMoveLungeTracks.frame(taskID: 48, at: 7, attackerIsPlayer: true)?.offset.x == 88)
        #expect(HGSSMoveLungeTracks.frame(taskID: 48, at: 8, attackerIsPlayer: true)?.offset.x == 88)
        #expect(HGSSMoveLungeTracks.frame(taskID: 48, at: 9, attackerIsPlayer: true)?.offset.x == 80)
        #expect(HGSSMoveLungeTracks.frame(taskID: 48, at: 10, attackerIsPlayer: true)?.offset.x == 80)
        #expect(HGSSMoveLungeTracks.frame(taskID: 48, at: 27, attackerIsPlayer: true)?.offset == .zero)
        #expect(HGSSMoveLungeTracks.frame(taskID: 48, at: 29, attackerIsPlayer: true) == nil)
    }
}
