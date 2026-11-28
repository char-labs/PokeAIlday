import Foundation
import Testing
@testable import PetDomain

/// The save 0.2.8 writes must keep opening exactly as written (spec 2026-11-23-offline-save-and-trade-protection).
struct LocalSaveCompatibilityTests {
    private func expectBaseline(_ game: TrainerGame) {
        #expect(game.pokemon.map(\.name) == ["Charmander", "Squirtle", "Abra"] && game.trainer?.name == "골드")
        let squirtle = game.pokemon[1]
        #expect(squirtle.nickname == "꼬북" && squirtle.progression.profile.level == 30)
        #expect(squirtle.moves.map(\.moveId) == [58, 182, 352, 401])
        #expect(squirtle.moves.map(\.pp) == [10, 0, 20, 10] && squirtle.moves.map(\.maxPP) == [10, 14, 20, 10] && squirtle.moves[1].ppUps == 2)
        #expect(game.pokemon[2].learning?.pending.map(\.moveId) == [100])
        #expect(game.storage.boxes[0].slots[2]?.name == "Pidgey" && game.storage.boxes[3].slots[29]?.name == "Haunter")
        #expect(game.battle?.wild.name == "Rattata")
    }

    @Test func theBaselineSaveOpensAsWrittenInBothEarlierFormats() throws {
        let store = LocalGameSaveStore(url: URL(fileURLWithPath: "/dev/null"), cipher: .development)
        expectBaseline(try store.decode(LocalSaveCompatibilityFixtures.sealedV1).game)
        expectBaseline(try store.decode(LocalSaveCompatibilityFixtures.plaintext).game)
        let sealed = try store.decode(LocalSaveCompatibilityFixtures.sealedV1), plain = try store.decode(LocalSaveCompatibilityFixtures.plaintext)
        #expect(sealed == plain)
    }

    /// Evidence for a later load-time check: everything the baseline owns already satisfies the trade rules.
    @Test func everyPokemonInTheBaselineSatisfiesTheTradeRules() throws {
        let game = try LocalGameSaveStore(url: URL(fileURLWithPath: "/dev/null"), cipher: .development).decode(LocalSaveCompatibilityFixtures.sealedV1).game
        for pet in game.pokemon + game.storage.allPokemon {
            #expect(PokemonLegality.verified(pet) == pet, "\(pet.name)")
        }
    }

    @Test func aSaveWithoutLinkBattleFieldsOpensUnchanged() throws {
        let game = try LocalGameSaveStore(url: URL(fileURLWithPath: "/dev/null"), cipher: .development).decode(LocalSaveCompatibilityFixtures.plaintext).game
        #expect(game.linkBattleRecords.isEmpty && game.unconfirmedLinkBattles.isEmpty && game.recentLinkBattleIDs.isEmpty)
        let json = try #require(String(data: JSONEncoder().encode(game), encoding: .utf8))
        for key in ["linkBattleRecords", "unconfirmedLinkBattles", "recentLinkBattleIDs"] { #expect(!json.contains(key)) }
    }
}
