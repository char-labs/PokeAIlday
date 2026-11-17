import Foundation
import Testing
@testable import TokenUsageTracking

/// A Claude tool call (a build or test run) writes nothing to the transcript until it returns.
struct AgentActivityToolWaitTests {
    private let start = Date().addingTimeInterval(-3_000)

    private func row(_ fields: String, at seconds: TimeInterval) -> String {
        "{\"timestamp\":\"\(ISO8601DateFormatter().string(from: start.addingTimeInterval(seconds)))\",\(fields)}\n"
    }

    private func write(_ text: String, to file: URL, modifiedAt seconds: TimeInterval) throws {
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

    private func toolCall(at seconds: TimeInterval) -> String {
        row(#""type":"user","promptId":"work","turnOrigin":"human","promptSource":"typed""#, at: seconds - 1)
            + row(#""type":"assistant","message":{"id":"call","stop_reason":"tool_use","content":[{"type":"tool_use","id":"bash"}],"usage":{"input_tokens":10,"output_tokens":20}}"#, at: seconds)
    }

    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @Test func aLongToolCallKeepsTheTurnActiveAndEarningAfterItReturns() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "claude.jsonl")
        let reader = AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start)
        try write(toolCall(at: 2), to: file, modifiedAt: 2)

        #expect(reader.read(now: start.addingTimeInterval(240)).isActive)

        try write(row(#""type":"user","toolUseResult":{},"message":{"content":[{"type":"tool_result","tool_use_id":"bash"}]}"#, at: 300)
            + row(#""type":"assistant","message":{"id":"after","stop_reason":"tool_use","usage":{"input_tokens":5,"output_tokens":5}}"#, at: 301),
            to: file, modifiedAt: 301)
        let resumed = reader.read(now: start.addingTimeInterval(302))
        #expect(resumed.isActive)
        #expect(resumed.confirmedTokens == 40)
    }

    @Test func aToolCallThatNeverReturnsStopsAfterTheToolLimit() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "claude.jsonl")
        let reader = AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start)
        try write(toolCall(at: 2), to: file, modifiedAt: 2)

