import Testing
@testable import PetDomain

struct PetProgressionTests {
    @Test func awardsOneExperienceForEachThousandNewTokens() {
        var progression = PetProgression(profile: PetProfile(speciesName: "Pikachu", level: 5, experience: 500))

        let events = progression.applyTokenDelta(100_000)

        #expect(progression.profile.experience == 600)
        #expect(progression.profile.level == 6)
        #expect(events.contains(.leveledUp(to: 6)))
    }

    @Test func cancellationDefersEvolutionUntilTheNextNewLevelUpBatch() {
        var progression = PetProgression(
            profile: PetProfile(speciesName: "Charmeleon", level: 35, experience: 3_500)
        )

        progression.enqueueLevelUps(through: 38)
        _ = progression.advanceUntilDecision()

        #expect(progression.pendingEvolution?.targetSpeciesName == "Charizard")

        _ = progression.cancelPendingEvolution()

        #expect(progression.profile.speciesName == "Charmeleon")
        #expect(progression.profile.level == 38)
        #expect(!progression.learnedMoves.contains("Wing Attack"))

        progression.enqueueLevelUps(through: 39)
        _ = progression.advanceUntilDecision()

        #expect(progression.pendingEvolution?.targetSpeciesName == "Charizard")
    }

    @Test func acceptingEvolutionLearnsTheEvolvedSpeciesMoveAtThatLevel() {
        var progression = PetProgression(
            profile: PetProfile(speciesName: "Charmeleon", level: 35, experience: 3_500)
        )

        progression.enqueueLevelUps(through: 36)
        _ = progression.advanceUntilDecision()
        let events = progression.acceptPendingEvolution()

        #expect(progression.profile.speciesName == "Charizard")
        #expect(progression.learnedMoves == ["Wing Attack"])
        #expect(events.contains(.evolved(from: "Charmeleon", to: "Charizard", atLevel: 36)))
        #expect(events.contains(.learnedMove("Wing Attack", atLevel: 36)))
    }

    @Test func usesTheKantoLevelEvolutionTable() {
        var progression = PetProgression(
            profile: PetProfile(speciesName: "Bulbasaur", level: 15, experience: 1_500)
        )

        progression.enqueueLevelUps(through: 16)
        let events = progression.advanceUntilDecision()

        #expect(progression.pendingEvolution?.targetSpeciesName == "Ivysaur")
        #expect(events.contains(.evolutionAvailable(.init(sourceSpeciesName: "Bulbasaur", targetSpeciesName: "Ivysaur", level: 16))))
    }

    @Test func levelOneHundredReceivesNoTokenOrDesktopExperience() {
        var progression = PetProgression(profile: PetProfile(speciesName: "Pikachu", level: 99, experience: 9_990))
        _ = progression.applyTokenDelta(100_000_000)
        #expect(progression.profile.level == 100 && progression.profile.experience == 10_000)

        let before = progression
        #expect(progression.applyTokenDelta(100_000_000).isEmpty)
        progression.applyLocalExperience(60)
        #expect(progression.applyBattleExperience(52) == nil)
        #expect(progression == before)
    }
}
