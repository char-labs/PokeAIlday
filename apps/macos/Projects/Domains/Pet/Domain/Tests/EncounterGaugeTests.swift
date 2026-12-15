import Foundation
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
        let expected: Double = 36_090.0 / 54_000.0
        #expect(game.encounterProgress == expected)
        game.encounterXP = TrainerGame.localEncounterCredits
        game.encounterProgressRemainder = 0
        #expect(game.encounterProgress == 1)
    }

    @Test func shownProgressWaitsForTheCooldownAndReachesOneOnlyWhenTheEncounterCanAppear() {
        var game = TrainerGame()
        game.chooseLocalStarter("Bulbasaur", seed: 1)
        let resolved = Date(timeIntervalSince1970: 1_000_000)
        game.lastResolvedAt = resolved
        game.encounterXP = TrainerGame.localEncounterCredits
        #expect(game.encounterProgress(observedDesktopSeconds: 0, now: resolved.addingTimeInterval(90)) == 0.5)
        let createdEarly = game.createEncounterIfReady(now: resolved.addingTimeInterval(179))
        #expect(!createdEarly)
        #expect(game.encounterProgress(observedDesktopSeconds: 0, now: resolved.addingTimeInterval(180)) == 1)
        let createdAtOneHundredPercent = game.createEncounterIfReady(now: resolved.addingTimeInterval(180))
        #expect(createdAtOneHundredPercent)

        // The slower of the gauge and the cooldown decides what is shown.
        var tokenBound = TrainerGame()
        tokenBound.chooseLocalStarter("Bulbasaur", seed: 1)
        tokenBound.lastResolvedAt = resolved
        tokenBound.encounterXP = TrainerGame.localEncounterCredits / 4
        #expect(tokenBound.encounterProgress(observedDesktopSeconds: 0, now: resolved.addingTimeInterval(170)) == 0.25)
    }
}
