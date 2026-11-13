import Foundation
import Testing
@testable import PetDomain

/// English mode renders HGSS names and never falls back to Korean during play.
struct EnglishBattleTextTests {
    @Test func wildIntroductionPurchaseAndGymUseEnglishHGSSText() throws {
        try L10n.with(.english) {
            var game = try Self.game(with: [GamePokemon(species: "Bulbasaur", level: 10)],
                                     encounter: GamePokemon(species: "Pidgey", level: 5))
            game.performLocalCommand("startBattle", seed: 1)
            #expect(game.message == "A wild PIDGEY appeared!")

            var shopper = TrainerGame()
            shopper.chooseStarter("Bulbasaur")
            shopper.performLocalCommand("purchase", item: InventoryItem.ether.rawValue)
            #expect(shopper.message == "You bought the Ether.")

            var challenger = TrainerGame()
            challenger.chooseStarter("Bulbasaur")
            challenger.performLocalCommand("startGym", item: GymBadge.boulder.rawValue, seed: 1)
            #expect(challenger.message == "The battle with Brock begins!")
        }
    }

    @Test func foePrefixOpensSentencesWithACapital() {
        L10n.with(.english) {
            let wild = LocalStatusEffect.name(GamePokemon(species: "Pidgey"), isPlayer: false, wild: true)
            #expect(LocalStatusEffect.inflicted("sleep", name: wild) == "The wild PIDGEY\nfell asleep!")
            #expect(LocalStatusEffect.unaffected(wild) == "It doesn’t affect\nthe wild PIDGEY...")
        }
    }

    @Test(arguments: Array(stride(from: 1, through: 151, by: 5)))
    func wholeWildBattlesProduceNoHangul(dexNumber: Int) throws {
        try L10n.with(.english) {
            let species = try #require(KantoSpecies.species(dexNumber: dexNumber)).name
            let opponent = try #require(KantoSpecies.species(dexNumber: 152 - dexNumber)).name
            var game = try Self.game(with: [GamePokemon(species: species, level: 40)],
                                     encounter: GamePokemon(species: opponent, level: 40))
            var texts: [String] = []
            game.performLocalCommand("startBattle", seed: UInt64(dexNumber)) { texts.append($0.message) }
            for turn in 0..<30 where game.battle != nil {
                game.performLocalCommand("strike", item: String(turn % max(1, game.active?.moves.count ?? 1)),
                                         seed: UInt64(dexNumber * 100 + turn)) { texts.append($0.message) }
                texts.append(game.message ?? "")
                texts.append(game.battle?.log ?? "")
            }
            let hangul = texts.filter { $0.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) } }
            #expect(hangul.isEmpty, "\(species) vs \(opponent): \(hangul.prefix(5))")
        }
    }

    private static func game(with roster: [GamePokemon], encounter: GamePokemon) throws -> TrainerGame {
        var base = TrainerGame()
        base.chooseLocalStarter("Bulbasaur", seed: 1)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(roster))
        json["activeID"] = roster[0].id.uuidString
        json["pendingEncounter"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WildEncounter(pokemon: encounter, createdAt: Date())))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }
}
