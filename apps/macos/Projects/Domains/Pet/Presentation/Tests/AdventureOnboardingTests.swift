import Foundation
import Testing
@testable import PetPresentation

struct AdventureOnboardingTests {
    @Test func restoreAndExistingStateBlockNewStarter() {
        #expect(AdventureOnboardingPolicy.canStart(hasPokemon: false, busy: false, conflict: false, requiresReview: false))
        for blocked in 0..<4 {
            #expect(!AdventureOnboardingPolicy.canStart(hasPokemon: blocked == 0, busy: blocked == 1, conflict: blocked == 2, requiresReview: blocked == 3))
        }
    }

    @Test func guideNeverTransfersToRestoredOrDifferentPokemon() {
        let chosen = UUID(), restored = UUID()
        #expect(AdventureOnboardingPolicy.guideID(storedID: chosen.uuidString, ownedIDs: [chosen]) == chosen)
        #expect(AdventureOnboardingPolicy.guideID(storedID: chosen.uuidString, ownedIDs: [restored]) == nil)
        #expect(AdventureOnboardingPolicy.guideID(storedID: nil, ownedIDs: [chosen]) == nil)
        #expect(AdventureOnboardingPolicy.guideID(storedID: "invalid", ownedIDs: [chosen]) == nil)
    }

    @Test func confirmationFocusNavigatesWithoutChangingPokemonAndCancelNeverCreatesOne() {
        var selection = StarterSelectionState(johto: false)
        selection.move(to: 2)
        selection.preview(at: 1)
        selection.moveConfirmation(to: 1)
        #expect(selection.confirmationIndex == 1 && selection.index == 2)
        selection.back()
        #expect(selection.confirm(at: 10) == nil)
        selection.preview(at: 10)
        #expect(selection.confirmationIndex == 0)
        selection.moveConfirmation(to: -1)
        #expect(selection.confirmationIndex == 0)
        #expect(selection.confirm(at: 11) == "Squirtle")
        #expect(selection.confirm(at: 12) == nil)
    }
}
