import Testing
@testable import PetDomain

struct PetProgressionTests {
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
}
