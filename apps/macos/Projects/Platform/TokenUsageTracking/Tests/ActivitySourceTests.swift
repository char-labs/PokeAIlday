import Foundation
import PetDomain
import Testing
@testable import TokenUsageTracking

struct ActivitySourceTests {
    private func codex(_ total: Int) -> String {
        "{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":\(total),\"cached_input_tokens\":0,\"output_tokens\":0}}}}\n"
    }

    private let metadata = "{\"type\":\"session_meta\",\"payload\":{\"id\":\"original-session-uuid\"}}\n"

    private func append(_ text: String, to file: URL) throws {
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    @Test func codexSourceKeysSurvivePathChangesAndCopiedLogsDeduplicate() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let firstRoot = root.appending(path: "mac-a"), secondRoot = root.appending(path: "mac-b")
        try FileManager.default.createDirectory(at: firstRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondRoot, withIntermediateDirectories: true)
        let firstFile = firstRoot.appending(path: "one.jsonl"), secondFile = secondRoot.appending(path: "renamed.jsonl")
        try (metadata + codex(699)).write(to: firstFile, atomically: true, encoding: .utf8)
        try FileManager.default.copyItem(at: firstFile, to: secondFile)
        let first = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: firstRoot)
        let second = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: secondRoot)
        let original = first.readObservation().activitySources
        #expect(original.count == 1)
        #expect(original == second.readObservation().activitySources)
        #expect(original[0].sourceKey.count == 64)
        #expect(original[0].totalCredits == 6)
        #expect(!original[0].requiresBaseline)
        try FileManager.default.copyItem(at: secondFile, to: firstRoot.appending(path: "copy.jsonl"))
        #expect(first.readObservation().activitySources == original)
        try append(codex(700), to: firstFile)
        #expect(first.readObservation().activitySources[0].totalCredits == 7)
        #expect(first.readObservation().activitySources[0].totalCredits == 7)
    }

    @Test func claudeMessageIdentityDeduplicatesCopiesAndRetainsSubCreditRemainder() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "session.jsonl")
        let one = "{\"type\":\"assistant\",\"sessionId\":\"same-session\",\"message\":{\"id\":\"msg-1\",\"usage\":{\"input_tokens\":50,\"output_tokens\":0}}}\n"
        let two = "{\"type\":\"assistant\",\"sessionId\":\"same-session\",\"message\":{\"id\":\"msg-2\",\"usage\":{\"input_tokens\":49,\"output_tokens\":0}}}\n"
        try (one + two).write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.copyItem(at: file, to: root.appending(path: "copy.jsonl"))
        let reader = LocalTokenUsageReader(claudeRoot: root, codexRoot: root.appending(path: "none"))
        #expect(reader.readObservation().activitySources[0].totalCredits == 0)
        try append(two.replacingOccurrences(of: "49", with: "50"), to: file)
        #expect(reader.readObservation().activitySources[0].totalCredits == 1)
        try append(one, to: file)
        #expect(reader.readObservation().activitySources[0].totalCredits == 1)
    }

    @Test func replacementIsBaselineOnlyAndRestartDoesNotResetKnownCursor() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "session.jsonl")
        try (metadata + codex(100)).write(to: file, atomically: true, encoding: .utf8)
        let reader = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: root)
        let account = UUID()
        let outboxURL = root.appending(path: "outbox.json")
        let queue = try ActivityOutbox(fileURL: outboxURL)
        try queue.observe(accountId: account, sources: reader.readObservation().activitySources, epochId: "round")
        try (metadata + codex(500)).write(to: file, atomically: true, encoding: .utf8)
        let replaced = reader.readObservation()
        #expect(replaced.newlyObservedTokens == 0)
        #expect(replaced.activitySources[0].requiresBaseline)
        #expect(try queue.observe(accountId: account, sources: replaced.activitySources, epochId: "round") == 0)
        try append(codex(600), to: file)
        let restartedReader = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: root)
        let restartedQueue = try ActivityOutbox(fileURL: outboxURL)
        let resumed = restartedReader.readObservation().activitySources
        #expect(!resumed[0].requiresBaseline)
        #expect(try restartedQueue.observe(accountId: account, sources: resumed, epochId: "round") == 1)
    }

    @Test func recordsWithoutStableIdentityStayLocalOnly() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try codex(999).write(to: root.appending(path: "anonymous.jsonl"), atomically: true, encoding: .utf8)
        let observation = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: root).readObservation()
        #expect(observation.snapshot.codexTokens == 999)
        #expect(observation.activitySources.isEmpty)
    }

    @Test func aSessionCreatedAfterCollectionStartsAwardsItsFirstCompletionButCopiedHistoryDoesNot() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let started = Date(timeIntervalSince1970: 1_735_689_600) // 2025-01-01 UTC
        let reader = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: root, collectionStartedAt: started)
        let queue = try ActivityOutbox(fileURL: root.appending(path: "activity.json"))
        let account = UUID()
        try queue.observe(accountId: account, sources: reader.readObservation().activitySources, epochId: "epoch")
        let fresh = codex(700).replacingOccurrences(of: "{\"type\"", with: "{\"timestamp\":\"2025-01-02T00:00:00.123Z\",\"type\"", range: codex(700).range(of: "{\"type\""))
        try (metadata + fresh).write(to: root.appending(path: "fresh.jsonl"), atomically: true, encoding: .utf8)
        let observation = reader.readObservation()
        #expect(observation.activitySources[0].allowsInitialCredits)
        #expect(try queue.observe(accountId: account, sources: observation.activitySources, epochId: "epoch") == 7)
        #expect(queue.pendingBatches(accountId: account)[0].activities[0].startCredit == 0)
        let historical = codex(99_900).replacingOccurrences(of: "{\"type\"", with: "{\"timestamp\":\"2024-12-31T00:00:00Z\",\"type\"", range: codex(99_900).range(of: "{\"type\""))
        try (metadata.replacingOccurrences(of: "original-session-uuid", with: "old-copied-session") + historical)
            .write(to: root.appending(path: "copied-history.jsonl"), atomically: true, encoding: .utf8)
        let later = reader.readObservation()
        #expect(later.activitySources.filter(\.allowsInitialCredits).count == 1)
        #expect(try queue.observe(accountId: account, sources: later.activitySources, epochId: "epoch") == 0)
        let restarted = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: root, collectionStartedAt: started)
        #expect(restarted.readObservation().activitySources.allSatisfy { !$0.allowsInitialCredits })
    }
}
