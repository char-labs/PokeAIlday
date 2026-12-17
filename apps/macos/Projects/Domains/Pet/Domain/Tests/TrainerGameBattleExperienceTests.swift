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
        game.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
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
        game.performLocalCommand(.strike(slot: 0))
        #expect(game.pokemon == once)
    }

    @Test func livingParticipantsShareAndBenchReceiptRetainsActiveSprite() throws {
        let active = pokemon("Bulbasaur"), bench = pokemon("Squirtle"), fainted = pokemon("Charmander", hp: 0), neverEntered = pokemon("Pikachu")
        var battle = BattleState(wild: foe(), log: "")
        battle.localRandomState = 1
        battle.experienceParticipantIDs = [active.id, bench.id, fainted.id]
        var game = try game(roster: [active, bench, fainted, neverEntered], battle: battle)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
        let receipts = steps.filter { $0.experienceAward != nil }
        #expect(receipts.count == 2)
        #expect(Set(receipts.compactMap { $0.experienceAward?.pokemonID }) == Set([active.id, bench.id]))
        #expect(receipts.allSatisfy { $0.player.id == active.id })
        #expect(receipts.allSatisfy { $0.experienceRecipient?.id == $0.experienceAward?.pokemonID })
        #expect(receipts.compactMap(\.experienceRecipient).allSatisfy { snapshot in
            snapshot == game.pokemon.first { $0.id == snapshot.id }
        })
        // Wild Pidgey Lv.5 awards 48 XP, shared only by the two surviving participants.
        #expect(receipts.allSatisfy { $0.experienceAward?.rawExperience == 24 })
        #expect(game.pokemon[2].progression == fainted.progression)
        #expect(game.pokemon[3].progression == neverEntered.progression)
    }

    @Test func level100ParticipantCountsInDivisorButReceivesNothing() throws {
        let active = pokemon("Bulbasaur"), capped = pokemon("Mew", level: 100)
        var battle = BattleState(wild: foe(), log: "")
        battle.localRandomState = 1; battle.experienceParticipantIDs = [active.id, capped.id]
        var game = try game(roster: [active, capped], battle: battle)
        var receipts: [BattleExperienceAward] = []
        game.performLocalCommand(.strike(slot: 0)) { if let award = $0.experienceAward { receipts.append(award) } }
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
        game.performLocalCommand(.strike(slot: 0)) { firstSteps.append($0) }
        #expect(firstSteps.filter { ($0.experienceAward?.rawExperience ?? 0) > 0 }.count == 2)
        #expect(firstSteps.compactMap(\.experienceAward).allSatisfy { $0.rawExperience == BattleExperiencePolicy.share(defeatedDex: 16, level: 5, isTrainer: true, participants: 2) })
        #expect(game.battle?.wild.id == second.id)
        #expect(game.battle?.experienceParticipantIDs == Set([active.id]))
        #expect(game.battle?.experienceAwardedOpponentIDs == Set([first.id]))
        let benchAfterFirst = game.pokemon[1]
        var secondSteps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: 0)) { secondSteps.append($0) }
        let receipt = try #require(secondSteps.compactMap(\.experienceAward).first)
        #expect(secondSteps.compactMap(\.experienceAward).filter { $0.rawExperience > 0 }.count == 1)
        #expect(receipt.pokemonID == active.id)
        #expect(receipt.rawExperience == BattleExperiencePolicy.share(defeatedDex: 19, level: 5, isTrainer: true, participants: 1))
        var expectedBench = benchAfterFirst.progression
        expectedBench.friendship = expectedBench.friendship.map { $0 + 3 } // league victory, tier 0-99
        #expect(game.pokemon[1].progression == expectedBench)
        #expect(game.battle == nil)
    }

    @Test func oldSaveSwitchRecordsOutgoingAndIncomingParticipants() throws {
        let outgoing = pokemon("Bulbasaur"), incoming = pokemon("Squirtle")
        var opponent = foe(); opponent.hp = opponent.maxHP
        var battle = BattleState(wild: opponent, log: "")
        battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [], opponentCount: 1)
        battle.localRandomState = 1
        var game = try game(roster: [outgoing, incoming], battle: battle)
        game.performLocalCommand(.switchGym(to: incoming.id))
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
        game.performLocalCommand(.strike(slot: 0)) { if let award = $0.experienceAward { awards.append(award) } }
        #expect(awards.isEmpty)
        #expect(game.pokemon[0].progression == active.progression)
    }

    @Test(arguments: [1, 2, 6]) func captureScalesExperienceForTheSameParticipants(rosterSize: Int) throws {
        let lead = pokemon("Bulbasaur")
        var roster = [lead]
        if rosterSize > 1 { roster.append(pokemon("Squirtle")) }
        if rosterSize == 6 {
            roster += [pokemon("Metapod", hp: 0), pokemon("Weedle"), pokemon("Mew", level: 100), pokemon("Kakuna")]
        }
        var opponent = GamePokemon(species: "Geodude", level: 5)
        var random = LocalBattleRandom(state: 1)
        opponent.refreshLocalStats(random: &random, initialIVs: Array(repeating: 20, count: 6))
        #expect(opponent.maxHP == 20)
        opponent.hp = 5
        opponent.moves = foe().moves
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = 1
        battle.experienceParticipantIDs = Set(roster.filter { $0.name != "Weedle" && $0.name != "Kakuna" }.map(\.id))
        var caught = try game(roster: roster, battle: battle)
        caught.inventory.add(.masterBall)
        var defeated = caught, directThrow = caught
        var knockoutPages: [LocalBattleStep] = [], capturePages: [LocalBattleStep] = []
        defeated.performLocalCommand(.strike(slot: 0)) { knockoutPages.append($0) }
        caught.performLocalCommand(.capture(ball: .masterBall)) { capturePages.append($0) }
        #expect(directThrow.throwBall(.masterBall)?.success == true)
        #expect(directThrow.pokemon.prefix(rosterSize).map(\.progression) == caught.pokemon.prefix(rosterSize).map(\.progression))
        let awards = capturePages.compactMap(\.experienceAward)
        let knockoutShares = knockoutPages.compactMap(\.experienceAward).filter { $0.rawExperience > 0 }
        #expect(awards.filter { $0.rawExperience > 0 }.map(\.pokemonID) == knockoutShares.map(\.pokemonID))
        let shares = awards.filter { $0.rawExperience > 0 }.map(\.rawExperience)
        let expectedShares = rosterSize == 1 ? [65] : (rosterSize == 2 ? [33, 33] : [22, 22])
        #expect(knockoutShares.map(\.rawExperience) == expectedShares)
        // At 5/20 HP the pool is 48.75. The level 100 participant counts in the three-way split.
        let captureShares = rosterSize == 1 ? [49] : (rosterSize == 2 ? [24, 24] : [16, 16])
        #expect(shares == captureShares)
        #expect(capturePages[1].opponentCaptured && capturePages.dropFirst(2).first?.experienceAward != nil)
        #expect(!capturePages.contains { $0.faintedSideIsPlayer != nil })
        #expect(capturePages.dropFirst().allSatisfy { $0.opponentCaptured })
        let newMember = try #require((caught.pokemon + caught.storage.boxes.flatMap { $0.slots.compactMap { $0 } }).first { $0.id == battle.wild.id })
        #expect(newMember.progression == battle.wild.progression && newMember.hp == battle.wild.hp)
    }

    @Test func escapingDoesNotAwardExperience() throws {
        let lead = pokemon("Bulbasaur")
        var game = try game(roster: [lead], battle: BattleState(wild: foe(), log: ""))
        game.performLocalCommand(.runAway)
        #expect(game.pokemon[0].progression == lead.progression)
    }

    @Test func levelUpPagesFollowExperienceAndNameEveryReachedLevel() throws {
        let active = pokemon("Bulbasaur")
        var battle = BattleState(wild: foe(level: 100), log: "")
        battle.localRandomState = 1
        var game = try game(roster: [active], battle: battle)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
        let receiptIndex = try #require(steps.firstIndex { $0.experienceAward != nil })
        let award = try #require(steps[receiptIndex].experienceAward)
        #expect(award.finalLevel > award.initialLevel)
        let levelPages = steps.filter { $0.experienceDisplayLevel != nil && $0.levelUp == nil && $0.learningMove == nil }
        #expect(levelPages.count == game.pokemon[0].progression.profile.level - award.initialLevel)
        for (offset, page) in levelPages.enumerated() {
            let level = award.initialLevel + offset + 1
            #expect(page.message == "이상해씨는\n레벨 \(LearningText.nominative(String(level))) 되었다!")
            #expect(page.experienceAward == nil)
        }
        #expect(game.message == "야생 포켓몬과의 배틀에서 승리했다!")
    }

    @Test func statAndLearningReceiptsStayBetweenTheirLevelAndTheNextExperienceSegment() throws {
        let active = pokemon("Bulbasaur")
        var battle = BattleState(wild: foe(level: 100), log: "")
        battle.localRandomState = 1
        var game = try game(roster: [active], battle: battle)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
        let levels = steps.indices.filter { steps[$0].experienceDisplayLevel != nil && steps[$0].levelUp == nil && steps[$0].learningMove == nil }
        #expect(levels.count > 1)
        for index in levels {
            let delta = try #require(steps[index + 1].levelUp)
            let totals = try #require(steps[index + 2].levelUp)
            #expect(!delta.showsTotals && totals.showsTotals)
            #expect(delta.values.count == 6 && totals.values.count == 6)
            #expect(delta.values.allSatisfy { $0 >= 0 })
            #expect(steps[index + 1].experienceDisplayLevel == steps[index].experienceDisplayLevel)
            let recipient = try #require(steps[index].experienceRecipient)
            #expect(recipient.progression.profile.level == steps[index].experienceDisplayLevel)
            #expect(recipient.maxHP == totals.values.first)
            #expect(recipient.hp <= game.pokemon[0].hp)
        }
        let prompts = steps.filter { $0.learningMove != nil }
        #expect(!prompts.isEmpty)
        #expect(prompts.allSatisfy { $0.experienceRecipient?.id == active.id && $0.opponent.hp == 0 })
        #expect(steps.filter { $0.message.contains("경험치를 얻었다") }.count == 1)
    }

    @Test func ordinaryLearningCannotModifyAnOngoingBattleAndRewardLearningRequiresTheDefeatedID() throws {
        let active = pokemon("Bulbasaur")
        let first = foe(level: 100)
        var battle = BattleState(wild: first, log: "")
        battle.localRandomState = 1
        battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [foe(level: 12)], opponentCount: 2)
        var game = try game(roster: [active], battle: battle)
        game.performLocalCommand(.strike(slot: 0))
        let pending = try #require(game.pokemon[0].learning?.pending.first?.moveId)
        let before = game
        game.chooseLocalMove(pokemonID: active.id, moveID: pending, slot: 0)
        #expect(game == before)
        game.chooseLocalMove(pokemonID: active.id, moveID: pending, slot: 0, afterDefeating: UUID())
        #expect(game == before)
        game.chooseLocalMove(pokemonID: active.id, moveID: pending, slot: 0, afterDefeating: first.id)
        #expect(game.pokemon[0].moves.contains { $0.moveId == pending })
        #expect(game.battle == before.battle)
    }

    @Test func losingBattleDoesNotGrantExperience() throws {
        var active = pokemon("Bulbasaur", hp: 1)
        active.moves = [LocalMoveCatalog.data.moves.first { $0.moveId == 150 }!]
        let opponent = pokemon("Mewtwo", level: 100)
        var battle = BattleState(wild: opponent, log: "")
        battle.localRandomState = 1
        var game = try game(roster: [active], battle: battle)
        var awards: [BattleExperienceAward] = []
        game.performLocalCommand(.strike(slot: 0)) { if let award = $0.experienceAward { awards.append(award) } }
        #expect(game.battle == nil)
        #expect(game.message == "포켓몬의 체력이\n모두 회복되었다!")
        #expect(awards.isEmpty)
        var fainted = active.progression
        fainted.friendship = fainted.friendship.map { $0 - 5 } // FAINT_LARGE: the foe is 30+ levels higher
        #expect(game.pokemon[0].progression == fainted)
    }

    @Test func actualWildSwitchSharesExperienceWithBothEnteredPokemon() throws {
        let outgoing = pokemon("Bulbasaur"), incoming = pokemon("Squirtle")
        var battle = BattleState(wild: foe(), log: "")
        battle.localRandomState = 1
        var game = try game(roster: [outgoing, incoming], battle: battle)
        game.performLocalCommand(.switchGym(to: incoming.id))
        #expect(game.activeID == incoming.id)
        #expect(game.battle?.experienceParticipantIDs == Set([outgoing.id, incoming.id]))
        var awards: [BattleExperienceAward] = []
        game.performLocalCommand(.strike(slot: 0)) { if let award = $0.experienceAward { awards.append(award) } }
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
        game.performLocalCommand(.strike(slot: 0)) { if let award = $0.experienceAward { awards.append(award) } }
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
        game.performLocalCommand(.strike(slot: 0)) { if let award = $0.experienceAward { awards.append(award) } }
        #expect(game.message == "야생 포켓몬과의 배틀에서 승리했다!")
        #expect(game.pokemon[0].hp == 0)
        // Crossing a level boundary can split the bar into multiple presentation steps.
        #expect(Set(awards.map(\.pokemonID)) == [bench.id])
        #expect(awards.filter { $0.rawExperience > 0 }.map(\.rawExperience) == [48])
        var expectedBench = bench
        _ = expectedBench.grantBattleExperience(amount: 48)
        // The battle also gave effort values, which Tyrogue's evolution snapshot follows; the growth itself must match.
        expectedBench.progression.evolutionStats = game.pokemon[1].progression.evolutionStats
        #expect(game.pokemon[1].progression == expectedBench.progression)
        var fainted = active.progression
        fainted.friendship = fainted.friendship.map { $0 - 1 } // FAINT_SMALL
        #expect(game.pokemon[0].progression == fainted)
    }

    // HGSS UpdateMonCondition: faint -> EXP -> battle-over check, and only then end-of-turn damage.
    private func poisoned() -> GamePokemon {
        var pet = pokemon("Bulbasaur", level: 20)
        pet.status = .poison
        return pet
    }

    @Test func knockingOutAWildPokemonEndsTheBattleBeforePoisonDamage() throws {
        let active = poisoned()
        var battle = BattleState(wild: foe(), log: "")
        battle.localRandomState = 1
        var game = try game(roster: [active], battle: battle)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
        #expect(steps.contains { $0.experienceAward != nil })
        #expect(!steps.contains { $0.message.contains("독에 의해") })
        #expect(game.battle == nil)
        #expect(game.pokemon[0].hp == active.hp)
    }

    @Test func knockingOutTheLastTrainerPokemonWinsBeforePoisonDamage() throws {
        let active = poisoned()
        var battle = BattleState(wild: foe(), log: "")
        battle.localRandomState = 1
        battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [], opponentCount: 1)
        var game = try game(roster: [active], battle: battle)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
        #expect(steps.contains { $0.experienceAward != nil })
        #expect(!steps.contains { $0.message.contains("독에 의해") })
        #expect(game.battle == nil)
        #expect(game.pokemon[0].hp == active.hp)
    }

    @Test func knockingOutATrainerPokemonWithOthersLeftGrantsExperienceThenPoisonThenSendOut() throws {
        let active = poisoned()
        var battle = BattleState(wild: foe(), log: "")
        battle.localRandomState = 1
        battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [foe("Rattata")], opponentCount: 2)
        var game = try game(roster: [active], battle: battle)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
        let experience = try #require(steps.firstIndex { $0.experienceAward != nil })
        let poison = try #require(steps.firstIndex { $0.message.contains("독에 의해") })
        let sendOut = try #require(steps.firstIndex { $0.pokemonTransition?.kind == .sendOut })
        #expect(experience < poison && poison < sendOut)
        #expect(steps.filter { $0.message.contains("독에 의해") }.count == 1)
        #expect(game.pokemon[0].hp == active.hp - max(1, active.maxHP / 8))
        #expect(game.battle?.wild.name == "Rattata")
    }


    @Test func poisonFaintAfterTheExperienceReceiptAsksForTheNextPokemon() throws {
        var active = poisoned(); active.hp = 1
        let bench = pokemon("Squirtle")
        var battle = BattleState(wild: foe(), log: "")
        battle.localRandomState = 1
        battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [foe("Rattata")], opponentCount: 2)
        var game = try game(roster: [active, bench], battle: battle)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
        let experience = try #require(steps.firstIndex { $0.experienceAward != nil })
        let faint = try #require(steps.firstIndex { $0.faintedSideIsPlayer == true })
        #expect(experience < faint)
        #expect(game.pokemon[0].hp == 0)
        #expect(game.battle?.awaitsPlayerSwitch == true)
    }

    // UMC_STATE_RAMPAGE runs in the deferred end of turn, after the foe's faint page and the EXP receipt.
    @Test func aLastThrashThatKnocksOutATrainerPokemonConfusesAfterItsFaintPage() throws {
        var active = pokemon("Gyarados", level: 30)
        active.moves = [try #require(LocalMoveCatalog.data.moves.first { $0.moveId == 37 })]
        var battle = BattleState(wild: foe(), log: "")
        battle.localRandomState = 1
        battle.playerConditions = ["ability-entered": 1, "rampage-turns": 1, "locked-slot": 0, "locked-move": 37]
        battle.opponentConditions = ["ability-entered": 1]
        battle.gym = GymChallenge(gymId: "boulder", remainingOpponents: [foe("Rattata")], opponentCount: 2)
        var game = try game(roster: [active], battle: battle)
        var steps: [LocalBattleStep] = []
        game.performLocalCommand(.strike(slot: 0)) { steps.append($0) }
        let faint = try #require(steps.firstIndex { $0.faintedSideIsPlayer == false })
        let fatigue = try #require(steps.firstIndex { $0.message.contains("지쳐서 혼란에 빠졌다") })
        #expect(faint < fatigue)
        #expect(steps[fatigue].confusion == .init(isPlayer: true, phase: .inflicted))
        #expect(steps[fatigue].opponent.hp == 0)
    }

}
