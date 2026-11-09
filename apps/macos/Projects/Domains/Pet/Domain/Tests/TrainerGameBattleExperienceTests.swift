import Foundation
import Testing
@testable import PetDomain

struct TrainerGameBattleExperienceTests {
    private func pokemon(_ name: String, level: Int = 5, hp: Int? = nil) -> GamePokemon {
        var pet = GamePokemon(species: name, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = [.init(name: "Swift", power: 10_000, pp: 20, maxPP: 20, moveId: 129, type: "normal", damageClass: "special")]
        if let hp { pet.hp = hp }
        return pet
    }

    private func game(roster: [GamePokemon], active: UUID? = nil, battle: BattleState) throws -> TrainerGame {
        var base = TrainerGame()
        base.chooseStarter("Bulbasaur")
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(roster))
        json["activeID"] = (active ?? roster[0].id).uuidString
        json["battle"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(battle))
        return try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func foe(_ name: String = "Pidgey", level: Int = 5) -> GamePokemon {
        var opponent = pokemon(name, level: level, hp: 1)
        opponent.moves = [LocalMoveCatalog.data.moves.first { $0.moveId == 150 }!]
        return opponent
    }

    @Test func legacyWildBattleAwardsOnlyActiveAfterFaintPageAndPersists() throws {
        let active = pokemon("Bulbasaur"), bench = pokemon("Squirtle"), opponent = foe()
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = 1
        var game = try game(roster: [active, bench], battle: battle)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand("strike", item: "0") { steps.append($0) }
        let receipt = try #require(steps.firstIndex { $0.experienceAward != nil })
        #expect(steps[receipt - 1].message == "구구는 쓰러졌다!")
        #expect(steps[receipt - 1].faintedSideIsPlayer == false)
        #expect(steps[receipt].experienceAward?.pokemonID == active.id)
        #expect(steps[receipt].experienceAward?.rawExperience == BattleExperiencePolicy.share(defeatedDex: 16, level: 5, isTrainer: false, participants: 1))
        #expect(game.pokemon[1].progression == bench.progression)
        #expect(game.battle == nil)
        let saved = try JSONEncoder().encode(game)
        let restored = try JSONDecoder().decode(TrainerGame.self, from: saved)
        #expect(restored.pokemon == game.pokemon)
        let once = game.pokemon
        game.performLocalCommand("strike", item: "0")
        #expect(game.pokemon == once)
    }

    @Test func livingParticipantsShareAndBenchReceiptRetainsActiveSprite() throws {
        let active = pokemon("Bulbasaur"), bench = pokemon("Squirtle"), fainted = pokemon("Charmander", hp: 0), neverEntered = pokemon("Pikachu")
        var battle = BattleState(wild: foe(), log: "")
        battle.localRandomState = 1
        battle.experienceParticipantIDs = [active.id, bench.id, fainted.id]
        var game = try game(roster: [active, bench, fainted, neverEntered], battle: battle)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand("strike", item: "0") { steps.append($0) }
        let receipts = steps.filter { $0.experienceAward != nil }
        #expect(receipts.count == 2)
        #expect(Set(receipts.compactMap { $0.experienceAward?.pokemonID }) == Set([active.id, bench.id]))
        #expect(receipts.allSatisfy { $0.player.id == active.id })
        #expect(receipts.allSatisfy { $0.experienceRecipient?.id == $0.experienceAward?.pokemonID })
        #expect(receipts.compactMap(\.experienceRecipient).allSatisfy { snapshot in
            snapshot == game.pokemon.first { $0.id == snapshot.id }
        })
        let share = BattleExperiencePolicy.share(defeatedDex: 16, level: 5, isTrainer: false, participants: 2)
        #expect(receipts.allSatisfy { $0.experienceAward?.rawExperience == share })
        #expect(game.pokemon[2].progression == fainted.progression)
        #expect(game.pokemon[3].progression == neverEntered.progression)
    }

    @Test func level100ParticipantCountsInDivisorButReceivesNothing() throws {
        let active = pokemon("Bulbasaur"), capped = pokemon("Mew", level: 100)
        var battle = BattleState(wild: foe(), log: "")
        battle.localRandomState = 1; battle.experienceParticipantIDs = [active.id, capped.id]
        var game = try game(roster: [active, capped], battle: battle)
        var receipts: [BattleExperienceAward] = []
        game.performLocalCommand("strike", item: "0") { if let award = $0.experienceAward { receipts.append(award) } }
        #expect(receipts.count == 1)
        #expect(receipts.first?.pokemonID == active.id)
        #expect(receipts.first?.rawExperience == BattleExperiencePolicy.share(defeatedDex: 16, level: 5, isTrainer: false, participants: 2))
        #expect(game.pokemon[1].progression == capped.progression)
    }

    @Test func gymResetsParticipationPerOpponentAndUsesTrainerShares() throws {
        let active = pokemon("Bulbasaur"), bench = pokemon("Squirtle"), first = foe(), second = foe("Rattata")
        var battle = BattleState(wild: first, log: "")
        battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [second], opponentCount: 2)
        battle.localRandomState = 1; battle.experienceParticipantIDs = [active.id, bench.id]
        var game = try game(roster: [active, bench], battle: battle)
        var firstSteps: [LocalBattleStep] = []
        game.performLocalCommand("strike", item: "0") { firstSteps.append($0) }
        #expect(firstSteps.filter { $0.experienceAward != nil }.count == 2)
        #expect(firstSteps.compactMap(\.experienceAward).allSatisfy { $0.rawExperience == BattleExperiencePolicy.share(defeatedDex: 16, level: 5, isTrainer: true, participants: 2) })
        #expect(game.battle?.wild.id == second.id)
        #expect(game.battle?.experienceParticipantIDs == Set([active.id]))
        #expect(game.battle?.experienceAwardedOpponentIDs == Set([first.id]))
        let benchAfterFirst = game.pokemon[1]
        var secondSteps: [LocalBattleStep] = []
        game.performLocalCommand("strike", item: "0") { secondSteps.append($0) }
        let receipt = try #require(secondSteps.compactMap(\.experienceAward).first)
        #expect(secondSteps.compactMap(\.experienceAward).count == 1)
        #expect(receipt.pokemonID == active.id)
        #expect(receipt.rawExperience == BattleExperiencePolicy.share(defeatedDex: 19, level: 5, isTrainer: true, participants: 1))
        #expect(game.pokemon[1].progression == benchAfterFirst.progression)
        #expect(game.battle == nil)
    }

    @Test func oldSaveSwitchRecordsOutgoingAndIncomingParticipants() throws {
        let outgoing = pokemon("Bulbasaur"), incoming = pokemon("Squirtle")
        var opponent = foe(); opponent.hp = opponent.maxHP
        var battle = BattleState(wild: opponent, log: "")
        battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [], opponentCount: 1)
        battle.localRandomState = 1
        var game = try game(roster: [outgoing, incoming], battle: battle)
        game.performLocalCommand("switchGym", pokemonID: incoming.id)
        #expect(game.battle?.experienceParticipantIDs == Set([outgoing.id, incoming.id]))
        let restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(restored.battle?.experienceParticipantIDs == game.battle?.experienceParticipantIDs)
    }

    @Test func previouslyAwardedOpponentIsNeverAwardedAgain() throws {
        let active = pokemon("Bulbasaur"), opponent = foe()
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = 1; battle.experienceAwardedOpponentIDs = [opponent.id]
        var game = try game(roster: [active], battle: battle)
        var awards: [BattleExperienceAward] = []
        game.performLocalCommand("strike", item: "0") { if let award = $0.experienceAward { awards.append(award) } }
        #expect(awards.isEmpty)
        #expect(game.pokemon[0].progression == active.progression)
    }

    @Test func captureAndEscapeDoNotGrantDefeatExperience() throws {
        let active = pokemon("Bulbasaur")
        var battle = BattleState(wild: foe(), log: "")
        battle.localRandomState = 1
        var escaped = try game(roster: [active], battle: battle)
        escaped.performLocalCommand("runAway")
        #expect(escaped.pokemon[0].progression == active.progression)
        var observedCapture = false
        for seed in UInt64(1)...30 {
            battle.localRandomState = seed
            var captured = try game(roster: [active], battle: battle)
            var awards: [BattleExperienceAward] = []
            captured.performLocalCommand("capture", item: InventoryItem.pokeBall.rawValue) { if let award = $0.experienceAward { awards.append(award) } }
            if captured.battle == nil {
                observedCapture = true
                #expect(awards.isEmpty)
                #expect(captured.pokemon[0].progression == active.progression)
                break
            }
        }
        #expect(observedCapture)
    }

    @Test func levelUpPagesFollowExperienceAndNameEveryReachedLevel() throws {
        let active = pokemon("Bulbasaur")
        var battle = BattleState(wild: foe(level: 100), log: "")
        battle.localRandomState = 1
        var game = try game(roster: [active], battle: battle)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand("strike", item: "0") { steps.append($0) }
        let receiptIndex = try #require(steps.firstIndex { $0.experienceAward != nil })
        let award = try #require(steps[receiptIndex].experienceAward)
        #expect(award.finalLevel > award.initialLevel)
        let levelPages = Array(steps.dropFirst(receiptIndex + 1))
        #expect(levelPages.count == award.finalLevel - award.initialLevel)
        for (offset, page) in levelPages.enumerated() {
            let level = award.initialLevel + offset + 1
            #expect(page.message == "이상해씨는 레벨 \(LearningText.nominative(String(level))) 되었다!")
            #expect(page.experienceAward == nil)
        }
        #expect(game.message == "야생 포켓몬과의 배틀에서 승리했다!")
    }

    @Test func losingBattleDoesNotGrantExperience() throws {
        var active = pokemon("Bulbasaur", hp: 1)
        active.moves = [LocalMoveCatalog.data.moves.first { $0.moveId == 150 }!]
        let opponent = pokemon("Mewtwo", level: 100)
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = 1
        var game = try game(roster: [active], battle: battle)
        var awards: [BattleExperienceAward] = []
        game.performLocalCommand("strike", item: "0") { if let award = $0.experienceAward { awards.append(award) } }
        #expect(game.battle == nil)
        #expect(game.message == "포켓몬의 체력이\n모두 회복되었다!")
        #expect(awards.isEmpty)
        #expect(game.pokemon[0].progression == active.progression)
    }

    @Test func actualWildSwitchSharesExperienceWithBothEnteredPokemon() throws {
        let outgoing = pokemon("Bulbasaur"), incoming = pokemon("Squirtle")
        var battle = BattleState(wild: foe(), log: "")
        battle.localRandomState = 1
        var game = try game(roster: [outgoing, incoming], battle: battle)
        game.performLocalCommand("switchGym", pokemonID: incoming.id)
        #expect(game.activeID == incoming.id)
        #expect(game.battle?.experienceParticipantIDs == Set([outgoing.id, incoming.id]))
        var awards: [BattleExperienceAward] = []
        game.performLocalCommand("strike", item: "0") { if let award = $0.experienceAward { awards.append(award) } }
        #expect(Set(awards.map(\.pokemonID)) == Set([outgoing.id, incoming.id]))
        let share = BattleExperiencePolicy.share(defeatedDex: 16, level: 5, isTrainer: false, participants: 2)
        #expect(awards.allSatisfy { $0.rawExperience == share })
    }

    @Test func teleportResolvesWildEncounterWithoutAwardingDefeatExperience() throws {
        var active = pokemon("Abra", level: 30)
        active.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 100 })]
        var battle = BattleState(wild: foe(), log: "")
        battle.localRandomState = 1
        var game = try game(roster: [active], battle: battle)
        var awards: [BattleExperienceAward] = []
        game.performLocalCommand("strike", item: "0") { if let award = $0.experienceAward { awards.append(award) } }
        #expect(game.battle == nil)
        #expect(game.message == "캐이시는 배틀에서 도망쳤다!")
        #expect(awards.isEmpty)
        #expect(game.pokemon[0].progression == active.progression)
    }

    @Test func simultaneousWildKnockoutAwardsSurvivingParticipantInsteadOfDeclaringLoss() throws {
        var active = pokemon("Bulbasaur")
        active.moves = [.init(name: "Explosion", power: 10_000, pp: 5, maxPP: 5, moveId: 153, type: "normal", damageClass: "physical")]
        let bench = pokemon("Squirtle")
        var battle = BattleState(wild: foe(), log: "")
        battle.localRandomState = 1
        battle.experienceParticipantIDs = [active.id, bench.id]
        var game = try game(roster: [active, bench], battle: battle)
        var awards: [BattleExperienceAward] = []
        game.performLocalCommand("strike", item: "0") { if let award = $0.experienceAward { awards.append(award) } }
        #expect(game.message == "야생 포켓몬과의 배틀에서 승리했다!")
        #expect(game.pokemon[0].hp == 0)
        #expect(awards.count == 1)
        #expect(awards.first?.pokemonID == bench.id)
        #expect(awards.first?.rawExperience == BattleExperiencePolicy.share(defeatedDex: 16, level: 5, isTrainer: false, participants: 1))
    }
}
