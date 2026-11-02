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

    @Test func definesLevelEvolutionsAcrossTheKantoRoster() {
        #expect(KantoSpecies.species(dexNumber: 1)?.evolution == .init(targetDexNumber: 2, minimumLevel: 16))
        #expect(KantoSpecies.species(dexNumber: 79)?.evolution == .init(targetDexNumber: 80, minimumLevel: 37))
        #expect(KantoSpecies.species(dexNumber: 147)?.evolution == .init(targetDexNumber: 148, minimumLevel: 30))
        #expect(KantoSpecies.species(dexNumber: 25)?.evolution == nil)
    }
}
