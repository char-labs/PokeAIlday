import Foundation
import Testing
@testable import PetDomain

/// English mode renders HGSS names and never falls back to Korean during play.
struct EnglishBattleTextTests {
    @Test func wildIntroductionPurchaseAndGymUseEnglishHGSSText() throws {
        try L10n.with(.english) {
            var game = try Self.game(with: [GamePokemon(species: "Bulbasaur", level: 10)],
                                     encounter: GamePokemon(species: "Pidgey", level: 5))
            game.performLocalCommand(.startBattle, seed: 1)
            #expect(game.message == "A wild PIDGEY appeared!")

            var shopper = TrainerGame()
            shopper.chooseStarter("Bulbasaur")
            shopper.performLocalCommand(.purchase(.ether, quantity: 1))
            #expect(shopper.message == "You bought the Ether.")

            var challenger = TrainerGame()
            challenger.chooseStarter("Bulbasaur")
            challenger.performLocalCommand(.startGym(.boulder), seed: 1)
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
        let species = try #require(KantoSpecies.species(dexNumber: dexNumber)).name
        let opponent = try #require(KantoSpecies.species(dexNumber: 152 - dexNumber)).name
        var game = try Self.game(with: [GamePokemon(species: species, level: 40)],
                                 encounter: GamePokemon(species: opponent, level: 40))
        var texts: [String] = []
        Self.onMainThreadSizedStack {
            L10n.with(.english) {
                game.performLocalCommand(.startBattle, seed: UInt64(dexNumber)) { texts.append($0.message) }
                for turn in 0..<30 where game.battle != nil {
                    game.performLocalCommand(.strike(slot: turn % max(1, game.active?.moves.count ?? 1)), seed: UInt64(dexNumber * 100 + turn)) { texts.append($0.message) }
                    texts.append(game.message ?? "")
                    texts.append(game.battle?.log ?? "")
                }
            }
        }
        let hangul = texts.filter { $0.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) } }
        #expect(hangul.isEmpty, "\(species) vs \(opponent): \(hangul.prefix(5))")
    }

    /// The app runs battle turns on the main thread (8 MB stack). Unoptimised Debug code gives `LocalCombat.attack` an
    /// ~82 KB frame, so a called move inside the opponent's forecast (Mew vs Bulbasaur, seed 1) overflows the 512 KB
    /// test thread; Release frames on the same path stay under 20 KB.
    private static func onMainThreadSizedStack(_ body: @escaping () -> Void) {
        let done = DispatchSemaphore(value: 0)
        let thread = Thread { body(); done.signal() }
        thread.stackSize = 8 << 20
        thread.start()
        done.wait()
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