        #expect(reader.read(now: start.addingTimeInterval(600)).isActive)
        #expect(!reader.read(now: start.addingTimeInterval(2 + 11 * 60)).isActive)
    }

    @Test func aReturnedToolCallFallsBackToTheSilenceLimit() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "claude.jsonl")
        let reader = AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start)
        try write(toolCall(at: 2)
            + row(#""type":"user","toolUseResult":{},"message":{"content":[{"type":"tool_result","tool_use_id":"bash"}]}"#, at: 3),
            to: file, modifiedAt: 3)

        #expect(reader.read(now: start.addingTimeInterval(30)).isActive)
        #expect(!reader.read(now: start.addingTimeInterval(70)).isActive)
    }

    /// A question to the user is not work: the pet rests at once and resumes with the answer.
    @Test func aClaudeQuestionStopsTheDanceUntilItIsAnswered() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "claude.jsonl")
        let reader = AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start)
        try write(row(#""type":"user","promptId":"work","turnOrigin":"human","promptSource":"typed""#, at: 1)
            + row(#""type":"assistant","message":{"id":"ask","stop_reason":"tool_use","content":[{"type":"tool_use","id":"question","name":"AskUserQuestion"}],"usage":{"input_tokens":10,"output_tokens":20}}"#, at: 2),
            to: file, modifiedAt: 2)

        #expect(!reader.read(now: start.addingTimeInterval(3)).isActive)
        #expect(!reader.read(now: start.addingTimeInterval(200)).isActive)

        try write(row(#""type":"user","toolUseResult":{},"message":{"content":[{"type":"tool_result","tool_use_id":"question"}]}"#, at: 300)
            + row(#""type":"assistant","message":{"id":"after","stop_reason":"tool_use","usage":{"input_tokens":5,"output_tokens":5}}"#, at: 301),
            to: file, modifiedAt: 301)
        let resumed = reader.read(now: start.addingTimeInterval(302))
        #expect(resumed.isActive)
        #expect(resumed.confirmedTokens == 40)
    }

    @Test func anotherWorkingSessionKeepsThePetDancingDuringAQuestion() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let reader = AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start)
        try write(row(#""type":"user","promptId":"work","turnOrigin":"human","promptSource":"typed""#, at: 1)
            + row(#""type":"assistant","message":{"id":"ask","stop_reason":"tool_use","content":[{"type":"tool_use","id":"question","name":"AskUserQuestion"}]}"#, at: 2),
            to: root.appending(path: "asking.jsonl"), modifiedAt: 2)
        try write(toolCall(at: 2), to: root.appending(path: "working.jsonl"), modifiedAt: 2)

        #expect(reader.read(now: start.addingTimeInterval(120)).isActive)
    }

    @Test func aCodexQuestionStopsTheDanceUntilItIsAnswered() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "codex.jsonl")
        let reader = AgentActivityReader(provider: .codex, roots: [root], collectionStartedAt: start)
        try write(row(#""type":"event_msg","payload":{"type":"task_started","turn_id":"turn"}"#, at: 1)
            + row(#""type":"response_item","payload":{"type":"function_call","name":"request_user_input","arguments":"{}","call_id":"ask"}"#, at: 2),
            to: file, modifiedAt: 2)

        #expect(!reader.read(now: start.addingTimeInterval(3)).isActive)

        try write(row(#""type":"response_item","payload":{"type":"function_call_output","call_id":"ask","output":"{}"}"#, at: 200),
            to: file, modifiedAt: 200)
        #expect(reader.read(now: start.addingTimeInterval(201)).isActive)
    }

    /// A permission prompt looks like a running tool call in the transcript; only Claude Code's
    /// status file tells them apart.
    @Test func aPermissionPromptStopsTheDanceUntilItIsApproved() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let projects = root.appending(path: "projects"), sessions = root.appending(path: "sessions")
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let reader = AgentActivityReader(provider: .claude, roots: [projects], collectionStartedAt: start, sessionStatusRoot: sessions)
        try write(toolCall(at: 2), to: projects.appending(path: "asking.jsonl"), modifiedAt: 2)
        let status = sessions.appending(path: "123.json")

        try "{\"pid\":\(ProcessInfo.processInfo.processIdentifier),\"sessionId\":\"asking\",\"status\":\"waiting\",\"waitingFor\":\"approve Bash\"}".write(to: status, atomically: true, encoding: .utf8)
        #expect(!reader.read(now: start.addingTimeInterval(10)).isActive)

        try write(toolCall(at: 12), to: projects.appending(path: "working.jsonl"), modifiedAt: 12)
        #expect(reader.read(now: start.addingTimeInterval(20)).isActive)
        try FileManager.default.removeItem(at: projects.appending(path: "working.jsonl"))
        #expect(!reader.read(now: start.addingTimeInterval(21)).isActive)

        try #"{"pid":123,"sessionId":"asking","status":"busy"}"#.write(to: status, atomically: true, encoding: .utf8)
        #expect(reader.read(now: start.addingTimeInterval(120)).isActive)

        // A status file left behind by a process that no longer exists is ignored.
        try #"{"pid":2147483646,"sessionId":"asking","status":"waiting"}"#.write(to: status, atomically: true, encoding: .utf8)
        #expect(reader.read(now: start.addingTimeInterval(121)).isActive)
    }

    /// One long response writes nothing for minutes with no tool running. The turn rests after the
    /// silence limit and dances again as soon as its transcript continues.
    @Test func aTurnThatWentQuietRevivesWhenItsTranscriptContinues() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "claude.jsonl")
        let reader = AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start)
        try write(toolCall(at: 2)
            + row(#""type":"user","toolUseResult":{},"message":{"content":[{"type":"tool_result","tool_use_id":"bash"}]}"#, at: 3),
            to: file, modifiedAt: 3)
        #expect(reader.read(now: start.addingTimeInterval(10)).isActive)
        #expect(!reader.read(now: start.addingTimeInterval(200)).isActive)

        try write(row(#""type":"assistant","message":{"id":"long","stop_reason":"tool_use","content":[{"type":"tool_use","id":"next","name":"Bash"}],"usage":{"input_tokens":5,"output_tokens":5}}"#, at: 470),
            to: file, modifiedAt: 470)
        #expect(reader.read(now: start.addingTimeInterval(471)).isActive)
        // The revived turn's tool call holds it open like any other.
        #expect(reader.read(now: start.addingTimeInterval(600)).isActive)

        try write(row(#""type":"system","subtype":"turn_duration""#, at: 601), to: file, modifiedAt: 601)
        #expect(!reader.read(now: start.addingTimeInterval(602)).isActive)
        try write(row(#""type":"assistant","message":{"id":"late","content":[]}"#, at: 603), to: file, modifiedAt: 603)
        #expect(!reader.read(now: start.addingTimeInterval(604)).isActive)
    }
}
