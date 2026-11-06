import Foundation
import Testing
@testable import TokenUsageTracking

struct LocalTokenUsageReaderTests {
    @Test func largeUnfinishedRecordIsCompletedWithoutDiscardingUsageOrReplayingBytes() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "large.jsonl")
        let prefix = #"{"type":"assistant","sessionId":"large","message":{"id":"message","content":""#
        let partial = Data((prefix + String(repeating: "x", count: 8 * 1_024 * 1_024)).utf8)
        try partial.write(to: file)
        let reader = LocalTokenUsageReader(claudeRoot: root, codexRoot: root.appending(path: "none"))
        #expect(reader.readSnapshot().claudeTokens == 0)
        #expect(reader.readSnapshot().claudeTokens == 0)
        #expect(reader.bytesRead == partial.count)
        let suffix = Data(#"","usage":{"input_tokens":100,"output_tokens":25}}}"#.utf8)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: suffix)
        try handle.write(contentsOf: Data([10]))
        try handle.close()
        let completed = reader.readObservation()
        #expect(completed.snapshot.claudeTokens == 125)
        #expect(completed.activitySources.first?.totalCredits == 1)
        #expect(reader.bytesRead == partial.count + suffix.count + 1)
        #expect(reader.readObservation().newlyObservedTokens == 0)
    }

    @Test func codexCumulativeEventsExcludeCacheAndRepeatedSnapshots() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let record = "{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":1000,\"cached_input_tokens\":900,\"output_tokens\":10}}}}\n"
        let file = root.appending(path: "session.jsonl")
        try (record + record).write(to: file, atomically: true, encoding: .utf8)
        let reader = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: root)
        #expect(reader.readSnapshot().codexTokens == 110)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(record.utf8))
        try handle.close()
        #expect(reader.readObservation().newlyObservedTokens == 0)
        #expect(reader.readSnapshot().codexTokens == 110)
    }
    @Test func aggregatesClaudeAndCodexUsageWithoutReadingUnknownRecords() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let claudeRoot = root.appending(path: "claude")
        let codexRoot = root.appending(path: "codex")
        defer { try? FileManager.default.removeItem(at: root) }

        try FileManager.default.createDirectory(at: claudeRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: codexRoot, withIntermediateDirectories: true)
        try """
        {"type":"assistant","message":{"usage":{"input_tokens":10,"output_tokens":20,"cache_read_input_tokens":30,"cache_creation_input_tokens":40}}}
        {"type":"user","message":{"content":"ignored"}}
        """.write(to: claudeRoot.appending(path: "session.jsonl"), atomically: true, encoding: .utf8)
        try """
        {"type":"token_usage_record","payload":{"usage":{"total_tokens":250}}}
        {"type":"event_msg","payload":{"thread_token_usage":{"total_tokens":999}}}
        """.write(to: codexRoot.appending(path: "session.jsonl"), atomically: true, encoding: .utf8)

        let snapshot = LocalTokenUsageReader(claudeRoot: claudeRoot, codexRoot: codexRoot).readSnapshot()

        #expect(snapshot.claudeTokens == 30)
        #expect(snapshot.codexTokens == 250)
    }

    @Test func readsOnlyAppendedBytesAfterInitialSnapshot() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "session.jsonl")
        let first = """
        {"type":"token_usage_record","payload":{"usage":{"total_tokens":10}}}

        """
        try first.write(to: file, atomically: true, encoding: .utf8)

        let reader = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: root)
        #expect(reader.readSnapshot().codexTokens == 10)
        #expect(reader.bytesRead == first.utf8.count)
        #expect(reader.readSnapshot().codexTokens == 10)
        #expect(reader.bytesRead == first.utf8.count)

        let appended = """
        {"type":"token_usage_record","payload":{"usage":{"total_tokens":20}}}

        """
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(appended.utf8))
        try handle.close()

        #expect(reader.readSnapshot().codexTokens == 30)
        #expect(reader.bytesRead == first.utf8.count + appended.utf8.count)
    }

    @Test func reportsOnlyNewValidUsageFromAnAppendedRecord() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "session.jsonl")
        try """
        {"type":"token_usage_record","payload":{"usage":{"total_tokens":10}}}

        """.write(to: file, atomically: true, encoding: .utf8)

        let reader = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: root)
        #expect(reader.readObservation().newlyObservedTokens == 10)
        #expect(reader.readObservation().newlyObservedTokens == 0)

        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{\"type\":\"token_usage_record\",\"payload\":{\"usage\":{\"total_tokens\":20}}}\n{\"type\":\"ignored\"}\n".utf8))
        try handle.close()

        let observation = reader.readObservation()
        #expect(observation.snapshot.codexTokens == 30)
        #expect(observation.newlyObservedTokens == 20)
    }

    @Test func aggregatesEveryNestedClaudeAndCodexSessionExactlyOnce() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let claudeSubagent = root.appending(path: "claude/project/subagent")
        let codexParallel = root.appending(path: "codex/2026/parallel")
        try FileManager.default.createDirectory(at: claudeSubagent, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: codexParallel, withIntermediateDirectories: true)

        try """
        {"type":"assistant","message":{"usage":{"input_tokens":10,"output_tokens":20}}}
        """.write(to: claudeSubagent.appending(path: "worker.jsonl"), atomically: true, encoding: .utf8)
        try """
        {"type":"token_usage_record","payload":{"usage":{"total_tokens":30}}}
        {"type":"token_usage_record","payload":{"usage":{"total_tokens":40}}}
        """.write(to: codexParallel.appending(path: "session.jsonl"), atomically: true, encoding: .utf8)

        let reader = LocalTokenUsageReader(
            claudeRoot: root.appending(path: "claude"),
            codexRoot: root.appending(path: "codex")
        )

        #expect(reader.readSnapshot().claudeTokens == 30)
        #expect(reader.readSnapshot().codexTokens == 70)
        #expect(reader.readSnapshot().totalTokens == 100)
    }

    @Test func completesAnUnfinishedRecordAfterAppend() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "session.jsonl")
        try """
        {"type":"token_usage_record","payload":{"usage":{"total_tokens":
        """.write(to: file, atomically: true, encoding: .utf8)
        let reader = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: root)
        #expect(reader.readSnapshot().codexTokens == 0)

        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("20}}}\n".utf8))
        try handle.close()
        #expect(reader.readSnapshot().codexTokens == 20)
    }
}
