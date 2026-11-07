import Testing
@testable import PetDomain

struct LocalMoveSupportTests {
    @Test func everyKantoInitialMovesetUsesRuntimeSupportMetadata() {
        for species in KantoSpecies.catalog {
            for level in [1, 5, 20, 50, 100] {
                let pet = GamePokemon(species: species.name, level: level)
                for move in pet.moves { #expect(move.supported == LocalCombat.executable(move)) }
            }
        }
    }

    @Test func wholePinnedCatalogSynchronizesSupportInBothDirections() {
        for original in LocalMoveCatalog.data.moves {
            var refreshed = original
            refreshed.applyLocalSupport()
            #expect(refreshed.supported == LocalCombat.executable(original))
        }
    }

    @Test func foreignServerMovesAreNeverReconciledAgainstLocalRules() {
        var pet = GamePokemon(species: "Bulbasaur", level: 10)
        pet.serverStats = .init(catalogVersion: "foreign-v1", dexNumber: 1, ivs: [0, 0, 0, 0, 0, 0], nature: "hardy", values: [20, 10, 10, 10, 10, 10], captureRate: 45)
        let before = pet
        pet.reconcileLocalMoves()
        #expect(pet == before)
    }
}
