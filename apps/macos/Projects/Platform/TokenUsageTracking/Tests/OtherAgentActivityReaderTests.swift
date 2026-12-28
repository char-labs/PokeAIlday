import Foundation
import SQLite3
import Testing
@testable import TokenUsageTracking

/// Rows mirror Gemini CLI's chatRecordingTypes.ts, agy 1.5's transcript_full.jsonl, OpenCode 1.2's message table and
/// Cursor's bubbleId rows (spec 2026-12-28-more-agent-usage-sources).
struct OtherAgentActivityReaderTests {
    private let start = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 3_000).rounded(.down))
    private let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }
    private func iso(_ seconds: TimeInterval) -> String { ISO8601DateFormatter().string(from: at(seconds)) }
    private func milliseconds(_ seconds: TimeInterval) -> Int { Int(at(seconds).timeIntervalSince1970 * 1_000) }

    private func append(_ rows: [String], to path: String, at seconds: TimeInterval) throws {
        let file = home.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let previous = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try (previous + rows.map { $0 + "\n" }.joined()).write(to: file, atomically: false, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: at(seconds)], ofItemAtPath: file.path)
    }

    private func execute(_ sql: String, in path: String, at seconds: TimeInterval) throws {
        let file = home.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        try #require(sqlite3_open(file.path, &handle) == SQLITE_OK)
        try #require(sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK, "\(String(cString: sqlite3_errmsg(handle)))")
        try FileManager.default.setAttributes([.modificationDate: at(seconds)], ofItemAtPath: file.path)
    }

    private func reader() -> OtherAgentActivityReader { OtherAgentActivityReader(home: home, collectionStartedAt: start) }

    // MARK: Gemini CLI

    private let gemini = ".gemini/tmp/project/chats/session-2026-12-28T10-00-abcd1234.jsonl"
    private func geminiUser(_ id: String, at seconds: TimeInterval, content: String = #"[{"text":"hi"}]"#) -> String {
        #"{"id":"\#(id)","timestamp":"\#(iso(seconds))","type":"user","content":\#(content)}"#
    }
    private func geminiAnswer(_ id: String, at seconds: TimeInterval, output: Int, thoughts: Int = 0, call: String? = nil,
                              tool: String = "run_shell_command") -> String {
        let calls = call.map { #","toolCalls":[{"id":"c","name":"\#(tool)","args":{},"status":"\#($0)"}]"# } ?? ""
        return #"{"id":"\#(id)","timestamp":"\#(iso(seconds))","type":"gemini","content":"","tokens":{"input":9000,"output":\#(output),"cached":0,"thoughts":\#(thoughts),"tool":0,"total":0}\#(calls)}"#
    }

    @Test func geminiEarnsOutputAndThoughtsOnceAndRestsAfterItsAnswer() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let reader = reader()
        #expect(!reader.read(now: at(1)).isActive)

        try append([geminiUser("u1", at: 5), geminiAnswer("g1", at: 8, output: 100, thoughts: 50),
                    geminiAnswer("g1", at: 8, output: 100, thoughts: 50, call: "scheduled")], to: gemini, at: 8)
        let working = reader.read(now: at(9))
        #expect(working.isActive)
        #expect(working.confirmedTokens == 150)
        #expect(reader.read(now: at(8 + 600)).isActive)

        // The finished call is written into the same message; its result follows as a user row.
        try append([geminiAnswer("g1", at: 8, output: 100, thoughts: 50, call: "success"),
                    geminiUser("u2", at: 620, content: #"[{"functionResponse":{"id":"c"}}]"#)], to: gemini, at: 620)
        #expect(reader.read(now: at(621)).isActive)
        #expect(!reader.read(now: at(690)).isActive)

        try append([geminiAnswer("g2", at: 700, output: 30)], to: gemini, at: 700)
        let finished = reader.read(now: at(701))
        #expect(!finished.isActive)
        #expect(finished.confirmedTokens == 180)
    }

    @Test func openingGeminiIsNotWork() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let reader = reader()
        _ = reader.read(now: at(1))
        try append([geminiUser("context", at: 5, content: #"[{"text":"<session_context>\nThis is the Gemini CLI."}]"#)], to: gemini, at: 5)
        #expect(!reader.read(now: at(6)).isActive)
        try append([geminiUser("u1", at: 20)], to: gemini, at: 20)
        #expect(reader.read(now: at(21)).isActive)
    }

    @Test func geminiWaitingForTheUserRests() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let reader = reader()
        _ = reader.read(now: at(1))
        try append([geminiUser("u1", at: 5), geminiAnswer("g1", at: 8, output: 10, call: "scheduled", tool: "ask_user")], to: gemini, at: 8)
        #expect(!reader.read(now: at(9)).isActive)
        try append([geminiAnswer("g1", at: 8, output: 10, call: "success", tool: "ask_user")], to: gemini, at: 40)
        #expect(reader.read(now: at(41)).isActive)
    }

    @Test func historyNeverEarnsAndATurnStartedBeforeLaunchOnlyAnimates() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try append([geminiUser("old", at: -20), geminiAnswer("g0", at: -10, output: 5_000)], to: gemini, at: -10)
        let reader = reader()
        #expect(!reader.read(now: at(1)).isActive)
        try append([geminiAnswer("g1", at: 5, output: 700, call: "scheduled")], to: gemini, at: 5)
        let resumed = reader.read(now: at(6))
        #expect(resumed.isActive)
        #expect(resumed.confirmedTokens == 0)

        // A converted chat repeats its old messages in a new file.
        let converted = ".gemini/tmp/project/chats/session-converted.jsonl"
        try append([geminiUser("old", at: -20), geminiAnswer("g0", at: -10, output: 5_000), geminiUser("u2", at: 20),
                    geminiAnswer("g2", at: 25, output: 40)], to: converted, at: 25)
        #expect(reader.read(now: at(26)).confirmedTokens == 40)
    }

    // MARK: Copilot CLI

    private let copilot = ".copilot/session-state/a1b2/events.jsonl"
    private func event(_ type: String, at seconds: TimeInterval, _ data: String = "{}", agent: String? = nil) -> String {
        let agent = agent.map { #","agentId":"\#($0)""# } ?? ""
        return #"{"type":"\#(type)","data":\#(data),"id":"\#(UUID().uuidString)","timestamp":"\#(iso(seconds))","parentId":null\#(agent)}"#
    }
    private func usage(_ call: String, _ output: Int) -> String {
        #"{"apiCallIdFromUsageId":true,"usage":{"accounting":{"sequence":1,"usageId":"\#(call)"},"inputTokens":1000,"outputTokens":\#(output),"reasoningTokens":20}}"#
    }
    private func message(_ call: String, tool: String? = nil, _ fields: String = "") -> String {
        #"{"messageId":"m-\#(call)","content":"","toolRequests":[\#(tool.map { #"{"toolCallId":"t","name":"\#($0)","arguments":{}}"# } ?? "")],"apiCallId":"\#(call)"\#(fields)}"#
    }

    /// The order Copilot CLI 1.0.116 writes.
    @Test func copilotEarnsItsOutputAndRestsWhileItAsksOrIsStopped() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let reader = reader()
        _ = reader.read(now: at(1))
        try append([event("session.start", at: 4), event("user.message", at: 5), event("assistant.turn_start", at: 5),
                    event("session.usage_record", at: 6, usage("c1", 37)), event("assistant.message", at: 6, message("c1", tool: "bash")),
                    event("tool.execution_start", at: 6)], to: copilot, at: 6)
        #expect(reader.read(now: at(300)).isActive)
        try append([event("permission.requested", at: 301)], to: copilot, at: 301)
        #expect(!reader.read(now: at(302)).isActive)
        try append([event("permission.completed", at: 320)], to: copilot, at: 320)
        #expect(reader.read(now: at(500)).isActive)
        try append([event("tool.execution_complete", at: 501), event("assistant.turn_end", at: 501)], to: copilot, at: 501)
        #expect(reader.read(now: at(502)).isActive)
        try append([event("session.usage_record", at: 510, usage("c2", 211)), event("assistant.message", at: 510, message("c2")),
                    event("assistant.turn_end", at: 510)], to: copilot, at: 510)
        let finished = reader.read(now: at(511))
        #expect(!finished.isActive)
        #expect(finished.confirmedTokens == 248)

        // Refusing a command stops the turn, then closes the question.
        try append([event("user.message", at: 600), event("assistant.message", at: 601, message("c3", tool: "bash")),
                    event("permission.requested", at: 601), event("abort", at: 610), event("permission.completed", at: 610),
                    event("assistant.turn_end", at: 610)], to: copilot, at: 610)
        #expect(!reader.read(now: at(611)).isActive)

        try append([event("user.message", at: 700), event("assistant.message", at: 701, message("c4", tool: "ask_user"))], to: copilot, at: 701)
        #expect(!reader.read(now: at(702)).isActive)
        try append([event("tool.execution_complete", at: 720)], to: copilot, at: 720)
        #expect(reader.read(now: at(721)).isActive)
    }

    @Test func copilotCountsACallOnceAndASubagentDoesNotEndTheTurn() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let reader = reader()
        _ = reader.read(now: at(1))
        try append([event("user.message", at: 5), event("session.usage_record", at: 6, usage("c1", 50)),
                    event("assistant.message", at: 6, message("c1", tool: "task", #","outputTokens":50"#)),
                    event("user.message", at: 7, agent: "s"), event("assistant.message", at: 8, message("c2", #","outputTokens":30"#), agent: "s")],
                   to: copilot, at: 8)
        let working = reader.read(now: at(200))
        #expect(working.isActive)
        #expect(working.confirmedTokens == 80)
        try append([event("session.shutdown", at: 210)], to: copilot, at: 210)
        #expect(!reader.read(now: at(211)).isActive)
    }

    /// `COPILOT_HOME`: the folder is known only once its process is seen.
    @Test func aMovedCopilotFolderFoundLateIsReadWithoutItsHistory() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var homes: [URL] = []
        let reader = OtherAgentActivityReader(home: home, collectionStartedAt: start, copilotHomes: { homes })
        _ = reader.read(now: at(1))
        try append([event("user.message", at: -50), event("assistant.message", at: -40, message("old", #","outputTokens":900"#)),
                    event("user.message", at: 6), event("assistant.message", at: 7, message("new", #","outputTokens":30"#))],
                   to: "moved/session-state/a/events.jsonl", at: 7)
        try append([event("user.message", at: -5), event("assistant.message", at: 7, message("late", tool: "bash", #","outputTokens":500"#))],
                   to: "moved/session-state/b/events.jsonl", at: 7)
        #expect(!reader.read(now: at(8)).isActive)
        homes = [home.appending(path: "moved")]
        let found = reader.read(now: at(12))
        #expect(found.isActive)
        #expect(found.confirmedTokens == 30)
    }

    // MARK: Antigravity

    private func step(_ index: Int, _ type: String, at seconds: TimeInterval, source: String = "MODEL", _ fields: String = "") -> String {
        #"{"step_index":\#(index),"source":"\#(source)","type":"\#(type)","status":"DONE","created_at":"\#(iso(seconds))"\#(fields)}"#
    }

    @Test(arguments: [".gemini/antigravity-cli", ".gemini/antigravity", "Library/Application Support/orca/agy-sessions/slot"])
    func antigravityEarnsItsOutputAndFollowsItsToolCalls(root: String) throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let file = root + "/brain/conversation/.system_generated/logs/transcript_full.jsonl"
        let reader = reader()
        _ = reader.read(now: at(1))
        try append([step(0, "USER_INPUT", at: 5, source: "USER_EXPLICIT", #","content":"<USER_REQUEST>\nhi\n</USER_REQUEST>""#),
                    step(1, "PLANNER_RESPONSE", at: 9, #","input_tokens":1500,"cache_read_tokens":500,"output_tokens":50,"tool_calls":[{"name":"run_command","args":{}}]"#)],
                   to: file, at: 9)
        let working = reader.read(now: at(300))
        #expect(working.isActive)
        #expect(working.confirmedTokens == 50)

        try append([step(2, "GENERIC", at: 310, #","content":"Command exited with code 0.""#)], to: file, at: 310)
        #expect(reader.read(now: at(311)).isActive)
        #expect(!reader.read(now: at(371)).isActive)
        try append([step(3, "PLANNER_RESPONSE", at: 380, #","output_tokens":12,"content":"Done.""#)], to: file, at: 380)
        let finished = reader.read(now: at(381))
        #expect(!finished.isActive)
        #expect(finished.confirmedTokens == 62)
    }

    @Test func antigravityCountsWrittenAsTextAndCancelledAnswersAreRead() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let reader = reader()
        _ = reader.read(now: at(1))
        let cancelled = step(1, "PLANNER_RESPONSE", at: 9, #","input_tokens":"1000","cache_read_tokens":"900","output_tokens":"10","tool_calls":[{"name":"run_command","args":{}}]"#)
            .replacing(#""status":"DONE""#, with: #""status":"CANCELED""#)
        try append([step(0, "USER_INPUT", at: 5, source: "USER_EXPLICIT"), cancelled],
                   to: ".gemini/antigravity-cli/brain/c/.system_generated/logs/transcript_full.jsonl", at: 9)
        let observation = reader.read(now: at(10))
        #expect(observation.confirmedTokens == 10)
        #expect(!observation.isActive)
    }

    @Test func antigravityWithoutATokenCountIsEstimatedFromWhatItWrote() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let reader = reader()
        _ = reader.read(now: at(1))
        try append([step(0, "USER_INPUT", at: 5, source: "USER_EXPLICIT"),
                    step(1, "PLANNER_RESPONSE", at: 9, #","content":"\#(String(repeating: "a", count: 400))","thinking":"\#(String(repeating: "b", count: 80))""#)],
                   to: ".gemini/antigravity-cli/brain/c/.system_generated/logs/transcript_full.jsonl", at: 9)
        #expect(reader.read(now: at(10)).confirmedTokens == 120)
    }

    // MARK: OpenCode

    private let openCode = ".local/share/opencode/opencode.db"
    private let messageTable = "CREATE TABLE message (id TEXT PRIMARY KEY, session_id TEXT, time_created INTEGER, time_updated INTEGER, data TEXT);"
    private func message(_ id: String, updated: TimeInterval, _ data: String) -> String {
        "INSERT INTO message VALUES ('\(id)','s',0,\(milliseconds(updated)),'\(data)') ON CONFLICT(id) DO UPDATE SET time_updated=excluded.time_updated, data=excluded.data;"
    }

    @Test func openCodeEarnsOutputAndReasoningWhenItsMessageCompletes() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let old = #"{"role":"assistant","time":{"created":\#(milliseconds(-50)),"completed":\#(milliseconds(-40))},"finish":"stop","tokens":{"output":9000,"reasoning":0}}"#
        try execute(messageTable + message("m0", updated: -40, old), in: openCode, at: -40)
        let reader = reader()
        #expect(reader.read(now: at(1)).confirmedTokens == 0)

        let user = #"{"role":"user","time":{"created":\#(milliseconds(5))}}"#
        try execute(message("m1", updated: 5, user)
            + message("m2", updated: 6, #"{"role":"assistant","time":{"created":\#(milliseconds(6))},"tokens":{"output":0,"reasoning":0}}"#), in: openCode, at: 6)
        // The message is not written again while its answer streams and its tools run.
        #expect(reader.read(now: at(300)).isActive)

        try execute(message("m2", updated: 310, #"{"role":"assistant","time":{"created":\#(milliseconds(6)),"completed":\#(milliseconds(310))},"finish":"tool-calls","tokens":{"input":900,"output":20,"reasoning":23}}"#),
                    in: openCode, at: 310)
        let working = reader.read(now: at(311))
        #expect(working.isActive)
        #expect(working.confirmedTokens == 43)

        try execute(message("m3", updated: 320, #"{"role":"assistant","time":{"created":\#(milliseconds(312)),"completed":\#(milliseconds(320))},"finish":"stop","tokens":{"output":7,"reasoning":0}}"#),
                    in: openCode, at: 320)
        #expect(reader.read(now: at(321)).confirmedTokens == 50)
        // The prompt is rewritten with a summary once the turn is over.
        try execute(message("m1", updated: 322, user) + message("m0", updated: 322, old), in: openCode, at: 322)
        let finished = reader.read(now: at(323))
        #expect(!finished.isActive)
        #expect(finished.confirmedTokens == 50)
    }

    @Test func openCodeVersionTwoMessagesAreRead() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let reader = reader()
        _ = reader.read(now: at(1))
        try execute("""
            CREATE TABLE session_message (id TEXT PRIMARY KEY, session_id TEXT, type TEXT, time_updated INTEGER, data TEXT);
            INSERT INTO session_message VALUES ('a','s','user',\(milliseconds(5)),'{"time":{"created":\(milliseconds(5))}}');
            INSERT INTO session_message VALUES ('b','s','assistant',\(milliseconds(9)),'{"time":{"created":\(milliseconds(6)),"completed":\(milliseconds(9))},"finish":"stop","tokens":{"output":20,"reasoning":23}}');
            """, in: openCode, at: 9)
        let observation = reader.read(now: at(10))
        #expect(!observation.isActive)
        #expect(observation.confirmedTokens == 43)
    }

    // MARK: Cursor

    private let cursor = "Library/Application Support/Cursor/User/globalStorage/state.vscdb"
    private func bubble(_ id: String, type: Int, at seconds: TimeInterval, _ fields: String = "", replaces: Bool = true) -> String {
        let value = #"{"type":\#(type),"createdAt":"\#(iso(seconds))","tokenCount":{"inputTokens":0,"outputTokens":0}\#(fields)}"#
        let conflict = replaces ? "" : " ON CONFLICT(key) DO UPDATE SET value=excluded.value"
        return "INSERT \(replaces ? "OR REPLACE " : "")INTO cursorDiskKV VALUES ('bubbleId:c:\(id)','\(value)')\(conflict);"
    }
    private func text(_ count: Int) -> String { #","text":"\#(String(repeating: "x", count: count))""# }

    @Test(arguments: [true, false]) func cursorAnswersAreEstimatedAsTheyGrow(replaces: Bool) throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try execute("CREATE TABLE cursorDiskKV (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB);" + bubble("old", type: 2, at: -30, text(4_000)),
                    in: cursor, at: -30)
        let reader = reader()
        #expect(reader.read(now: at(1)).confirmedTokens == 0)

        try execute(bubble("u", type: 1, at: 5, text(4_000)) + bubble("a", type: 2, at: 8, text(40)), in: cursor, at: 8)
        let first = reader.read(now: at(9))
        #expect(first.isActive)
        #expect(first.confirmedTokens == 10)

        try execute(bubble("a", type: 2, at: 8, text(400), replaces: replaces), in: cursor, at: 60)
        #expect(reader.read(now: at(61)).confirmedTokens == 100)
        #expect(reader.read(now: at(110)).isActive)

        try execute(bubble("t", type: 2, at: 112, #","toolFormerData":{"name":"edit_file","status":"completed","rawArgs":"\#(String(repeating: "y", count: 80))","result":"\#(String(repeating: "z", count: 8_000))"}"#),
                    in: cursor, at: 112)
        #expect(reader.read(now: at(113)).confirmedTokens == 120)

        // Opening conversations writes their bubbles again: no work, no tokens.
        try execute(bubble("old", type: 2, at: -30, text(4_000)) + bubble("a", type: 2, at: 8, text(400)) + bubble("u", type: 1, at: 5, text(4_000)),
                    in: cursor, at: 200)
        let reopened = reader.read(now: at(201))
        #expect(!reopened.isActive)
        #expect(reopened.confirmedTokens == 120)
    }

    /// The row shapes of Cursor 3.36.4 ("Grok Build"), seen on 2026-12-28.
    @Test func cursorWorksWhileAToolRunsAndRestsWhenTheTurnEnds() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try execute("CREATE TABLE cursorDiskKV (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB);", in: cursor, at: -30)
        let reader = reader()
        _ = reader.read(now: at(1))
        func tool(_ status: String) -> String {
            bubble("u/t:toolu_1", type: 2, at: 8, #","text":"","toolFormerData":{"status":"\#(status)","rawArgs":"","params":"\#(String(repeating: "y", count: 80))"}"#, replaces: false)
        }
        let answer = bubble("u/s:1", type: 2, at: 130, text(400) + #","turnDurationMs":125000"#, replaces: false)
        try execute(bubble("u", type: 1, at: 5, text(4_000)) + tool("loading"), in: cursor, at: 8)
        #expect(reader.read(now: at(9)).confirmedTokens == 20)
        #expect(reader.read(now: at(125)).isActive)

        try execute(tool("completed") + bubble("u/s:1", type: 2, at: 130, #","text":"""#), in: cursor, at: 130)
        #expect(reader.read(now: at(131)).isActive)
        try execute(answer, in: cursor, at: 133)
        let ended = reader.read(now: at(134))
        #expect(!ended.isActive)
        #expect(ended.confirmedTokens == 120)

        // The ended answer is still read again while the next turn works.
        try execute(bubble("v", type: 1, at: 140), in: cursor, at: 140)
        #expect(reader.read(now: at(141)).isActive)
        try execute(bubble("v/s:0", type: 2, at: 142, text(40)), in: cursor, at: 142)
        let next = reader.read(now: at(143))
        #expect(next.isActive)
        #expect(next.confirmedTokens == 130)

        // Stopped during a call: Cursor 3.36.4 only marks the call.
        func stopped(_ status: String) -> String {
            bubble("w/t:toolu_2", type: 2, at: 205, #","text":"","toolFormerData":{"status":"\#(status)","rawArgs":"","params":""}"#, replaces: false)
        }
        try execute(bubble("w", type: 1, at: 200) + stopped("loading"), in: cursor, at: 205)
        #expect(reader.read(now: at(206)).isActive)
        try execute(stopped("cancelled"), in: cursor, at: 210)
        #expect(!reader.read(now: at(211)).isActive)
    }

    @Test func cursorRestsWhileACallWaitsForTheUser() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try execute("CREATE TABLE cursorDiskKV (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB);", in: cursor, at: -30)
        let reader = reader()
        _ = reader.read(now: at(1))
        func call(_ id: String, _ status: String, _ more: String) -> String {
            bubble(id, type: 2, at: 8, #","text":"","toolFormerData":{"status":"\#(status)","rawArgs":"","params":"","additionalData":{\#(more)}}"#, replaces: false)
        }
        let asked = #""status":"pending","reviewData":{"status":"Requested"}"#
        try execute(bubble("u", type: 1, at: 5) + call("u/t:1", "loading", asked), in: cursor, at: 8)
        #expect(!reader.read(now: at(9)).isActive)

        // Allowed, it runs; another call that runs meanwhile keeps the turn working.
        try execute(call("u/t:1", "loading", #""reviewData":{"status":"Done"}"#), in: cursor, at: 19)
        #expect(reader.read(now: at(20)).isActive)
        #expect(reader.read(now: at(100)).isActive)
        try execute(call("u/t:2", "loading", #""status":"pending""#), in: cursor, at: 100)
        #expect(reader.read(now: at(101)).isActive)
        try execute(call("u/t:1", "completed", #""reviewData":{"status":"Done"}"#), in: cursor, at: 101)
        #expect(!reader.read(now: at(102)).isActive)

        // Refused, the answer goes on; stopped at the prompt, the turn is over.
        try execute(call("u/t:2", "completed", #""status":"rejected","reviewData":{"status":"Done"}"#), in: cursor, at: 109)
        #expect(reader.read(now: at(110)).isActive)
        try execute(call("u/t:3", "loading", asked), in: cursor, at: 110)
        _ = reader.read(now: at(111))
        try execute(call("u/t:3", "completed", #""status":"rejected","reviewData":{"status":"None"}"#), in: cursor, at: 111)
        #expect(!reader.read(now: at(112)).isActive)
    }

    @Test func cursorsOwnCountWinsWhenItIsThere() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try execute("CREATE TABLE cursorDiskKV (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB);", in: cursor, at: -30)
        let reader = reader()
        _ = reader.read(now: at(1))
        try execute(bubble("u", type: 1, at: 5) + """
            INSERT INTO cursorDiskKV VALUES ('bubbleId:c:a','{"type":2,"createdAt":"\(iso(8))","text":"xxxx","tokenCount":{"inputTokens":41263,"outputTokens":4901}}');
            """, in: cursor, at: 8)
        #expect(reader.read(now: at(9)).confirmedTokens == 4_901)
    }

    @Test func cursorIsReadWhileItHoldsItsDatabaseOpen() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try execute("PRAGMA journal_mode=WAL; CREATE TABLE cursorDiskKV (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB);", in: cursor, at: -30)
        var handle: OpaquePointer?
        try #require(sqlite3_open(home.appending(path: cursor).path, &handle) == SQLITE_OK)
        defer { sqlite3_close(handle) }
        try #require(sqlite3_exec(handle, bubble("old", type: 2, at: -30, text(4_000)), nil, nil, nil) == SQLITE_OK)
        let reader = reader()
        #expect(reader.read(now: at(1)).confirmedTokens == 0)
        // These rows are only in the write-ahead log.
        try #require(sqlite3_exec(handle, bubble("u", type: 1, at: 5) + bubble("a", type: 2, at: 8, text(40)), nil, nil, nil) == SQLITE_OK)
        #expect(reader.read(now: at(9)).confirmedTokens == 10)
        #expect(sqlite3_exec(handle, bubble("b", type: 2, at: 9, text(40)), nil, nil, nil) == SQLITE_OK)
    }

    // MARK: Shared

    @Test func theAppsReaderAddsTheOtherAgents() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let reader = LocalTokenUsageReader(claudeRoot: home.appending(path: "claude"), codexRoot: home.appending(path: "codex"),
                                           collectionStartedAt: start, homeDiscovery: nil, otherAgentsHome: home)
        #expect(!reader.readAgentActivity().isActive)
        let seconds = Date().timeIntervalSince(start)
        try append([geminiUser("u1", at: seconds), geminiAnswer("g1", at: seconds, output: 90, call: "scheduled")], to: gemini, at: seconds)
        Thread.sleep(forTimeInterval: 3.1)
        let observation = reader.readAgentActivity()
        #expect(observation.isActive)
        #expect(observation.confirmedTokens == 90)
    }

    @Test func allAgentsShareOneMinuteAllowance() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let damper = TokenRateDamper()
        let reader = OtherAgentActivityReader(home: home, collectionStartedAt: start, rateDamper: damper)
        _ = reader.read(now: at(1))
        _ = damper.credit(TokenRateDamper.fullRate, at: at(8))
        try append([geminiUser("u1", at: 8), geminiAnswer("g1", at: 8, output: 1_000)], to: gemini, at: 8)
        #expect(reader.read(now: at(9)).confirmedTokens == 500)
    }

    @Test func aRowStillBeingWrittenIsReadWhenItIsWhole() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let reader = reader()
        _ = reader.read(now: at(1))
        try append([geminiUser("u1", at: 5)], to: gemini, at: 5)
        let file = home.appending(path: gemini), row = geminiAnswer("g1", at: 8, output: 90)
        let whole = try String(contentsOf: file, encoding: .utf8)
        try (whole + row.prefix(60)).write(to: file, atomically: false, encoding: .utf8)
        #expect(reader.read(now: at(9)).confirmedTokens == 0)
        try (whole + row + "\n").write(to: file, atomically: false, encoding: .utf8)
        #expect(reader.read(now: at(10)).confirmedTokens == 90)
    }
}
