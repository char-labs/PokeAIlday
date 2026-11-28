import Foundation
import Testing
@testable import PetDomain

struct LinkBattleRecordTests {
    private func peer(_ name: String = "Gold", id: UUID = UUID()) -> TradeTrainer {
        TradeTrainer(TrainerProfile(name: name, appearance: .male, id: id))
    }
    private let now = Date(timeIntervalSince1970: 1_000)

    @Test func recordingTheSameBattleTwiceCountsOnce() {
        var game = TrainerGame()
        let id = UUID(), other = peer()
        let first = game.recordLinkBattle(id: id, peer: other, outcome: .win, at: now)
        let second = game.recordLinkBattle(id: id, peer: other, outcome: .win, at: now)
        #expect(first && !second)
        #expect(game.linkBattleRecords[other.id]?.wins == 1)
        #expect(game.unconfirmedLinkBattles.count == 1)
    }

    @Test func recordsAreKeptPerTrainerIDNotName() {
        var game = TrainerGame()
        _ = game.recordLinkBattle(id: UUID(), peer: peer(), outcome: .win, at: now)
        _ = game.recordLinkBattle(id: UUID(), peer: peer(), outcome: .win, at: now)
        #expect(game.linkBattleRecords.count == 2)
        #expect(game.linkBattleRecords.values.allSatisfy { $0.name == "Gold" && $0.wins == 1 })
    }

    @Test func retractRemovesOneResultAndTheUnconfirmedMark() {
        var game = TrainerGame()
        let id = UUID(), other = peer()
        _ = game.recordLinkBattle(id: id, peer: other, outcome: .loss, at: now)
        game.retractLinkBattle(id)
        #expect(game.linkBattleRecords[other.id]?.losses == 0)
        #expect(game.unconfirmedLinkBattles.isEmpty)
    }

    @Test func confirmKeepsTheResultAndRetractAfterwardDoesNothing() {
        var game = TrainerGame()
        let id = UUID(), other = peer()
        _ = game.recordLinkBattle(id: id, peer: other, outcome: .win, at: now)
        game.confirmLinkBattle(id)
        #expect(game.unconfirmedLinkBattles.isEmpty)
        game.retractLinkBattle(id)
        #expect(game.linkBattleRecords[other.id]?.wins == 1)
    }

    @Test func historyKeepsSixteenAndAnswersRecordedForOlder() {
        var game = TrainerGame()
        let other = peer(), first = UUID()
        _ = game.recordLinkBattle(id: first, peer: other, outcome: .win, at: now)
        for _ in 0..<16 { _ = game.recordLinkBattle(id: UUID(), peer: other, outcome: .win, at: now) }
        #expect(game.recentLinkBattleIDs.count == 16)
        #expect(!game.recentLinkBattleIDs.contains(first))
        #expect(game.hasRecordedLinkBattle(first))
    }

    @Test func totalsSumAllTrainersAndDrawsAreSeparate() {
        var game = TrainerGame()
        let a = peer("A"), b = peer("B")
        _ = game.recordLinkBattle(id: UUID(), peer: a, outcome: .win, at: now)
        _ = game.recordLinkBattle(id: UUID(), peer: b, outcome: .win, at: now)
        _ = game.recordLinkBattle(id: UUID(), peer: b, outcome: .loss, at: now)
        _ = game.recordLinkBattle(id: UUID(), peer: a, outcome: .draw, at: now)
        let totals = game.linkBattleTotals
        #expect(totals.wins == 2 && totals.losses == 1 && totals.draws == 1)
    }

    @Test func recordsRoundTripThroughTheSaveCoding() throws {
        var game = TrainerGame()
        let other = peer()
        _ = game.recordLinkBattle(id: UUID(), peer: other, outcome: .win, at: now)
        let back = try JSONDecoder().decode(TrainerGame.self, from: JSONEncoder().encode(game))
        #expect(back.linkBattleRecords == game.linkBattleRecords && back.recentLinkBattleIDs == game.recentLinkBattleIDs
            && back.unconfirmedLinkBattles == game.unconfirmedLinkBattles)
    }

    @Test func retractKeepsOlderBattlesAnsweredAsRecordedAndTheRetractedIDRefused() {
        var game = TrainerGame()
        let other = peer(), oldest = UUID(), last = UUID()
        _ = game.recordLinkBattle(id: oldest, peer: other, outcome: .win, at: now)
        for _ in 0..<15 { _ = game.recordLinkBattle(id: UUID(), peer: other, outcome: .win, at: now) }
        _ = game.recordLinkBattle(id: last, peer: other, outcome: .loss, at: now)
        #expect(!game.recentLinkBattleIDs.contains(oldest))
        game.retractLinkBattle(last)
        #expect(game.recentLinkBattleIDs.count == 16 && game.hasRecordedLinkBattle(oldest))
        let again = game.recordLinkBattle(id: last, peer: other, outcome: .loss, at: now)
        #expect(!again && game.linkBattleRecords[other.id]?.losses == 0)
    }

    @Test func theSaveStoreRejectsTooLongHistoryAndNegativeCounts() {
        var game = TrainerGame()
        #expect(LocalGameSaveStore.isLegal(game))
        game.recentLinkBattleIDs = (0..<17).map { _ in UUID() }
        #expect(!LocalGameSaveStore.isLegal(game))
        game.recentLinkBattleIDs = []
        game.linkBattleRecords[UUID()] = LinkBattleRecord(name: "Gold", wins: 0, losses: -1, draws: 0, lastBattleAt: now)
        #expect(!LocalGameSaveStore.isLegal(game))
    }
}
