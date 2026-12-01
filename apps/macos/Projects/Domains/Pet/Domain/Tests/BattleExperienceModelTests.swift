import Foundation
import Testing
@testable import PetDomain

struct BattleExperienceModelTests {
    @Test func gastlySummaryCountsTokensAndBattleRewardsInTheSameUnits() throws {
        var pet = PetProgression(profile: PetProfile(speciesName: "Gastly", level: 23, experience: 2344))
        let start = try #require(pet.experienceOnGrowthCurve)
        let table = try #require(BattleExperienceCatalog.definition.growthTables["MEDIUM_SLOW"])
        #expect(start.total + start.toNextLevel == table[24])
        #expect(start.toNextLevel > 56)
        _ = pet.applyBattleExperience(7)
        let afterBattle = try #require(pet.experienceOnGrowthCurve)
        #expect(afterBattle.total == start.total + 7)
        _ = pet.applyTokenDelta(40 * 23 * 23)
        let afterTokens = try #require(pet.experienceOnGrowthCurve)
        #expect(afterTokens.total > afterBattle.total)
        #expect(afterTokens.total + afterTokens.toNextLevel == table[24])
        _ = pet.applyBattleExperience(afterTokens.toNextLevel)
        #expect(pet.profile.level == 24 && pet.experienceOnGrowthCurve?.total == table[24])
    }

    @Test func representativeTokenGrowthSurvivesReloadAndRepeatedUsageReading() throws {
        var game = TrainerGame()
        game.chooseStarter("Charmander")
        _ = game.applyTokens(0)
        let start = try #require(game.active?.progression.experienceOnGrowthCurve)
        _ = game.applyTokens(50_000)
        let earned = try #require(game.active?.progression.experienceOnGrowthCurve)
        #expect(earned.total - start.total == 22)
        #expect(start.toNextLevel - earned.toNextLevel == 22)
        var restored = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        _ = restored.applyTokens(50_000)
        #expect(restored.active?.progression.experienceOnGrowthCurve?.total == earned.total)
    }

