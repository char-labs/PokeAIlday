import Testing
@testable import PetDomain

struct WeatherMoveCatalogTests {
    @Test func weatherSupportUsesExistingHGSSLevelUpDefinitions() throws {
        let catalog = LocalMoveCatalog.data
        #expect(catalog.moves.count == 373)
        #expect(catalog.species.reduce(0) { $0 + $1.learnset.count } == 2008)
        for id in [201, 240, 241, 258] {
            let move = try #require(catalog.moves.first { $0.moveId == id })
            #expect(move.supported == true)
            #expect(move.damageClass == "status")
            #expect(move.power == 0)
            #expect(catalog.species.contains { $0.learnset.contains { $0.moveId == id } })
        }
    }
}
