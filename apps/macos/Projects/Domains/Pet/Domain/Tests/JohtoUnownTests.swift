import Foundation
@testable import PetDomain
import Testing

/// Johto stage 6 Task 3 (plan 2026-12-19, spec 2026-12-17-johto-generation decision 15).
struct JohtoUnownTests {
    private func unown(form: String?) -> GamePokemon {
        var pet = GamePokemon(species: "Unown", level: 10), random = LocalBattleRandom(state: 7)
        pet.refreshLocalStats(random: &random)
        pet.unownForm = form
        return pet
    }

    @Test func unownIsAnUncommonFromTheThirdBadge() throws {
        let row = try #require(LocalBattleCatalog.encounters.johtoSpecies.first { $0.dexNumber == UnownForm.dexNumber })
        #expect(row.category == "U" && row.weight == 40 && row.minimumBadges == 3)
        #expect(!LocalBattleCatalog.encounters.species.contains { $0.dexNumber == UnownForm.dexNumber })
    }

    /// Half the draws are forms not caught yet; `!` and `?` come only after A–Z.
    @Test func formsFavourMissingOnesAndHoldPunctuationBack() {
        var game = TrainerGame()
        let seeds = (0..<4_000).map { UInt64($0) &* 0x9E37_79B9_7F4A_7C15 }
        var forms = seeds.map { game.localUnownForm(seed: $0) }
        #expect(Set(forms) == Set(UnownForm.letters))
        game.unownForms = Array(UnownForm.letters.prefix(25)) // all but z
        forms = seeds.map { game.localUnownForm(seed: $0) }
        let z = Double(forms.filter { $0 == "z" }.count) / Double(forms.count)
        #expect(z > 0.45 && z < 0.56, "\(z)") // 1/2 + 1/2 · 1/26
        #expect(!forms.contains("exclamation") && !forms.contains("question"))
        game.unownForms = UnownForm.letters
        forms = seeds.map { game.localUnownForm(seed: $0) }
        #expect(forms.contains("exclamation") && forms.contains("question"))
        game.unownForms = UnownForm.all
        #expect(Set(seeds.map { game.localUnownForm(seed: $0) }) == Set(UnownForm.all))
    }

    @Test func aWildUnownCarriesItsForm() throws {
        var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
        func draw(_ seed: Int) -> GamePokemon? {
            var copy = game
            copy.earnedGymBadges = GymBadge.allCases.prefix(3).map { .init(badge: $0, earnedAt: .distantPast) }
            copy.encounterXP = TrainerGame.localEncounterCredits
            guard copy.createLocalEncounter(now: Date(), seed: UInt64(seed), johto: true),
                  let pokemon = copy.pendingEncounter?.pokemon, pokemon.name == "Unown" else { return nil }
            return pokemon
        }
        let found = (0..<20_000).lazy.compactMap(draw).first
        let wild = try #require(found)
        #expect(wild.unownForm.map(UnownForm.letters.contains) == true)
    }

    @Test func caughtAndTradedFormsAreRecordedOnce() {
        var game = TrainerGame()
        game.recordUnownForm(of: unown(form: "k"))
        game.recordUnownForm(of: unown(form: "k"))
        game.recordUnownForm(of: unown(form: nil))
        game.recordUnownForm(of: GamePokemon(species: "Pikachu", level: 5))
        #expect(game.unownForms == ["k", "a"])
    }

    @Test func formsSurviveSavingAndOldSavesReadEmpty() throws {
        var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
        game.unownForms = ["b", "question"]
        game.pokemon.append(unown(form: "question"))
        let data = try JSONEncoder().encode(game)
        let decoded = try JSONDecoder().decode(TrainerGame.self, from: data)
        #expect(decoded.unownForms == ["b", "question"] && decoded.pokemon.last?.unownForm == "question")
        var json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        json["unownForms"] = nil
        let old = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.unownForms.isEmpty)
    }

    @Test func aWrongFormIsRefused() {
        #expect(LocalGameSaveStore.isLegal(unown(form: "question")))
        #expect(!LocalGameSaveStore.isLegal(unown(form: "zz")))
        var pikachu = GamePokemon(species: "Pikachu", level: 5); pikachu.unownForm = "a"
        #expect(!LocalGameSaveStore.isLegal(pikachu))
        #expect(PokemonLegality.verified(unown(form: "m"))?.unownForm == "m")
        #expect(PokemonLegality.verified(unown(form: "zz")) == nil)
        var game = TrainerGame(); game.chooseLocalStarter("Bulbasaur", seed: 1)
        game.unownForms = ["a", "a"]
        #expect(!LocalGameSaveStore.isLegal(game))
    }
}
