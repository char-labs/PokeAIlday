import Testing
@testable import PetPresentation

struct PetDragTrackerTests {
    @Test func reportsOnlyTheChangeSinceLastTranslation() {
        var tracker = PetDragTracker()

        #expect(tracker.delta(for: .init(width: 12, height: -8)) == .init(width: 12, height: -8))
        #expect(tracker.delta(for: .init(width: 19, height: -3)) == .init(width: 7, height: 5))
    }

    @Test func resetStartsTheNextDragFromZero() {
        var tracker = PetDragTracker()
        _ = tracker.delta(for: .init(width: 12, height: -8))

        tracker.reset()

        #expect(tracker.delta(for: .init(width: -4, height: 6)) == .init(width: -4, height: 6))
    }
}
