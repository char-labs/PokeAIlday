import Foundation
import Testing
@testable import PetDomain

struct BattleExperienceProgressTests {
    @Test func originalRawRewardCrossesLevelThresholdWithoutChangingTheHundredPointScale() throws {
        let result = try #require(BattleExperienceProgress.applying(amount:52,species:"Bulbasaur",level:5,
            normalizedExperience:500,previous:nil))
        #expect(result.normalizedExperience == 614)
        #expect(result.progress.level == 6 && result.progress.rawWithinLevel == 8)
        #expect(result.progress.levelSpan == 57 && result.progress.growthRate == "MEDIUM_SLOW")
    }
    @Test func singleRawPointGrantsRetainCarryAndEqualOneLargeGrantAcrossLevels() throws {
        let bulk = try #require(BattleExperienceProgress.applying(amount:200,species:"Pikachu",level:5,
            normalizedExperience:500,previous:nil))
        var previous: BattleExperienceProgress?
        var level = 5, normalized = 500
        for _ in 0..<200 {
            let step = try #require(BattleExperienceProgress.applying(amount:1,species:"Pikachu",level:level,
                normalizedExperience:normalized,previous:previous))
            level = step.progress.level; normalized = step.normalizedExperience; previous = step.progress
        }
        #expect(normalized == bulk.normalizedExperience && previous == bulk.progress)
    }
    @Test func changedTokenSnapshotResynchronizesWithoutLosingVisibleTokenExperience() throws {
        let previous = try #require(BattleExperienceProgress.applying(amount:52,species:"Bulbasaur",level:5,
            normalizedExperience:500,previous:nil)).progress
        let afterTokens = try #require(BattleExperienceProgress.applying(amount:1,species:"Bulbasaur",level:6,
            normalizedExperience:640,previous:previous))
        #expect(afterTokens.normalizedExperience >= 640 && afterTokens.progress.rawWithinLevel == 23)
        let lowSpan = try #require(BattleExperienceProgress.applying(amount:1,species:"Bulbasaur",level:5,
            normalizedExperience:551,previous:previous))
        #expect(lowSpan.normalizedExperience >= 551)
    }
    @Test func sameGrowthEvolutionRetainsExactCarryAndDifferentGrowthResynchronizes() throws {
        let previous = try #require(BattleExperienceProgress.applying(amount:52,species:"Bulbasaur",level:5,
            normalizedExperience:500,previous:nil)).progress
        let evolved = try #require(BattleExperienceProgress.applying(amount:1,species:"Ivysaur",level:6,
            normalizedExperience:614,previous:previous))
        #expect(evolved.progress.rawWithinLevel == 9 && evolved.normalizedExperience == 615)
        let changed = try #require(BattleExperienceProgress.applying(amount:1,species:"Pikachu",level:6,
            normalizedExperience:614,previous:previous))
        #expect(changed.progress.growthRate == "MEDIUM_FAST" && changed.progress.rawWithinLevel == 18)
    }
    @Test func carryRoundTripsAndAbsentOldCarryStartsFromVisibleProgress() throws {
        let result = try #require(BattleExperienceProgress.applying(amount:1,species:"Pikachu",level:50,
            normalizedExperience:5050,previous:nil))
        let restored = try JSONDecoder().decode(BattleExperienceProgress.self,from:JSONEncoder().encode(result.progress))
        #expect(restored == result.progress)
        struct OldSave: Decodable { let battleExperienceProgress: BattleExperienceProgress? }
        #expect(try JSONDecoder().decode(OldSave.self,from:Data("{}".utf8)).battleExperienceProgress == nil)
        #expect(result.normalizedExperience >= 5050)
    }
    @Test func levelCapDiscardsOverflowAndInvalidCatalogNeverInventsAThreshold() throws {
        let result = try #require(BattleExperienceProgress.applying(amount:Int.max,species:"Mewtwo",level:99,
            normalizedExperience:9999,previous:nil))
        #expect(result.normalizedExperience == 10_000 && result.progress.level == 100)
        #expect(result.progress.rawWithinLevel == 0 && result.progress.levelSpan == 0)
        #expect(BattleExperienceProgress.applying(amount:1,species:"Pikachu",level:100,normalizedExperience:10000,previous:nil)?.normalizedExperience == 10000)
        #expect(BattleExperienceProgress.applying(amount:1,species:"MissingNo",level:5,normalizedExperience:500,previous:nil) == nil)
        #expect(BattleExperienceProgress.applying(amount:0,species:"Pikachu",level:5,normalizedExperience:500,previous:nil) == nil)
    }
}