    @Test func rawBattleCarryPersistsWithoutChangingTokenGrowthMath() throws {
        var progression = PetProgression(profile:PetProfile(speciesName:"Bulbasaur",level:5,experience:500))
        let initialAward = progression.applyBattleExperience(52)
        #expect(initialAward == 52)
        #expect(progression.profile.level == 6 && progression.profile.experience == 614)
        #expect(progression.battleExperienceProgress?.rawWithinLevel == 8)
        var control = PetProgression(profile:progression.profile)
        let events = progression.applyTokenDelta(100_000)
        let controlEvents = control.applyTokenDelta(100_000)
        #expect(progression.profile == control.profile && events == controlEvents)
        let afterTokens = progression.profile.experience
        let nextAward = progression.applyBattleExperience(1)
        #expect(nextAward == 1)
        #expect(progression.profile.experience >= afterTokens)
        let restored = try JSONDecoder().decode(PetProgression.self,from:JSONEncoder().encode(progression))
        #expect(restored == progression)
    }
    @Test func pendingEvolutionKeepsFirstDecisionWithoutFreezingLaterBattleLevels() throws {
        var progression = PetProgression(profile:PetProfile(speciesName:"Bulbasaur",level:15,experience:1500))
        progression.enqueueLevelUps(through:18)
        _ = progression.advanceUntilDecision()
        let firstDecision = try #require(progression.pendingEvolution)
        #expect(firstDecision.level == 16 && progression.profile.level == 16)
        let award = progression.applyBattleExperience(10_000)
        #expect(award == 10_000)
        #expect(progression.profile.level > 18 && progression.profile.speciesName == "Bulbasaur")
        #expect(progression.pendingEvolution == firstDecision)
        #expect(progression.battleExperienceProgress?.level == progression.profile.level)
    }
    @Test func recipientLevelsRefreshStatsPreserveDamageIvsNaturePpAndQueueLearning() throws {
        var pokemon = GamePokemon(species:"Bulbasaur",level:5)
        var random = LocalBattleRandom(state:0)
        pokemon.refreshLocalStats(random:&random,initialIVs:[0,1,2,3,4,5],initialNature:"hardy")
        let original = try #require(pokemon.serverStats)
        let maxBefore = pokemon.maxHP
        pokemon.hp = maxBefore - 3
        pokemon.moves[0].pp -= 1
        let firstMove = pokemon.moves[0]
        let granted = pokemon.grantBattleExperience(amount:101)
        let award = try #require(granted)
        #expect(award.pokemonID == pokemon.id && award.rawExperience == 101)
        #expect(award.initialLevel == 5 && award.finalLevel == 7)
        #expect(award.initialNormalizedExperience == 500 && award.finalNormalizedExperience == 700)
        #expect(pokemon.serverStats?.ivs == original.ivs && pokemon.serverStats?.nature == original.nature)
        #expect(pokemon.hp == pokemon.maxHP - 3 && pokemon.maxHP > maxBefore)
        #expect(pokemon.moves[0] == firstMove)
        #expect(pokemon.learning?.pending.contains(where: { $0.moveId == 73 }) == true)
    }
    @Test func faintedOrMaximumLevelRecipientsReceiveNoRawAward() {
        var fainted = GamePokemon(species:"Pikachu",level:5)
        fainted.hp = 0
        let before = fainted
        let faintedAward = fainted.grantBattleExperience(amount:52)
        #expect(faintedAward == nil && fainted == before)
        var maximum = GamePokemon(species:"Pikachu",level:100)
        let maximumAward = maximum.grantBattleExperience(amount:52)
        #expect(maximumAward == nil)
        #expect(maximum.progression.profile.level == 100 && maximum.progression.profile.experience == 10_000)
    }
    @Test func oldProgressionAndBattleSavesDecodeWithoutNewExperienceFields() throws {
        var progression = PetProgression(profile:PetProfile(speciesName:"Pikachu",level:5,experience:500))
        _ = progression.applyBattleExperience(1)
        var object = try #require(JSONSerialization.jsonObject(with:JSONEncoder().encode(progression)) as? [String:Any])
        object.removeValue(forKey:"battleExperienceProgress")
        let oldProgression = try JSONDecoder().decode(PetProgression.self,from:JSONSerialization.data(withJSONObject:object))
        #expect(oldProgression.profile == progression.profile && oldProgression.battleExperienceProgress == nil)
        var battle = BattleState(wild:GamePokemon(species:"Geodude"),log:"test")
        let participant = UUID(), defeated = UUID()
        battle.experienceParticipantIDs = [participant]; battle.experienceAwardedOpponentIDs = [defeated]
        #expect(try JSONDecoder().decode(BattleState.self,from:JSONEncoder().encode(battle)) == battle)
        var oldBattle = try #require(JSONSerialization.jsonObject(with:JSONEncoder().encode(battle)) as? [String:Any])
        oldBattle.removeValue(forKey:"experienceParticipantIDs"); oldBattle.removeValue(forKey:"experienceAwardedOpponentIDs")
        let restored = try JSONDecoder().decode(BattleState.self,from:JSONSerialization.data(withJSONObject:oldBattle))
        #expect(restored.experienceParticipantIDs == nil && restored.experienceAwardedOpponentIDs == nil)
    }
    @Test func experienceDialogueStepCarriesTypedAwardAndExistingStepsDefaultToNone() throws {
        var pokemon = GamePokemon(species:"Bulbasaur")
        let opponent = GamePokemon(species:"Geodude")
        let granted = pokemon.grantBattleExperience(amount:52)
        let award = try #require(granted)
        let step = LocalBattleStep(player:pokemon,opponent:opponent,message:"test",experienceAward:award)
        #expect(step.experienceAward == award)
        #expect(LocalBattleStep(player:pokemon,opponent:opponent,message:"test").experienceAward == nil)
    }
}
