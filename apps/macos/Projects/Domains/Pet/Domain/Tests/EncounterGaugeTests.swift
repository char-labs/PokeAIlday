import Testing
@testable import PetDomain

struct EncounterGaugeTests {
    @Test func fullThresholdFillsTheGauge() {
        let result = EncounterGauge.advance(credits: 0, remainder: 0, gainedUnits: 400 * 180, thresholdCredits: 400)
        #expect(result.credits == 400 && result.remainder == 0)
    }

    @Test func overflowStopsAtTheThreshold() {
        let result = EncounterGauge.advance(credits: 399, remainder: 100, gainedUnits: 10_000, thresholdCredits: 400)
        #expect(result.credits == 400 && result.remainder == 0)
    }

    @Test func remainderCarriesIntoTheNextCredit() {
        let result = EncounterGauge.advance(credits: 1, remainder: 179, gainedUnits: 1, thresholdCredits: 400)
        #expect(result.credits == 2 && result.remainder == 0)
    }

    @Test func progressCountsCreditsAndRemainderAgainstTheLocalThreshold() {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        #expect(game.encounterProgress == 0)
        game.encounterXP = 200
        game.encounterProgressRemainder = 90
        let expected: Double = 36_090.0 / 72_000.0
        #expect(game.encounterProgress == expected)
        game.encounterXP = 400
        game.encounterProgressRemainder = 0
        #expect(game.encounterProgress == 1)
    }
}
