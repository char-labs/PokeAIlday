import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveLungeTracksTests {
    @Test func actor47ShakesThenMovesWaitsAndRestores() throws {
        func pose(_ age: Int) throws -> CGPoint { try #require(HGSSMoveLungeTracks.frame(taskID: 47, at: age, attackerIsPlayer: true)).offset }
        #expect(try pose(1) == CGPoint(x: 8, y: 0))
        #expect(try pose(3) == CGPoint(x: -8, y: 0))
        #expect(try pose(17) == .zero)
        #expect(try pose(18) == CGPoint(x: 20, y: -4))
        #expect(try pose(21) == CGPoint(x: 80, y: -14))
        #expect(try pose(31) == CGPoint(x: 80, y: -14))
        #expect(try pose(35) == .zero)
        #expect(HGSSMoveLungeTracks.duration(taskID: 47) == 38)
    }
    @Test func target48MovesShakesAndRestoresOnBothSides() throws {
        let enemy = try #require(HGSSMoveLungeTracks.frame(taskID: 48, at: 4, attackerIsPlayer: true))
        let player = try #require(HGSSMoveLungeTracks.frame(taskID: 48, at: 4, attackerIsPlayer: false))
        #expect(!enemy.actor && enemy.offset == CGPoint(x: 80, y: -32))
        #expect(player.offset == CGPoint(x: -80, y: 32))
        #expect(HGSSMoveLungeTracks.frame(taskID: 48, at: 26, attackerIsPlayer: true)?.offset == .zero)
        #expect(HGSSMoveLungeTracks.frame(taskID: 48, at: 29, attackerIsPlayer: true) == nil)
    }
}
