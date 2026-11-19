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
}
