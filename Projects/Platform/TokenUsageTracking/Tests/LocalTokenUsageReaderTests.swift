import Foundation
import Testing
@testable import TokenUsageTracking

struct LocalTokenUsageReaderTests {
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

        #expect(snapshot.claudeTokens == 100)
        #expect(snapshot.codexTokens == 250)
    }
}
