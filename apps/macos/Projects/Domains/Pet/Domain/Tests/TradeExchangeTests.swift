import Foundation
import Testing
@testable import PetDomain

struct TradeExchangeTests {
    /// A session step's line; evaluated outside `#require`, which cannot hold a mutating call.
    private func sent(_ message: TradeMessage?) throws -> TradeMessage { try #require(message) }

    private func adventure(_ name: String, starter: String, seed: UInt64) -> TrainerGame {
        var game = TrainerGame()
        game.setTrainer(name: name, appearance: .male)
        game.chooseLocalStarter(starter, seed: seed)
        return game
    }

    @Test func tradeSwapsTheSlotRegistersTheSpeciesAndKeepsEverythingElse() throws {
        var gold = adventure("Gold", starter: "Squirtle", seed: 1)
        var lyra = adventure("Lyra", starter: "Charmander", seed: 2)
        let goldID = try #require(gold.activeID), lyraID = try #require(lyra.activeID)
        let squirtle = try #require(gold.pokemonForTrade(goldID))
        let charmander = try #require(lyra.pokemonForTrade(lyraID))
        let money = gold.money, inventory = gold.inventory
        #expect(gold.trade(giving: squirtle.id, receiving: charmander) == nil)
        #expect(lyra.trade(giving: charmander.id, receiving: squirtle) == nil)
        #expect(gold.pokemon == [charmander] && lyra.pokemon == [squirtle])
        #expect(gold.activeID == charmander.id)
        #expect(gold.caughtSpecies == [7, 4] && gold.registeredSpeciesCount == 2)
        #expect(gold.money == money && gold.inventory == inventory)
        #expect(LocalGameSaveStore.isLegal(gold) && LocalGameSaveStore.isLegal(lyra))
    }

    @Test func tradeEvolutionSpeciesArriveWaitingToEvolveAndOthersDoNot() throws {
        for (source, target) in [("Kadabra", "Alakazam"), ("Machoke", "Machamp"), ("Graveler", "Golem"), ("Haunter", "Gengar")] {
            var gold = adventure("Gold", starter: "Squirtle", seed: 1)
            let mine = try #require(gold.activeID)
            let traded = GamePokemon(species: source, level: 30)
            #expect(gold.trade(giving: mine, receiving: traded) == nil)
            #expect(gold.pokemon[0].progression.pendingEvolution
                == PendingEvolution(sourceSpeciesName: source, targetSpeciesName: target, level: 30))
            #expect(gold.pendingEvolutionPokemonID == traded.id)
            gold.acceptEvolution(of: traded.id)
            #expect(gold.pokemon[0].name == target && gold.pokemon[0].id == traded.id)
            #expect(gold.pokemon[0].progression.profile.level == 30)
            #expect(LocalGameSaveStore.isLegal(gold))
        }
        var gold = adventure("Gold", starter: "Squirtle", seed: 1)
        let starter = try #require(gold.activeID)
        #expect(gold.trade(giving: starter, receiving: GamePokemon(species: "Abra", level: 30)) == nil)
        #expect(gold.pendingEvolutionPokemonID == nil)
    }

