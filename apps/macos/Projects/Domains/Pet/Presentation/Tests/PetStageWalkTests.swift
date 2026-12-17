import Foundation
import Testing
@testable import PetPresentation

struct PetStageWalkTests {
    /// The unpinned stage pet walks right from the middle, turns at each end of the range and never leaves it.
    @Test func theStagePetWalksBackAndForthInsideTheRange() {
        let range: CGFloat = 100, speed: CGFloat = 50 // 2 s a leg
        let start = PetStageWalk.position(at: 0, range: range, speed: speed)
        #expect(start.x == 0 && start.right == true)
        #expect(PetStageWalk.position(at: 1, range: range, speed: speed).x == 50) // the right end
        let back = PetStageWalk.position(at: 1.5, range: range, speed: speed)
        #expect(back.x == 25 && back.right == false)
        #expect(PetStageWalk.position(at: 3, range: range, speed: speed).x == -50) // the left end
        for t in stride(from: 0.0, through: 20, by: 0.37) {
            #expect(abs(PetStageWalk.position(at: t, range: range, speed: speed).x) <= 50)
        }
        #expect(PetStageWalk.position(at: 3, range: 0, speed: speed).right == nil)
    }

    /// A hop lifts the pet only after the crouch, peaks at the desktop's 28 pt and lands at the end of the air time.
    @Test func aHopRisesAfterTheCrouchAndLands() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let jump = PetJump(start: start, crouch: 0.08, air: 0.4)
        #expect(PetStageWalk.lift(jump, at: start + 0.05) == 0)
        #expect(abs(PetStageWalk.lift(jump, at: start + 0.28) - 28) < 0.01)
        #expect(PetStageWalk.lift(jump, at: start + 0.5) == 0)
        #expect(PetStageWalk.lift(nil, at: start) == 0)
    }
}
