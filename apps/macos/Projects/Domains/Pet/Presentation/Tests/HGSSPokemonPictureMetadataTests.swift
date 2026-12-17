import Foundation
import PetDomain
import Testing
@testable import PetPresentation

private final class PokemonPictureMetadataResources: NSObject {}
struct HGSSPokemonPictureMetadataTests {
    @MainActor @Test func pokemonLookupUsesGenderlessMaleSlotAndUnknownsStayNil() throws {
        let bundle = Bundle(for: PokemonPictureMetadataResources.self)
        let species = try #require(KantoSpecies.species(dexNumber: 151))
        let mew = GamePokemon(species: species.name)
        #expect(HGSSPokemonPictureMetadata.footDistance(pokemon: mew, back: false, bundle: bundle) == 24)
        #expect(HGSSPokemonPictureMetadata.footDistance(pokemon: GamePokemon(species: "missing"), back: false, bundle: bundle) == nil)
    }
    @Test func allKantoAndJohtoRecordsKeepOriginalSignedShadowValues() throws {
        let catalog = try #require(HGSSPokemonPictureMetadata.load(bundle: Bundle(for: PokemonPictureMetadataResources.self)))
        #expect(catalog.records.count == 251)
        let charizard = try #require(catalog.record(speciesID: 6))
        #expect(charizard.shadowHeight == 0 && charizard.shadowXOffset == -3 && charizard.shadowSize == 3)
        let gyarados = try #require(catalog.record(speciesID: 130))
        #expect(gyarados.shadowHeight == -1 && gyarados.shadowXOffset == 14 && gyarados.shadowSize == 3)
        #expect(catalog.record(speciesID: 252) == nil)
    }
    @Test func sourceFAA0AlignmentDiffersFromShadowHeightAndOpaqueFootRow() throws {
        let catalog = try #require(HGSSPokemonPictureMetadata.load(bundle: Bundle(for: PokemonPictureMetadataResources.self)))
        let bulbasaur = try #require(catalog.record(speciesID: 1))
        #expect(bulbasaur.spriteYOffset(back: true, female: false) == 18)
        #expect(bulbasaur.spriteYOffset(back: false, female: false) == 22)
        #expect(bulbasaur.footDistance(back: true, female: false) == 22)
        #expect(bulbasaur.footDistance(back: false, female: false) == 18)
        #expect(bulbasaur.shadowHeight == -1)
    }
    @Test func originalBodyCentersUseRoleBaseAndOnlyFrontShadowHeight() throws {
        let catalog = try #require(HGSSPokemonPictureMetadata.load(bundle: Bundle(for: PokemonPictureMetadataResources.self)))
        let bulbasaur = try #require(catalog.record(speciesID: 1))
        #expect(bulbasaur.bodyCenterDS(back: true, female: false) == CGPoint(x: 64, y: 130))
        #expect(bulbasaur.bodyCenterDS(back: false, female: false) == CGPoint(x: 192, y: 73))
        let charizard = try #require(catalog.record(speciesID: 6))
        #expect(charizard.bodyCenterDS(back: true, female: false) == CGPoint(x: 64, y: 113))
        #expect(charizard.bodyCenterDS(back: false, female: false) == CGPoint(x: 192, y: 50))
    }
    @Test func unavailableGenderMetadataRemainsNil() throws {
        let catalog = try #require(HGSSPokemonPictureMetadata.load(bundle: Bundle(for: PokemonPictureMetadataResources.self)))
        let mew = try #require(catalog.record(speciesID: 151))
        #expect(mew.spriteYOffset(back: false, female: false) == 16)
        #expect(mew.spriteYOffset(back: false, female: true) == nil)
        #expect(mew.footDistance(back: true, female: true) == nil)
    }
}