    /// An evolution queued in the other save is not trusted: only this save's rules decide what a traded Pokémon becomes.
    @Test func anEvolutionQueuedByTheOtherSaveIsDropped() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(GamePokemon(species: "Pidgey", level: 30))) as? [String: Any])
        var progression = try #require(json["progression"] as? [String: Any])
        progression["pendingEvolution"] = ["sourceSpeciesName": "Pidgey", "targetSpeciesName": "Mewtwo", "level": 30]
        json["progression"] = progression
        let forged = try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(forged.progression.pendingEvolution?.targetSpeciesName == "Mewtwo")
        var gold = adventure("Gold", starter: "Squirtle", seed: 1)
        let starter = try #require(gold.activeID)
        #expect(gold.trade(giving: starter, receiving: forged) == nil)
        #expect(gold.pokemon[0].progression.pendingEvolution == nil)
    }

    @Test func tradeIsRefusedWithoutACardWhileBusyOrWhenNoFighterWouldRemain() throws {
        var noCard = TrainerGame(); noCard.chooseLocalStarter("Squirtle", seed: 1)
        #expect(noCard.tradeBlock == .noTrainerCard)
        var battling = try JSONDecoder().decode(TrainerGame.self, from: Data(SaveFixture.wildBattle.json.utf8))
        battling.setTrainer(name: "Gold", appearance: .male)
        #expect(battling.tradeBlock == .busy)

        var gold = adventure("Gold", starter: "Squirtle", seed: 1)
        let mine = try #require(gold.activeID)
        #expect(gold.tradeRejection(giving: UUID()) == .notInParty)
        var fainted = GamePokemon(species: "Pidgey", level: 5); fainted.hp = 0
        #expect(gold.tradeRejection(giving: mine, receiving: fainted) == .lastHealthy)
        #expect(gold.tradeRejection(giving: mine) == nil)
        let before = gold
        #expect(gold.trade(giving: mine, receiving: fainted) == .lastHealthy)
        #expect(gold == before)
    }

    /// The other Mac is not trusted: only Pokémon a save file could hold are accepted.
    @Test func receivedPokemonMustBeLegalAndNotAlreadyOwned() throws {
        let gold = adventure("Gold", starter: "Squirtle", seed: 1)
        let mine = try #require(gold.activeID)
        var tooMuchHP = GamePokemon(species: "Pidgey", level: 5)
        tooMuchHP.hp = tooMuchHP.maxHP + 1
        #expect(gold.tradeRejection(giving: mine, receiving: tooMuchHP) == .illegalPokemon)
        var midBattle = GamePokemon(species: "Pidgey", level: 5)
        midBattle.battleSubstitute = true
        #expect(gold.tradeRejection(giving: mine, receiving: midBattle) == .illegalPokemon)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(GamePokemon(species: "Pidgey", level: 5))) as? [String: Any])
        var progression = try #require(json["progression"] as? [String: Any])
        progression["profile"] = ["speciesName": "Pidgey", "level": 100, "experience": 500]
        json["progression"] = progression
        let overLevel = try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(gold.tradeRejection(giving: mine, receiving: overLevel) == .illegalPokemon)
        let owned = try #require(gold.active)
        #expect(gold.tradeRejection(giving: mine, receiving: owned) == .alreadyOwned)
    }

    @Test func bothSidesMustConfirmTheSamePairAndAChangedOfferClearsTheConfirmations() throws {
        let gold = adventure("Gold", starter: "Squirtle", seed: 1), lyra = adventure("Lyra", starter: "Charmander", seed: 2)
        let goldCard = try #require(gold.tradeTrainer), lyraCard = try #require(lyra.tradeTrainer)
        var asker = TradeSession(requesting: lyraCard), answerer = TradeSession(incomingFrom: goldCard)
        let squirtle = try #require(gold.active), charmander = try #require(lyra.active)
        #expect(asker.offer(squirtle) == nil)
        asker.receive(try sent(answerer.accept(as: lyraCard)))
        #expect(asker.phase == .choosing && answerer.phase == .choosing)

        answerer.receive(try sent(asker.offer(squirtle)))
        #expect(!asker.canConfirm)
        asker.receive(try sent(answerer.offer(charmander)))
        answerer.receive(try sent(asker.confirm()))
        #expect(answerer.theyConfirmed && answerer.phase == .choosing)
        // The asker swaps in another Pokémon: the earlier confirmation no longer counts.
        answerer.receive(try sent(asker.offer(GamePokemon(species: "Pidgey", level: 5))))
        #expect(!answerer.theyConfirmed && !asker.iConfirmed)
        answerer.receive(try sent(asker.confirm()))
        asker.receive(try sent(answerer.confirm()))
        #expect(asker.phase == .settled && answerer.phase == .settled)
        #expect(asker.theirOffer == answerer.myOffer && asker.myOffer == answerer.theirOffer)
        #expect(asker.cancel() == nil)
    }

    @Test func declineCancelAndDisconnectEndTheSessionWithoutSettling() throws {
        let gold = adventure("Gold", starter: "Squirtle", seed: 1), lyra = adventure("Lyra", starter: "Charmander", seed: 2)
        let goldCard = try #require(gold.tradeTrainer), lyraCard = try #require(lyra.tradeTrainer)
        var asker = TradeSession(requesting: lyraCard), answerer = TradeSession(incomingFrom: goldCard)
        asker.receive(try sent(answerer.decline()))
        #expect(asker.phase == .ended(.declined) && answerer.phase == .ended(.declined))

        asker = TradeSession(requesting: lyraCard); answerer = TradeSession(incomingFrom: goldCard)
        asker.receive(try sent(answerer.accept(as: lyraCard)))
        answerer.receive(try sent(asker.cancel()))
        #expect(answerer.phase == .ended(.cancelled))
        asker = TradeSession(requesting: lyraCard)
        asker.disconnect()
        #expect(asker.phase == .ended(.disconnected))
        // A stranger's accept does not open a session that was requested from someone else.
        asker = TradeSession(requesting: lyraCard)
        asker.receive(.accept(goldCard))
        #expect(asker.phase == .requesting)
    }

    @Test func messagesSurviveTheWire() throws {
        let gold = adventure("Gold", starter: "Squirtle", seed: 1)
        let card = try #require(gold.tradeTrainer)
        let squirtle = try #require(gold.active)
        for message in [TradeMessage.request(card), .accept(card), .decline, .offer(squirtle), .confirm, .cancel] {
            #expect(try JSONDecoder().decode(TradeMessage.self, from: JSONEncoder().encode(message)) == message)
        }
    }
}
