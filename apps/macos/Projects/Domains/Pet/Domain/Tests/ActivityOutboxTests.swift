import Foundation
import Testing
@testable import PetDomain

struct ActivityOutboxTests {
    private let source = String(repeating: "a", count: 64)

    private func snapshot(_ credits: Int64, reset: Bool = false) -> ActivitySourceSnapshot {
        ActivitySourceSnapshot(sourceKey: source, totalCredits: credits, requiresBaseline: reset)
    }

    @Test func baselineRestartRetryAndAcknowledgementAreDurable() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "activity.json")
        let account = UUID()
        let outbox = try ActivityOutbox(fileURL: file)
        #expect(try outbox.observe(accountId: account, sources: [snapshot(10)], epochId: "first") == 0)
        #expect(try outbox.observe(accountId: account, sources: [snapshot(13)], epochId: "first") == 3)
        let original = outbox.pendingBatches(accountId: account)
        #expect(original.count == 1)
        #expect(original[0].activities[0].startCredit == 10)
        #expect(original[0].activities[0].endCredit == 13)
        let restarted = try ActivityOutbox(fileURL: file)
        #expect(restarted.pendingBatches(accountId: account) == original)
        #expect(try restarted.observe(accountId: account, sources: [snapshot(13)], epochId: "next") == 0)
        #expect(restarted.pendingBatches(accountId: account) == original)
        try restarted.acknowledge(accountId: UUID(), batchId: original[0].batchId)
        #expect(restarted.pendingBatches(accountId: account) == original)
        try restarted.acknowledge(accountId: account, batchId: original[0].batchId)
        #expect(try ActivityOutbox(fileURL: file).pendingBatches(accountId: account).isEmpty)
        #expect(try restarted.observe(accountId: account, sources: [snapshot(15)], epochId: "next") == 2)
        #expect(restarted.pendingBatches(accountId: account).first?.epochId == "next")
    }

    @Test func accountSwitchAndLogoutBaselineWithoutSendingAnotherAccountsActivity() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let outbox = try ActivityOutbox(fileURL: directory.appending(path: "activity.json"))
        let first = UUID(), second = UUID()
        try outbox.observe(accountId: first, sources: [snapshot(10)], epochId: "a")
        try outbox.observe(accountId: first, sources: [snapshot(11)], epochId: "a")
        let firstPending = outbox.pendingBatches(accountId: first)
        #expect(try outbox.observe(accountId: second, sources: [snapshot(11)], epochId: "b") == 0)
        #expect(outbox.pendingBatches(accountId: second).isEmpty)
        #expect(try outbox.observe(accountId: second, sources: [snapshot(14)], epochId: "b") == 3)
        #expect(try outbox.observe(accountId: first, sources: [snapshot(14)], epochId: "a") == 0)
        #expect(outbox.pendingBatches(accountId: first) == firstPending)
        #expect(try outbox.observe(accountId: first, sources: [snapshot(15)], epochId: "a") == 1)
        try outbox.suspendCollection()
        #expect(try outbox.observe(accountId: first, sources: [snapshot(20)], epochId: "a") == 0)
        #expect(outbox.pendingBatches(accountId: second).flatMap(\.activities).first?.startCredit == 11)
        #expect(outbox.pendingBatches(accountId: second).flatMap(\.activities).first?.endCredit == 14)
    }

    @Test func unknownSourcesAndRewrittenHistoryAdvanceBaselineWithoutBackfill() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let outbox = try ActivityOutbox(fileURL: directory.appending(path: "activity.json"))
        let account = UUID()
        try outbox.observe(accountId: account, sources: [snapshot(10)], epochId: nil)
        #expect(try outbox.observe(accountId: account, sources: [snapshot(100, reset: true)], epochId: nil) == 0)
        #expect(try outbox.observe(accountId: account, sources: [snapshot(102)], epochId: nil) == 2)
        #expect(try outbox.observe(accountId: account, sources: [snapshot(2, reset: true)], epochId: nil) == 0)
        #expect(try outbox.observe(accountId: account, sources: [snapshot(103)], epochId: nil) == 1)
        let unknown = ActivitySourceSnapshot(sourceKey: String(repeating: "b", count: 64), totalCredits: 999)
        #expect(try outbox.observe(accountId: account, sources: [snapshot(103), unknown], epochId: nil) == 0)
        #expect(outbox.pendingBatches(accountId: account).allSatisfy { $0.epochId == nil })
    }

    @Test func duplicateCopiesCoalesceAndBatchesRespectWireLimit() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let outbox = try ActivityOutbox(fileURL: directory.appending(path: "activity.json"))
        let account = UUID()
        let sources = (0..<101).map { ActivitySourceSnapshot(sourceKey: String(format: "%064x", $0), totalCredits: 0) }
        try outbox.observe(accountId: account, sources: sources, epochId: "epoch")
        let updated = sources.map { ActivitySourceSnapshot(sourceKey: $0.sourceKey, totalCredits: 1) }
        #expect(try outbox.observe(accountId: account, sources: updated + updated, epochId: "epoch") == 101)
        let batches = outbox.pendingBatches(accountId: account)
        #expect(batches.map { $0.activities.count } == [100, 1])
        #expect(Set(batches.flatMap(\.activities).map(\.eventId)).count == 101)
        let payload = String(decoding: try JSONEncoder().encode(batches[0]), as: UTF8.self)
        #expect(!payload.contains("totalCredits"))
        #expect(!payload.contains("tokens"))
        #expect(!payload.contains("path"))
    }

    @Test func failedAtomicWriteDoesNotAdvanceInMemoryCursor() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "activity.json")
        let outbox = try ActivityOutbox(fileURL: file)
        let account = UUID()
        try outbox.observe(accountId: account, sources: [snapshot(10)], epochId: "a")
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        #expect(throws: (any Error).self) {
            try outbox.observe(accountId: account, sources: [snapshot(11)], epochId: "a")
        }
        #expect(outbox.pendingBatches(accountId: account).isEmpty)
        try FileManager.default.removeItem(at: file)
        #expect(try outbox.observe(accountId: account, sources: [snapshot(11)], epochId: "a") == 1)
    }

    @Test func corruptedStoreIsNotSilentlyReplaced() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "activity.json")
        try Data("invalid".utf8).write(to: file)
        #expect(throws: (any Error).self) { try ActivityOutbox(fileURL: file) }
        #expect(try Data(contentsOf: file) == Data("invalid".utf8))
    }

    @Test func freshSourcesStartAtZeroOnlyAfterAnAccountHasEstablishedItsBaseline() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let outbox = try ActivityOutbox(fileURL: directory.appending(path: "activity.json"))
        let first = UUID(), second = UUID()
        let fresh = ActivitySourceSnapshot(sourceKey: source, totalCredits: 7, allowsInitialCredits: true)
        #expect(try outbox.observe(accountId: first, sources: [], epochId: "a") == 0)
        #expect(try outbox.observe(accountId: first, sources: [fresh], epochId: "a") == 7)
        #expect(try outbox.observe(accountId: second, sources: [fresh], epochId: "b") == 0)
        #expect(outbox.pendingBatches(accountId: second).isEmpty)
        #expect(try outbox.observe(accountId: second, sources: [fresh], epochId: "b") == 0)
        #expect(outbox.pendingBatches(accountId: first)[0].activities[0].startCredit == 0)
    }

    @Test func largeOfflineIntervalsSplitWithinServerCreditRangeLimit() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let outbox = try ActivityOutbox(fileURL: directory.appending(path: "activity.json"))
        let account = UUID()
        try outbox.observe(accountId: account, sources: [snapshot(0)], epochId: "epoch")
        #expect(try outbox.observe(accountId: account, sources: [snapshot(2_000_005)], epochId: "epoch") == 2_000_005)
        let ranges = outbox.pendingBatches(accountId: account).flatMap(\.activities)
        #expect(ranges.map(\.startCredit) == [0, 1_000_000, 2_000_000])
        #expect(ranges.map(\.endCredit) == [1_000_000, 2_000_000, 2_000_005])
        #expect(ranges.reduce(Int64(0)) { $0 + $1.endCredit - $1.startCredit } == 2_000_005)
        #expect(outbox.pendingBatches(accountId: account).allSatisfy { $0.activities.count <= 100 && $0.epochId == "epoch" })
    }

    @Test func activityMetadataRoundTripsAndPreviewNeverCreatesEncounter() throws {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        var game = TrainerGame()
        game.chooseStarter("Bulbasaur")
        let encoded = try encoder.encode(game)
        var state = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        state["activitySyncVersion"] = 1
        state["encounterEpochId"] = "round-2"
        state["activityRemainder"] = 99
        state["battleControlDeviceId"] = "mac-a"
        state["battleControlGeneration"] = 3
        state["encounterNotificationClaimed"] = true
        let active = try decoder.decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: state))
        #expect(try decoder.decode(TrainerGame.self, from: encoder.encode(active)) == active)
        #expect(active.activitySyncVersion == 1)
        #expect(active.battleControlGeneration == 3)
        #expect(active.activityRemainder == 99)
        #expect(active.encounterNotificationClaimed)
        let preview = active.activityPreview(credits: 100)
        #expect(preview.active!.progression.profile.experience > active.active!.progression.profile.experience)
        #expect(preview.pendingEncounter == nil)
        #expect(preview.encounterXP == active.encounterXP)
        #expect(try decoder.decode(TrainerGame.self, from: encoder.encode(active)) == active)
    }
    @Test func updateCheckpointPreservesPendingBatchesAndReportsWriteFailure() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "activity.json")
        let outbox = try ActivityOutbox(fileURL: file)
        try outbox.checkpoint()
        let account = UUID()
        try outbox.observe(accountId: account, sources: [snapshot(10)], epochId: "epoch")
        try outbox.observe(accountId: account, sources: [snapshot(15)], epochId: "epoch")
        let pending = outbox.pendingBatches(accountId: account)
        try outbox.checkpoint()
        #expect(try ActivityOutbox(fileURL: file).pendingBatches(accountId: account) == pending)
        try FileManager.default.removeItem(at: directory)
        try Data("blocks-directory".utf8).write(to: directory)
        #expect(throws: (any Error).self) { try outbox.checkpoint() }
        #expect(outbox.pendingBatches(accountId: account) == pending)
    }

}
