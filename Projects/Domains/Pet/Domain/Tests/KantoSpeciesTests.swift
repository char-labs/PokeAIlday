import Testing
@testable import PetDomain

struct KantoSpeciesTests {
    @Test func containsEveryGenOneDexNumberExactlyOnce() {
        let dexNumbers = KantoSpecies.catalog.map(\.dexNumber)

        #expect(dexNumbers.count == 151)
        #expect(Set(dexNumbers) == Set(1...151))
    }

    @Test func definesCharmeleonEvolutionAtLevelThirtySix() {
        let charmeleon = KantoSpecies.species(dexNumber: 5)

        #expect(charmeleon?.name == "Charmeleon")
        #expect(charmeleon?.evolution == .init(targetDexNumber: 6, minimumLevel: 36))
    }
}
