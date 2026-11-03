import Testing
@testable import PetPresentation

struct PetDragTrackerTests {
    @Test func reportsOnlyTheChangeSinceLastGlobalPointerLocation() {
        var tracker = PetDragTracker()

        #expect(tracker.delta(for: .init(width: 1_240, height: 780)) == .zero)
        #expect(tracker.delta(for: .init(width: 1_247, height: 775)) == .init(width: 7, height: -5))
    }

    @Test func resetUsesTheNextGlobalPointerLocationAsTheNewBaseline() {
        var tracker = PetDragTracker()
        _ = tracker.delta(for: .init(width: 1_240, height: 780))

        tracker.reset()

        #expect(tracker.delta(for: .init(width: 32, height: 48)) == .zero)
        #expect(tracker.delta(for: .init(width: 28, height: 54)) == .init(width: -4, height: 6))
    }
}
