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

    /// Two Lv.70 companions put the wild window at Lv.70, where every legendary floor is a candidate.
    private func legendaryLevelParty(_ game: inout TrainerGame) {
        game.pokemon += [GamePokemon(species: "Pidgey", level: 70), GamePokemon(species: "Rattata", level: 70)]
    }

    @Test func uniqueSpeciesCountIncludesBoxesAndAllowsOneForOneSwaps() throws {
        for name in ["Articuno", "Zapdos", "Moltres", "Mewtwo", "Mew"] {
            var game = adventure("Gold", starter: "Squirtle", seed: 1)
            let starter = try #require(game.activeID)
            let mine = GamePokemon(species: name, level: 70), other = GamePokemon(species: name, level: 70)
            game.storage.boxes[17].slots[29] = mine
            #expect(game.tradeRejection(receiving: other) == .alreadyOwned)
            #expect(game.trade(giving: starter, receiving: other) == .alreadyOwned)
            game.storage.boxes[17].slots[29] = nil
            game.pokemon.append(mine)
            #expect(game.trade(giving: starter, receiving: other) == .alreadyOwned)
            #expect(game.trade(giving: mine.id, receiving: other) == nil)
            let record = (id: UUID(), peer: UUID())
            #expect(game.trade(giving: other.id, receiving: GamePokemon(species: "Pidgey", level: 10), record: record) == nil)
            #expect(game.holdsUniqueSpecies(named: name))
            game.settleTrade(record.id)
            #expect(!game.holdsUniqueSpecies(named: name))
        }
    }

    @Test func onlyLocalBallCapturesPermanentlyCloseTheSpeciesSlot() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalGameSaveStore(url: directory.appendingPathComponent("trainer.json"))
        for row in LocalBattleCatalog.uniqueEncounters {
            let species = try #require(KantoSpecies.species(dexNumber: row.dexNumber))
            var owner = adventure("Gold", starter: "Squirtle", seed: 1)
            var recipient = adventure("Lyra", starter: "Bulbasaur", seed: 2)
            for badge in GymBadge.allCases {
                owner.applyGymBattleResult(.init(badge: badge, outcome: .victory))
                recipient.applyGymBattleResult(.init(badge: badge, outcome: .victory))
            }
            owner.defeatedSpecialTrainers = ["green", "red"]
            recipient.defeatedSpecialTrainers = ["green", "red"]
            legendaryLevelParty(&owner); legendaryLevelParty(&recipient)
            let slot = try #require((9970..<10000).first { owner.localUniqueEncounter(for: $0)?.dexNumber == row.dexNumber })
            let wild = GamePokemon(species: species.name, level: 50)
            owner.battle = BattleState(wild: wild, log: "")
            owner.inventory.add(.masterBall)
            owner.performLocalCommand(.capture(ball: .masterBall))
            #expect(owner.wildCaughtUniqueSpecies == [row.dexNumber])
            owner.dismissNicknameOffer()
            let gift = try #require(owner.pokemonForTrade(wild.id))
            let offered = try #require(recipient.active)
            #expect(owner.trade(giving: gift.id, receiving: offered) == nil)
            #expect(recipient.trade(giving: offered.id, receiving: gift) == nil)
            try store.save(owner)
            owner = try #require(store.load()?.snapshot.game)
            #expect(!owner.holdsUniqueSpecies(named: species.name))
            #expect(owner.localUniqueEncounter(for: slot) == nil)
            #expect(recipient.localUniqueEncounter(for: slot) == nil)

            // Return the gift. Only the first trainer personally caught it.
            #expect(owner.trade(giving: offered.id, receiving: gift) == nil)
            #expect(recipient.trade(giving: gift.id, receiving: offered) == nil)
            recipient = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(recipient))
            #expect(recipient.caughtSpecies.contains(row.dexNumber))
            #expect(recipient.localUniqueEncounter(for: slot)?.dexNumber == row.dexNumber)
            let index = try #require(owner.pokemon.firstIndex { $0.id == gift.id })
            #expect(owner.release(at: .party(index)) == nil)
            #expect(owner.localUniqueEncounter(for: slot) == nil)

            owner.battle = BattleState(wild: wild, log: "")
            owner.inventory.add(.masterBall)
            let bag = owner.inventory
            owner.performLocalCommand(.capture(ball: .masterBall))
            #expect(owner.message == L10n.t("이미 직접 잡은 포켓몬이에요."))
            #expect(owner.throwBall(.masterBall) == nil)
            #expect(owner.inventory == bag)
        }
    }

    @Test func escapingAfterFailedUniqueCaptureLeavesItEligible() throws {
        var game = adventure("Gold", starter: "Squirtle", seed: 1)
        for badge in GymBadge.allCases { game.applyGymBattleResult(.init(badge: badge, outcome: .victory)) }
        legendaryLevelParty(&game)
        let wild = GamePokemon(species: "Articuno", level: 5)
        let slot = try #require((9970..<10000).first { game.localUniqueEncounter(for: $0)?.dexNumber == 144 })
        game.pendingEncounter = WildEncounter(pokemon: wild, createdAt: Date())
        game.runAway()
        #expect(game.localUniqueEncounter(for: slot)?.dexNumber == 144)
        game.battle = BattleState(wild: wild, log: "")
        var attempt: CaptureResolution?
        game.performLocalCommand(.capture(ball: .pokeBall), seed: 12) { step in
            if let result = step.capture?.result { attempt = result }
        }
        #expect(attempt?.success == false)
        #expect(game.wildCaughtUniqueSpecies.isEmpty)
        #expect(game.localUniqueEncounter(for: slot)?.dexNumber == 144)
    }

    @Test func legacyCaptureEvidenceAndBallEntryPointRecordOnlyConfirmedUniqueCatches() throws {
        let wild = GamePokemon(species: "Mew", level: 50)
        var game = adventure("Gold", starter: "Squirtle", seed: 1)
        game.battle = BattleState(wild: wild, log: "")
        game.inventory.add(.masterBall)
        #expect(game.throwBall(.masterBall)?.success == true)
        #expect(game.wildCaughtUniqueSpecies == [151])
        game.wildCaughtUniqueSpecies = []  // Encode a save that predates the history field.
        let saved = try JSONEncoder().encode(game)
        let restored = try JSONDecoder().decode(TrainerGame.self, from: saved)
        #expect(restored.wildCaughtUniqueSpecies == [151])
        game.dismissNicknameOffer()
        game.caughtSpecies = [151]
        let ambiguous = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(ambiguous.wildCaughtUniqueSpecies.isEmpty)
        #expect(ambiguous.holdsUniqueSpecies(named: wild.name))
        game.battle = BattleState(wild: GamePokemon(species: "Pidgey"), log: "")
        game.inventory.add(.masterBall)
        #expect(game.throwBall(.masterBall)?.success == true)
        #expect(game.wildCaughtUniqueSpecies.isEmpty)
    }

    @Test func tradingForPendingWildSpeciesPreventsDuplicateCaptureWithoutSpendingABall() throws {
        var game = adventure("Gold", starter: "Squirtle", seed: 1)
        let starter = try #require(game.activeID)
        let wild = GamePokemon(species: "Mew", level: 50)
        game.pendingEncounter = WildEncounter(pokemon: wild, createdAt: Date())
        #expect(game.trade(giving: starter, receiving: GamePokemon(species: "Mew", level: 50)) == nil)
        game.activeID = game.pokemon[0].id
        game.performLocalCommand(.startBattle)
        game.inventory.add(.masterBall)
        let inventory = game.inventory
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.capture(ball: .masterBall)) { steps.append($0) }
        #expect(steps.last?.message == TradeRejection.alreadyOwned.message)
        #expect(game.throwBall(.masterBall) == nil)
        #expect(game.inventory == inventory && game.pokemon.count == 1 && game.battle?.wild.id == wild.id)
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
            #expect(gold.tradeBlock == .evolutionPending)
            // As in the original, a trade evolution cannot be stopped and the new species is registered.
            gold.cancelEvolution(of: traded.id)
            #expect(gold.pendingEvolutionPokemonID == traded.id)
            gold.acceptEvolution(of: traded.id)
            let targetDex = try #require(KantoSpecies.species(named: target)).dexNumber
            #expect(gold.caughtSpecies.contains(targetDex))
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

    @Test func tradeDialogueFollowsTheOutstandingTask() throws {
        var game = adventure("Gold", starter: "Squirtle", seed: 1)
        let wild = GamePokemon(species: "Pidgey", level: 5)
        game.pendingEncounter = WildEncounter(pokemon: wild, createdAt: Date())
        game.nicknameOfferID = game.activeID
        game.pendingCapturedPokemon = wild
        game.serverAuthority = true
        #expect(game.tradeBlock == .localAdventureRequired)
        game.serverAuthority = false
        #expect(game.tradeBlock == .capturePending)
        game.pendingCapturedPokemon = nil
        #expect(game.tradeBlock == .nicknamePending)
        game.dismissNicknameOffer()
        #expect(game.tradeBlock == nil)
        let mine = try #require(game.activeID)
        let received = try #require(adventure("Lyra", starter: "Charmander", seed: 2).active)
        #expect(game.trade(giving: mine, receiving: received) == nil)
        #expect(game.pendingEncounter?.pokemon == wild)
        game.performLocalCommand(.startBattle, seed: 3)
        #expect(game.battle?.wild.id == wild.id)
        #expect(game.battle?.experienceParticipantIDs == [received.id])
        let before = game
        #expect(game.trade(giving: received.id, receiving: wild) == .battleInProgress)
        #expect(game == before)
    }

    @Test func tradeIsRefusedWithoutACardWhileBusyOrWhenNoFighterWouldRemain() throws {
        var noCard = TrainerGame(); noCard.chooseLocalStarter("Squirtle", seed: 1)
        #expect(noCard.tradeBlock == .noTrainerCard)
        var battling = try JSONDecoder().decode(TrainerGame.self, from: Data(SaveFixture.wildBattle.json.utf8))
        battling.setTrainer(name: "Gold", appearance: .male)
        #expect(battling.tradeBlock == .battleInProgress)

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

    /// Spec 2026-11-27-tampered-trade-notice: an edited Pokémon is not offered, and a refusal reaches the sender.
    @Test func anEditedPokemonIsNotOfferedAndARefusalEndsTheSendersSession() throws {
        var gold = adventure("Gold", starter: "Squirtle", seed: 1)
        let mine = try #require(gold.activeID)
        #expect(gold.tradeRejection(giving: mine, receiving: nil) == nil)
        gold.pokemon[0].hp = gold.pokemon[0].maxHP + 500
        #expect(!gold.pokemon[0].followsGameRules)
        #expect(gold.tradeRejection(giving: mine, receiving: nil) == .tamperedPokemon)

        let refusal = try JSONDecoder().decode(TradeMessage.self, from: JSONEncoder().encode(TradeMessage.offerRefused))
        #expect(refusal == .offerRefused)
        let lyraCard = try #require(adventure("Lyra", starter: "Charmander", seed: 2).tradeTrainer)
        var session = TradeSession(requesting: lyraCard)
        session.receive(.accept(lyraCard))
        session.receive(.offerRefused)
        #expect(session.phase == .ended(.failed(.offerRefused)))
    }

    /// A Pokémon with a move its species cannot learn is refused when offered and again when the trade is saved;
    /// one that is only described wrongly is kept as this app rebuilds it.
    @Test func anOfferThatBreaksTheMoveRulesChangesNothingAndAClaimedDefinitionIsNotKept() throws {
        var gold = adventure("Gold", starter: "Squirtle", seed: 1)
        let before = gold
        let mine = try #require(gold.activeID)
        let honest = try #require(adventure("Lyra", starter: "Charmander", seed: 2).active)
        func edited(_ change: (inout [String: Any]) -> Void) throws -> GamePokemon {
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(honest)) as? [String: Any])
            var moves = try #require(json["moves"] as? [[String: Any]])
            change(&moves[0])
            json["moves"] = moves
            return try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: json))
        }
        let unlearnable = try #require(PokemonLegality.levelUpMoves(lineage: [150], level: 100)
            .subtracting(PokemonLegality.levelUpMoves(lineage: [4, 5, 6], level: 100))
            .subtracting(PokemonLegality.machineMoves(lineage: [4])).first)
        let cheat = try edited { $0["moveId"] = unlearnable }
        #expect(gold.tradeRejection(giving: mine, receiving: cheat) == .illegalPokemon)
        let rejection = gold.trade(giving: mine, receiving: cheat, record: (UUID(), UUID()))
        #expect(rejection == .illegalPokemon && gold == before)
        let overstated = try edited { $0["power"] = 250 }
        let accepted = gold.trade(giving: mine, receiving: overstated, record: (UUID(), UUID()))
        #expect(accepted == nil && gold.pokemon[0].moves == honest.moves && gold.pokemon[0].serverStats == honest.serverStats)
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
        var asker = TradeSession(requesting: lyraCard), answerer = TradeSession(incomingFrom: goldCard, id: UUID())
        let squirtle = try #require(gold.active), charmander = try #require(lyra.active)
        #expect(asker.offer(squirtle) == nil)
        asker.receive(try sent(answerer.accept(as: lyraCard)))
        #expect(asker.phase == .choosing && answerer.phase == .choosing)

        answerer.receive(try sent(asker.offer(squirtle)))
        #expect(!asker.canConfirm)
        asker.receive(try sent(answerer.offer(charmander)))
        answerer.receive(try sent(asker.confirm()))
        #expect(answerer.theyConfirmed && answerer.phase == .choosing)
        // The answerer swaps in another Pokémon: the earlier confirmation no longer counts.
        asker.receive(try sent(answerer.offer(GamePokemon(species: "Pidgey", level: 5))))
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
        var asker = TradeSession(requesting: lyraCard), answerer = TradeSession(incomingFrom: goldCard, id: UUID())
        asker.receive(try sent(answerer.decline()))
        #expect(asker.phase == .ended(.declined) && answerer.phase == .ended(.declined))

        asker = TradeSession(requesting: lyraCard); answerer = TradeSession(incomingFrom: goldCard, id: UUID())
        asker.receive(try sent(answerer.accept(as: lyraCard)))
        answerer.receive(try sent(asker.cancel()))
        #expect(answerer.phase == .ended(.peerCancelled))
        asker = TradeSession(requesting: lyraCard)
        asker.disconnect()
        #expect(asker.phase == .ended(.disconnected))
        // A stranger's accept does not open a session that was requested from someone else.
        asker = TradeSession(requesting: lyraCard)
        asker.receive(.accept(goldCard))
        #expect(asker.phase == .requesting)
    }

    @Test func delayedConfirmationCannotApproveAnOfferThatWasReplacedAndSelectedAgain() throws {
        let gold = adventure("Gold", starter: "Squirtle", seed: 1)
        let lyra = adventure("Lyra", starter: "Charmander", seed: 2)
        var asker = TradeSession(requesting: try #require(lyra.tradeTrainer))
        var answerer = TradeSession(incomingFrom: try #require(gold.tradeTrainer), id: asker.id)
        asker.receive(try sent(answerer.accept(as: #require(lyra.tradeTrainer))))
        let squirtle = try #require(gold.active)
        let charmander = try #require(lyra.active)
        answerer.receive(try sent(asker.offer(squirtle)))
        asker.receive(try sent(answerer.offer(charmander)))
        let delayed = try sent(answerer.confirm())
        let changedAfterConfirmation = answerer.offer(GamePokemon(species: "Rattata", level: 5))
        #expect(changedAfterConfirmation == nil)
        answerer.receive(try sent(asker.offer(GamePokemon(species: "Pidgey", level: 5))))
        answerer.receive(try sent(asker.offer(squirtle)))
        answerer.receive(try sent(asker.confirm()))
        asker.receive(delayed)
        #expect(asker.phase == .choosing && !asker.theyConfirmed)
        #expect(answerer.phase == .choosing && !answerer.iConfirmed)
        guard answerer.canConfirm else { return }
        asker.receive(try sent(answerer.confirm()))
        #expect(asker.phase == .settled && answerer.phase == .settled)
    }

    @Test func anotherTradeCannotOverwriteARecoveryRecord() throws {
        var gold = adventure("Gold", starter: "Squirtle", seed: 1)
        let lead = try #require(gold.activeID)
        let first = UUID(), peer = UUID()
        let received = GamePokemon(species: "Pidgey", level: 5)
        let firstResult = gold.trade(giving: lead, receiving: received, record: (first, peer))
        #expect(firstResult == nil)
        let previous = gold
        let secondResult = gold.trade(giving: received.id, receiving: GamePokemon(species: "Rattata", level: 5),
                                      record: (UUID(), UUID()))
        #expect(secondResult == .pendingTrade && gold == previous)
        let restored = gold.undoTrade(first)
        #expect(restored && gold.activeID == lead)
    }

    @Test func messagesSurviveTheWire() throws {
        let gold = adventure("Gold", starter: "Squirtle", seed: 1)
        let card = try #require(gold.tradeTrainer)
        let squirtle = try #require(gold.active)
        for message in [TradeMessage.request(card, session: card.id), .accept(card), .decline, .offer(squirtle, revision: card.id),
                        .confirmOffers(mine: card.id, theirs: card.id), .committed, .unsettled(card.id),
                        .outcome(card.id, saved: true), .cancel] {
            #expect(try JSONDecoder().decode(TradeMessage.self, from: JSONEncoder().encode(message)) == message)
        }
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(TradeMessage.self, from: Data(#"{"confirm":{}}"#.utf8))
        }
    }

    @Test func aCursorPreviewCanBeDecodedFromTheWire() throws {
        let preview = try JSONDecoder().decode(TradeMessage.self, from: Data(#"{"focus":{"dexNumber":7}}"#.utf8))
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(preview)) as? [String: [String: Int]]
        #expect(encoded == ["focus": ["dexNumber": 7]])
    }

    @Test func previewNegotiationIsCompatibleWithThePreviousHandshake() throws {
        enum PreviousMessage: Codable, Equatable {
            case request(TradeTrainer, session: UUID)
            case accept(TradeTrainer)
        }
        let card = try #require(adventure("Gold", starter: "Squirtle", seed: 1).tradeTrainer)
        let oldRequest = PreviousMessage.request(card, session: card.id)
        let newRequest = TradeMessage.request(card, session: card.id, previewsFocus: true)
        let oldAccept = PreviousMessage.accept(card)
        let newAccept = TradeMessage.accept(card, previewsFocus: true)
        #expect(try JSONDecoder().decode(PreviousMessage.self, from: JSONEncoder().encode(newRequest)) == oldRequest)
        #expect(try JSONDecoder().decode(PreviousMessage.self, from: JSONEncoder().encode(newAccept)) == oldAccept)
        #expect(try JSONDecoder().decode(TradeMessage.self, from: JSONEncoder().encode(oldRequest)) == .request(card, session: card.id))
        #expect(try JSONDecoder().decode(TradeMessage.self, from: JSONEncoder().encode(oldAccept)) == .accept(card))
    }

    /// Spec 2026-12-07-wild-pikachu-volt-tackle: older apps refuse a Volt Tackle Pikachu as edited and block the sender.
    @Test func aVoltTacklePokemonIsOfferedOnlyToAnAppThatSaysItAcceptsIt() throws {
        enum PreviousMessage: Codable, Equatable {
            case request(TradeTrainer, session: UUID, previewsFocus: Bool?)
            case accept(TradeTrainer, previewsFocus: Bool?)
        }
        var gold = adventure("Gold", starter: "Squirtle", seed: 1)
        let card = try #require(gold.tradeTrainer)
        // The handshake stays readable both ways.
        let newAccept = TradeMessage.accept(card, previewsFocus: true, acceptsVoltTackle: true, acceptsJohto: true)
        #expect(try JSONDecoder().decode(PreviousMessage.self, from: JSONEncoder().encode(newAccept)) == .accept(card, previewsFocus: true))
        let newRequest = TradeMessage.request(card, session: card.id, previewsFocus: true, acceptsVoltTackle: true)
        #expect(try JSONDecoder().decode(PreviousMessage.self, from: JSONEncoder().encode(newRequest)) == .request(card, session: card.id, previewsFocus: true))
        let oldAccept = try JSONDecoder().decode(TradeMessage.self, from: JSONEncoder().encode(PreviousMessage.accept(card, previewsFocus: true)))

        // An old peer never says it accepts Volt Tackle; a new one does, on either side of the request.
        var toOld = TradeSession(requesting: card)
        toOld.receive(oldAccept)
        #expect(toOld.phase == .choosing && !toOld.peerAcceptsVoltTackle)
        var toNew = TradeSession(requesting: card)
        toNew.receive(newAccept)
        #expect(toNew.peerAcceptsVoltTackle)
        #expect(!TradeSession(incomingFrom: card, id: card.id).peerAcceptsVoltTackle)
        var incoming = TradeSession(incomingFrom: card, id: card.id, acceptsVoltTackle: true)
        #expect(incoming.peerAcceptsVoltTackle && incoming.accept(as: card) == newAccept)

        var pikachu = GamePokemon(species: "Pikachu", level: 25)
        var random = LocalBattleRandom(state: 3)
        pikachu.refreshLocalStats(random: &random)
        pikachu.moves[0] = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == LocalWildEncounterPolicy.voltTackleMoveID })
        gold.pokemon.append(pikachu)
        #expect(gold.tradeRejection(giving: pikachu.id, peerAcceptsVoltTackle: false) == .peerNeedsUpdate)
        #expect(gold.tradeRejection(giving: pikachu.id, peerAcceptsVoltTackle: true) == nil)
        // Other Pokémon are offered to an old app as before.
        #expect(gold.tradeRejection(giving: try #require(gold.activeID), peerAcceptsVoltTackle: false) == nil)
    }

    /// An app from before the Johto species reads only #1-151 and their moves; what it would refuse as edited is
    /// stopped here with the update notice instead.
    @Test func olderAppsOnlyGetWhatTheyCanRead() throws {
        var gold = adventure("Gold", starter: "Squirtle", seed: 1)
        func local(_ species: String, level: Int) -> GamePokemon {
            var pet = GamePokemon(species: species, level: level)
            var random = LocalBattleRandom(state: 3)
            pet.refreshLocalStats(random: &random)
            return pet
        }
        let chikorita = local("Chikorita", level: 10)
        let pikachu = local("Pikachu", level: 25)
        var charming = local("Pikachu", level: 25)
        charming.moves[0] = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 204 })
        var pichuLearned = local("Pikachu", level: 25)
        let learning = try #require(pichuLearned.learning)
        pichuLearned.learning = MoveLearningState(catalogVersion: learning.catalogVersion, level: learning.level, species: 172,
                                                  processed: learning.processed, pending: [])
        gold.pokemon += [chikorita, charming, pikachu, pichuLearned]
        for pet in [chikorita, charming, pichuLearned] {
            #expect(gold.tradeRejection(giving: pet.id, peerAcceptsJohto: false) == .peerNeedsUpdate, "\(pet.name)")
            #expect(gold.tradeRejection(giving: pet.id, peerAcceptsJohto: true) == nil, "\(pet.name)")
            #expect(!pet.isReadableByKantoApps && pet.followsGameRules)
        }
        #expect(gold.tradeRejection(giving: pikachu.id, peerAcceptsJohto: false) == nil && pikachu.isReadableByKantoApps)
        #expect(TradeRejection.peerNeedsUpdate.message == "상대가 앱을 업데이트하면\n이 포켓몬을 받을 수 있어요.")
    }

    @Test func olderTradeMessagesStillDecode() throws {
        enum PreviousMessage: Codable, Equatable {
            case request(TradeTrainer, session: UUID, previewsFocus: Bool?, acceptsVoltTackle: Bool?)
            case accept(TradeTrainer, previewsFocus: Bool?, acceptsVoltTackle: Bool?)
        }
        let card = try #require(adventure("Gold", starter: "Squirtle", seed: 1).tradeTrainer)
        let oldAccept = try JSONDecoder().decode(TradeMessage.self, from: JSONEncoder().encode(PreviousMessage.accept(card, previewsFocus: true, acceptsVoltTackle: true)))
        #expect(oldAccept == .accept(card, previewsFocus: true, acceptsVoltTackle: true, acceptsJohto: nil))
        let oldRequest = try JSONDecoder().decode(TradeMessage.self, from: JSONEncoder().encode(PreviousMessage.request(card, session: card.id, previewsFocus: true, acceptsVoltTackle: true)))
        #expect(oldRequest == .request(card, session: card.id, previewsFocus: true, acceptsVoltTackle: true, acceptsJohto: nil))
        // Older apps still read the new handshake.
        let newRequest = TradeMessage.request(card, session: card.id, previewsFocus: true, acceptsVoltTackle: true, acceptsJohto: true)
        #expect(try JSONDecoder().decode(PreviousMessage.self, from: JSONEncoder().encode(newRequest)) == .request(card, session: card.id, previewsFocus: true, acceptsVoltTackle: true))

        var toOld = TradeSession(requesting: card)
        toOld.receive(oldAccept)
        #expect(toOld.phase == .choosing && toOld.peerAcceptsVoltTackle && !toOld.peerAcceptsJohto)
        #expect(!TradeSession(incomingFrom: card, id: card.id, acceptsVoltTackle: true).peerAcceptsJohto)
        var incoming = TradeSession(incomingFrom: card, id: card.id, acceptsJohto: true)
        #expect(incoming.peerAcceptsJohto && incoming.accept(as: card) == .accept(card, previewsFocus: true, acceptsVoltTackle: true, acceptsJohto: true))
        var toNew = TradeSession(requesting: card)
        toNew.receive(.accept(card, previewsFocus: true, acceptsVoltTackle: true, acceptsJohto: true))
        #expect(toNew.peerAcceptsJohto)
    }

    @Test func aRecordedTradeIsSettledOrTakenBackExactly() throws {
        var gold = adventure("Gold", starter: "Squirtle", seed: 1)
        let before = gold
        let lead = try #require(gold.activeID)
        let haunter = GamePokemon(species: "Haunter", level: 30)
        let trade = UUID(), peer = UUID()
        let rejection = gold.trade(giving: lead, receiving: haunter, record: (trade, peer))
        #expect(rejection == nil && gold.unsettledTrade?.given == before.pokemon[0] && gold.recentTradeIDs == [trade])
        // The record travels with the save.
        let decoded = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(gold))
        #expect(decoded.unsettledTrade == gold.unsettledTrade && decoded.recentTradeIDs == [trade] && LocalGameSaveStore.isLegal(decoded))
        var settled = gold
        settled.settleTrade(trade)
        #expect(settled.unsettledTrade == nil && settled.recentTradeIDs == [trade] && settled.pokemon[0].name == "Haunter")
        // Taken back after the received Pokémon evolved and moved to a box: it goes, the given one returns.
        gold.acceptEvolution(of: haunter.id)
        gold.pokemon.append(GamePokemon(species: "Pidgey", level: 5))
        let moved = gold.pokemon.remove(at: 0)
        gold.storage.boxes[0].slots[3] = moved
        let wrong = gold.undoTrade(UUID()), undone = gold.undoTrade(trade), again = gold.undoTrade(trade)
        #expect(!wrong && undone && !again)
        #expect(gold.pokemon.map(\.name) == ["Pidgey", "Squirtle"] && gold.storage.allPokemon.isEmpty)
        #expect(gold.pokemon[1] == before.pokemon[0] && gold.unsettledTrade == nil && gold.recentTradeIDs.isEmpty)
        #expect(LocalGameSaveStore.isLegal(gold))
    }

    @Test func aTradeUndoIntoAFullPartyStartsBoxRestForTheReturnedPokemon() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var game = adventure("Gold", starter: "Squirtle", seed: 1)
        game.pokemon[0].hp -= 1
        let given = game.pokemon[0]
        let received = GamePokemon(species: "Pidgey")
        let tradeID = UUID()
        try #require(game.trade(giving: given.id, receiving: received, record: (tradeID, UUID())) == nil)
        game.pokemon.append(GamePokemon(species: "Rattata"))
        try #require(game.deposit(partyIndex: 0, toBox: 0, now: now) == nil)
        game.pokemon += (1..<TrainerGame.maximumPokemonCount).map { _ in GamePokemon(species: "Rattata") }
        let restored = game.undoTrade(tradeID, now: now)
        try #require(restored)

        #expect(!game.storage.allPokemon.contains { $0.id == received.id })
        #expect(game.pokemon(at: .box(0, 0), now: now) == given)
        #expect(game.pokemon(at: .box(0, 0), now: now.addingTimeInterval(86_400))?.hp == given.maxHP)
    }

    @Test func afterBothConfirmedACancelMeansTheOtherSideDidNotSave() throws {
        let gold = try #require(adventure("Gold", starter: "Squirtle", seed: 1).tradeTrainer)
        var session = TradeSession(requesting: gold)
        session.receive(.accept(gold))
        let offer = try sent(session.offer(GamePokemon(species: "Abra", level: 5)))
        guard case .offer(_, let mine) = offer else { Issue.record("Expected an offer"); return }
        let theirs = UUID()
        session.receive(.offer(GamePokemon(species: "Pidgey", level: 5), revision: theirs))
        session.receive(.confirmOffers(mine: theirs, theirs: mine)); _ = session.confirm()
        #expect(session.phase == .settled && !session.theyCommitted)
        var saved = session, failed = session, silent = session
        saved.receive(.committed); saved.receive(.cancel)
        #expect(saved.phase == .settled && saved.theyCommitted)
        failed.receive(.cancel)
        #expect(failed.peerBackedOut)
        silent.disconnect()
        #expect(silent.phase == .settled && silent.theyCommitted)
        var waiting = TradeSession(requesting: gold)
        waiting.timeOut()
        #expect(waiting.phase == .ended(.timedOut))
    }

    @Test func theBlockListIsSavedCappedAndNeverHoldsThePlayer() throws {
        var gold = adventure("Gold", starter: "Squirtle", seed: 1)
        let me = try #require(gold.trainer?.id), other = UUID()
        gold.blockTrader(me); gold.blockTrader(other); gold.blockTrader(other)
        #expect(gold.blockedTraders == [other] && gold.isBlocked(other) && !gold.isBlocked(me))
        let decoded = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(gold))
        #expect(decoded.blockedTraders == [other] && LocalGameSaveStore.isLegal(decoded))
        for _ in 0..<TrainerGame.blockedTraderLimit { gold.blockTrader(UUID()) }
        #expect(gold.blockedTraders.count == TrainerGame.blockedTraderLimit && !gold.isBlocked(other))
        #expect(LocalGameSaveStore.isLegal(gold))
        gold.unblockTrader(gold.blockedTraders[0])
        #expect(gold.blockedTraders.count == TrainerGame.blockedTraderLimit - 1)
        // A save from before the list existed has none.
        #expect(try LocalGameSaveStore(url: URL(fileURLWithPath: "/dev/null"), cipher: .development)
            .decode(LocalSaveCompatibilityFixtures.sealedV1).game.blockedTraders.isEmpty)
    }
}
