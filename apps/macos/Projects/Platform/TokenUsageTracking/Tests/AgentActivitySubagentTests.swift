import Foundation
import Testing
@testable import TokenUsageTracking

/// A background Agent call returns at once and ends the main turn; the subagent then works in its own
/// sidechain transcript and hands its report back as a new `peer` turn. Rows mirror Claude Code 2.1.319.
struct AgentActivitySubagentTests {
    private let start = Date().addingTimeInterval(-3_000)

    private func row(_ fields: String, at seconds: TimeInterval) -> String {
        "{\"timestamp\":\"\(ISO8601DateFormatter().string(from: start.addingTimeInterval(seconds)))\",\(fields)}\n"
    }

    private func write(_ text: String, to file: URL, modifiedAt seconds: TimeInterval) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: file.path) {
            let handle = try FileHandle(forWritingTo: file)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(text.utf8))
            try handle.close()
        } else {
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        try FileManager.default.setAttributes([.modificationDate: start.addingTimeInterval(seconds)], ofItemAtPath: file.path)
    }

    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @Test func aBackgroundSubagentKeepsThePetDancingAndEarning() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let main = root.appending(path: "p/session.jsonl")
        try write(row(#""type":"user","promptId":"p1","turnOrigin":"sdk","promptSource":"sdk","isSidechain":false"#, at: 1)
            + row(#""type":"assistant","isSidechain":false,"message":{"id":"m1","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":10,"output_tokens":20}}"#, at: 2),
            to: main, modifiedAt: 2)
        try write(row(#""type":"user","isSidechain":true,"promptId":"p1","agentId":"a1""#, at: 2)
            + row(#""type":"assistant","isSidechain":true,"agentId":"a1","message":{"id":"s1","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t1","name":"Read"}],"usage":{"input_tokens":100,"output_tokens":200}}"#, at: 30)
            + row(#""type":"user","isSidechain":true,"promptId":"p1","agentId":"a1","toolUseResult":{},"sourceToolAssistantUUID":"u","message":{"content":[{"type":"tool_result","tool_use_id":"t1"}]}"#, at: 40),
            to: root.appending(path: "p/session/subagents/agent-a1.jsonl"), modifiedAt: 40)
        let reader = AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start)

        let working = reader.read(now: start.addingTimeInterval(80))
        #expect(working.isActive)
        #expect(working.confirmedTokens == 220)
        #expect(!reader.read(now: start.addingTimeInterval(101)).isActive)
    }

    @Test func aQuietSubagentRevivesWhenItsTranscriptContinues() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "p/session/subagents/agent-a1.jsonl")
        try write(row(#""type":"user","isSidechain":true,"promptId":"p1","agentId":"a1""#, at: 2)
            + row(#""type":"assistant","isSidechain":true,"message":{"id":"s1","stop_reason":"tool_use","content":[{"type":"thinking"}]}"#, at: 5),
            to: file, modifiedAt: 5)
        let reader = AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start)
        #expect(!reader.read(now: start.addingTimeInterval(100)).isActive)

        try write(row(#""type":"assistant","isSidechain":true,"message":{"id":"s2","stop_reason":"tool_use","content":[{"type":"text","text":"x"}]}"#, at: 110),
            to: file, modifiedAt: 110)
        #expect(reader.read(now: start.addingTimeInterval(111)).isActive)
    }

    @Test func aSubagentHandBackTurnDancesAndEarns() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let main = root.appending(path: "session.jsonl")
        let handBack = #""type":"user","promptId":"p2","turnOrigin":"peer","promptSource":"system","isMeta":true,"origin":{"kind":"peer","from":"a1","handback":true}"#
        try write(row(#""type":"user","promptId":"p1","turnOrigin":"sdk","promptSource":"sdk""#, at: 1)
            + row(#""type":"assistant","message":{"id":"m1","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":10,"output_tokens":20}}"#, at: 2)
            + row(handBack, at: 10)
            + row(#""type":"assistant","message":{"id":"m2","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t2","name":"Bash"}],"usage":{"input_tokens":5,"output_tokens":5}}"#, at: 12),
            to: main, modifiedAt: 12)
        let reader = AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start)

        let working = reader.read(now: start.addingTimeInterval(200))
        #expect(working.isActive)
        #expect(working.confirmedTokens == 25)
    }

    /// A Codex subagent (Codex CLI or the ChatGPT app) gets its own rollout, opened with a copy of the parent's
    /// finished turns stamped at spawn time, then its own turn. Rows mirror Codex 0.171.
    @Test func aCodexSubagentRolloutDancesAndEarnsItsOwnTurn() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let usage = #"{"input_tokens":120,"cached_input_tokens":100,"output_tokens":30}"#
        try write(row(#""type":"session_meta","payload":{"source":{"subagent":{"thread_spawn":{"parent_thread_id":"parent","depth":1}}}}"#, at: 10)
            + row(#""type":"event_msg","payload":{"type":"task_started","turn_id":"copied"}"#, at: 10)
            + row(#""type":"event_msg","payload":{"type":"task_complete","turn_id":"copied"}"#, at: 10)
            + row(#""type":"event_msg","payload":{"type":"task_started","turn_id":"own"}"#, at: 10)
            + row(#""type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":\#(usage),"last_token_usage":\#(usage)}}"#, at: 22),
            to: root.appending(path: "rollout-subagent.jsonl"), modifiedAt: 22)
        let reader = AgentActivityReader(provider: .codex, roots: [root], collectionStartedAt: start)

        let working = reader.read(now: start.addingTimeInterval(40))
        #expect(working.isActive)
        #expect(working.confirmedTokens == 30)  // a session's first call earns only its output
    }

    /// A message from another session is work too (2026-12-13 decision; until then only hand-backs counted).
    @Test func aPeerMessageThatIsNotAHandBackIsWork() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try write(row(#""type":"user","promptId":"p1","turnOrigin":"sdk","promptSource":"sdk""#, at: 1)
            + row(#""type":"assistant","message":{"id":"m1","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":1,"output_tokens":1}}"#, at: 2)
            + row(#""type":"user","promptId":"p3","turnOrigin":"peer","promptSource":"system","isMeta":true,"origin":{"kind":"peer","from":"other"}"#, at: 10)
            + row(#""type":"assistant","message":{"id":"m3","stop_reason":"tool_use","content":[{"type":"text","text":"x"}]}"#, at: 12),
            to: root.appending(path: "session.jsonl"), modifiedAt: 12)
        let reader = AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start)

        #expect(reader.read(now: start.addingTimeInterval(20)).isActive)
    }
}
