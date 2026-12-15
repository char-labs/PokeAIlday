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
        #expect(resumed.confirmedTokens == 25)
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
        #expect(resumed.confirmedTokens == 25)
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

    @Test func codexComputerUseKeepsWorkingInTheBackgroundUntilItReturns() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "codex.jsonl")
        let reader = AgentActivityReader(provider: .codex, roots: [root], collectionStartedAt: start)
        try write(row(#""type":"event_msg","payload":{"type":"task_started","turn_id":"turn"}"#, at: 1)
            + row(#""type":"response_item","payload":{"type":"function_call","namespace":"mcp__cua_repl","name":"js","call_id":"cu"}"#, at: 2),
            to: file, modifiedAt: 2)
        #expect(reader.read(now: start.addingTimeInterval(240)).isActive)

        try write(row(#""type":"response_item","payload":{"type":"function_call_output","call_id":"cu"}"#, at: 300),
            to: file, modifiedAt: 300)
        #expect(reader.read(now: start.addingTimeInterval(301)).isActive)
        #expect(!reader.read(now: start.addingTimeInterval(361)).isActive)

        try write(row(#""type":"event_msg","payload":{"type":"task_started","turn_id":"next"}"#, at: 362)
            + row(#""type":"response_item","payload":{"type":"function_call","namespace":"mcp__cua_repl","name":"js","call_id":"next-cu"}"#, at: 363)
            + row(#""type":"event_msg","payload":{"type":"turn_aborted","turn_id":"next"}"#, at: 364),
            to: file, modifiedAt: 364)
        #expect(!reader.read(now: start.addingTimeInterval(365)).isActive)

        try write(row(#""type":"event_msg","payload":{"type":"task_started","turn_id":"timeout"}"#, at: 366)
            + row(#""type":"response_item","payload":{"type":"function_call","namespace":"mcp__cua_repl","name":"js","call_id":"timeout-cu"}"#, at: 367),
            to: file, modifiedAt: 367)
        #expect(reader.read(now: start.addingTimeInterval(1026)).isActive)
        #expect(!reader.read(now: start.addingTimeInterval(1027)).isActive)
    }

    @Test func aCodexTurnResumesAfterSleepOnlyWhenItsWorkContinues() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "codex.jsonl")
        let reader = AgentActivityReader(provider: .codex, roots: [root], collectionStartedAt: start)
        try write(row(#""type":"event_msg","payload":{"type":"turn_started","turn_id":"open"}"#, at: 1),
            to: file, modifiedAt: 1)
        #expect(reader.read(now: start.addingTimeInterval(2)).isActive)
        // The original prompt lies outside the bounded tail when the rollout is rediscovered.
        try write(String(repeating: " ", count: 530_000) + "\n", to: file, modifiedAt: 3)
        _ = reader.read(now: start.addingTimeInterval(4))
        _ = reader.read(now: start.addingTimeInterval(5))
        #expect(!reader.read(now: start.addingTimeInterval(721)).isActive)
        try write(row(#""type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":80,"output_tokens":0},"last_token_usage":{"input_tokens":80,"output_tokens":0}}}"#, at: 725)
            + row(#""type":"event_msg","payload":{"type":"agent_message","turn_id":"other","message":"unrelated"}"#, at: 726),
            to: file, modifiedAt: 726)
        let idle = reader.read(now: start.addingTimeInterval(727))
        #expect(!idle.isActive)
        #expect(idle.confirmedTokens == 0)
        try write(row(#""type":"event_msg","payload":{"type":"agent_message","message":"continued"}"#, at: 730),
            to: file, modifiedAt: 730)
        #expect(reader.read(now: start.addingTimeInterval(731)).isActive)
        try write(row(#""type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":175,"output_tokens":0},"last_token_usage":{"input_tokens":95,"output_tokens":0}}}"#, at: 732),
            to: file, modifiedAt: 732)
        #expect(reader.read(now: start.addingTimeInterval(733)).confirmedTokens == 5)  // the prompt grew by 15: a third
        try write(row(#""type":"event_msg","payload":{"type":"turn_aborted","reason":"interrupted"}"#, at: 735)
            + row(#""type":"event_msg","payload":{"type":"agent_message","turn_id":"open","message":"late"}"#, at: 737),
            to: file, modifiedAt: 737)
        #expect(!reader.read(now: start.addingTimeInterval(738)).isActive)
    }

    @Test func aCodexChatCreditsAQuietTurnWithoutAnyTools() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "chat.jsonl")
        let reader = AgentActivityReader(provider: .codex, roots: [root], collectionStartedAt: start)
        try write(row(#""type":"event_msg","payload":{"type":"task_started","turn_id":"interrupted"}"#, at: 0)
            + row(#""type":"event_msg","payload":{"type":"turn_started","turn_id":"chat"}"#, at: 1),
            to: file, modifiedAt: 1)
        #expect(reader.read(now: start.addingTimeInterval(2)).isActive)
        #expect(!reader.read(now: start.addingTimeInterval(90)).isActive)

        try write(row(#""type":"event_msg","payload":{"type":"turn_complete","turn_id":"chat"}"#, at: 100)
            + row(#""type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":100,"cached_input_tokens":80,"output_tokens":30},"last_token_usage":{"input_tokens":100,"cached_input_tokens":80,"output_tokens":30}}}"#, at: 101),
            to: file, modifiedAt: 101)
        let done = reader.read(now: start.addingTimeInterval(102))
        #expect(!done.isActive)
        #expect(done.confirmedTokens == 30)  // a session's first call earns only its output
    }

    @Test func localClaudeWorkUsesItsNestedClaudeProject() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let workRoot = root.appending(path: "local-agent-mode-sessions")
        let projects = workRoot.appending(path: "account/workspace/local_session/.claude/projects/work-output")
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        let file = projects.appending(path: "work.jsonl")
        let reader = AgentActivityReader(provider: .claude, roots: [], collectionStartedAt: start, claudeWorkRoot: workRoot)

        try write(row(#""type":"user","promptId":"work","promptSource":"sdk""#, at: 1)
            + row(#""type":"assistant","message":{"id":"doing-work","stop_reason":"tool_use","content":[{"type":"tool_use","name":"computer","id":"step"}],"usage":{"input_tokens":10,"output_tokens":20}}"#, at: 2),
            to: file, modifiedAt: 2)
        let work = reader.read(now: start.addingTimeInterval(120))
        #expect(work.isActive)
        #expect(work.confirmedTokens == 20)

        try write(row(#""type":"user","toolUseResult":{},"message":{"content":[{"type":"tool_result","tool_use_id":"step"}]}"#, at: 121)
            + row(#""type":"assistant","message":{"id":"finished-work","stop_reason":"end_turn","usage":{"input_tokens":4,"output_tokens":6}}"#, at: 122),
            to: file, modifiedAt: 122)
        let finished = reader.read(now: start.addingTimeInterval(123))
        #expect(!finished.isActive)
        #expect(finished.confirmedTokens == 26)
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
        #expect(!reader.read(now: start.addingTimeInterval(721)).isActive)
        try write(row(#""type":"event_msg","payload":{"type":"agent_message","turn_id":"turn","message":"still waiting"}"#, at: 725),
            to: file, modifiedAt: 725)
        #expect(!reader.read(now: start.addingTimeInterval(726)).isActive)

        try write(row(#""type":"response_item","payload":{"type":"function_call_output","call_id":"ask","output":"{}"}"#, at: 730),
            to: file, modifiedAt: 730)
        #expect(reader.read(now: start.addingTimeInterval(731)).isActive)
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

        for pid in [0, -1, Int.max] {
            try "{\"pid\":\(pid),\"sessionId\":\"asking\",\"status\":\"waiting\"}".write(to: status, atomically: true, encoding: .utf8)
            #expect(reader.read(now: start.addingTimeInterval(120)).isActive)
        }

        // A status file left behind by a process that no longer exists is ignored.
        try #"{"pid":2147483646,"sessionId":"asking","status":"waiting"}"#.write(to: status, atomically: true, encoding: .utf8)
        #expect(reader.read(now: start.addingTimeInterval(121)).isActive)
    }

    /// Orca runs Claude Code with its own config home per profile; transcripts are shared through a link to
    /// `~/.claude/projects`, but each profile writes its status files in `<profile>/home/sessions`.
    @Test func aPermissionPromptInAnOrcaProfileStopsTheDance() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let projects = root.appending(path: "projects"), profiles = root.appending(path: "claude-profiles")
        let sessions = profiles.appending(path: "ebffa61b/home/sessions")
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let reader = AgentActivityReader(provider: .claude, roots: [projects], collectionStartedAt: start,
            sessionStatusRoot: root.appending(path: "sessions"), claudeProfilesRoot: profiles)
        try write(toolCall(at: 2), to: projects.appending(path: "asking.jsonl"), modifiedAt: 2)
        let status = sessions.appending(path: "123.json")

        try "{\"pid\":\(ProcessInfo.processInfo.processIdentifier),\"sessionId\":\"asking\",\"status\":\"waiting\",\"waitingFor\":\"approve Bash\"}".write(to: status, atomically: true, encoding: .utf8)
        #expect(!reader.read(now: start.addingTimeInterval(10)).isActive)

        try "{\"pid\":\(ProcessInfo.processInfo.processIdentifier),\"sessionId\":\"asking\",\"status\":\"busy\"}".write(to: status, atomically: true, encoding: .utf8)
        #expect(reader.read(now: start.addingTimeInterval(20)).isActive)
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
