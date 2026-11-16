import Foundation
import Testing
@testable import PetDomain

struct PokemonNicknameTests {
    private func localGame() -> TrainerGame {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        return game
    }

    /// A local game whose wild opponent is guaranteed to be caught (1 HP, asleep).
    private func guaranteedCaptureGame() throws -> TrainerGame {
        let game = localGame()
        var foe = GamePokemon(species: "Rattata", level: 5)
        var random = LocalBattleRandom(state: 1)
        foe.refreshLocalStats(random: &random)
        foe.hp = 1
        foe.status = .sleep
        var battle = BattleState(wild: foe, log: "")
        battle.localRandomState = 1
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func nicknamesAreTrimmedCutToTenAndClearedByBlankOrSpeciesNames() {
        #expect(PokemonNickname.normalized("  뚜벅이  ", species: "Bulbasaur") == "뚜벅이")
        #expect(PokemonNickname.normalized("ABCDEFGHIJKLM", species: "Bulbasaur") == "ABCDEFGHIJ")
        #expect(PokemonNickname.normalized("   ", species: "Bulbasaur") == nil)
        #expect(PokemonNickname.normalized("이상해씨", species: "Bulbasaur") == nil)
        #expect(PokemonNickname.normalized("BULBASAUR", species: "Bulbasaur") == nil)
    }

    @Test func displayNameUsesTheNicknameAndFallsBackToTheSpecies() {
        var pokemon = GamePokemon(species: "Bulbasaur")
        #expect(PokemonDisplayName.name(of: pokemon, language: .korean) == "이상해씨")
        pokemon.nickname = "풀돌이"
        #expect(PokemonDisplayName.name(of: pokemon, language: .korean) == "풀돌이")
        #expect(PokemonDisplayName.name(of: pokemon, language: .english) == "풀돌이")
    }

    @Test func renameReachesPartyAndBoxPokemonAndBlankRestoresTheSpeciesName() throws {
        var game = localGame()
        let lead = try #require(game.active).id
        #expect(game.renamePokemon(lead, to: "풀돌이") == nil)
        #expect(game.active?.nickname == "풀돌이")
        #expect(game.renamePokemon(lead, to: "") == nil)
        #expect(game.active?.nickname == nil)

        var other = GamePokemon(species: "Pidgey")
        other.nickname = nil
        _ = game.storeCaptured(other)
        #expect(game.renamePokemon(other.id, to: "구구짱") == nil)
        #expect(game.storage.boxes.flatMap(\.slots).compactMap { $0 }.first { $0.id == other.id }?.nickname == "구구짱")
        #expect(game.renamePokemon(UUID(), to: "없음") == .invalid)
    }

    @Test func aCatchAsksForANicknameOnceAndRenamingOrDecliningAnswersIt() throws {
        var game = try guaranteedCaptureGame()
        var pages: [LocalBattleStep] = []
        game.performLocalCommand("capture", item: InventoryItem.pokeBall.rawValue) { pages.append($0) }
        let caught = try #require(game.pokemon.last)
        #expect(game.battle == nil && caught.name == "Rattata")
        #expect(game.nicknameOfferID == caught.id)

        var declined = game
        declined.dismissNicknameOffer()
        #expect(declined.nicknameOfferID == nil && declined.pokemon.last?.nickname == nil)

        #expect(game.renamePokemon(caught.id, to: "꼬렛짱") == nil)
        #expect(game.nicknameOfferID == nil && game.pokemon.last?.nickname == "꼬렛짱")
    }

    @Test func nicknamesAndThePendingQuestionSurviveASaveAndOldSavesLoadWithoutThem() throws {
        var game = localGame()
        let lead = try #require(game.active).id
        let legacy = try JSONEncoder().encode(game)
        let legacyObject = try #require(JSONSerialization.jsonObject(with: legacy) as? [String: Any])
        let legacyPet = try #require((legacyObject["pokemon"] as? [[String: Any]])?.first)
        #expect(legacyPet["nickname"] == nil && legacyObject["nicknameOfferID"] == nil)

        game.renamePokemon(lead, to: "풀돌이")
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.active?.nickname == "풀돌이")
        #expect(try JSONDecoder().decode(TrainerGame.self, from: legacy).active?.nickname == nil)
    }
}
