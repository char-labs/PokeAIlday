import Foundation
import Testing
@testable import TokenUsageTracking

struct LocalTokenUsageReaderTests {
    @Test func claudeTurnSurvivesAnOversizedTranscriptRow() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let reader = LocalTokenUsageReader(claudeRoot: root, codexRoot: root.appending(path: "none"),
            collectionStartedAt: Date().addingTimeInterval(-2))
        let stamp = ISO8601DateFormatter().string(from: Date())
        let file = root.appending(path: "session.jsonl")
        let prompt = "{\"type\":\"user\",\"timestamp\":\"\(stamp)\",\"promptId\":\"p\",\"turnOrigin\":\"sdk\"}\n"
        let hugeRow = "{\"type\":\"attachment\",\"data\":\"" + String(repeating: "x", count: 1_300_000) + "\"}\n"
        let reply = "{\"type\":\"assistant\",\"timestamp\":\"\(stamp)\",\"message\":{\"id\":\"reply\",\"stop_reason\":\"end_turn\",\"usage\":{\"input_tokens\":10,\"output_tokens\":20}}}\n"
        try (prompt + hugeRow + reply).write(to: file, atomically: true, encoding: .utf8)
        #expect(reader.readAgentActivity().isActive)
        for _ in 0..<5 { _ = reader.readAgentActivity() }
        let done = reader.readAgentActivity()
        #expect(!done.isActive)
        #expect(done.confirmedTokens == 20)
    }

    @Test func claudePromptCreditsWorkAndLateUsageWithoutRestartingDance() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "claude.jsonl")
        let now = Date()
        let reader = LocalTokenUsageReader(claudeRoot: root, codexRoot: root.appending(path: "none"),
            collectionStartedAt: now.addingTimeInterval(-60))
        func record(_ fields: String, secondsAgo: TimeInterval) -> String {
            let stamp = ISO8601DateFormatter().string(from: now.addingTimeInterval(-secondsAgo))
            return "{\"timestamp\":\"\(stamp)\",\(fields)}\n"
        }
        func assistant(_ id: String, _ output: Int, reason: String, secondsAgo: TimeInterval) -> String {
            record("""
            "type":"assistant","message":{"id":"\(id)","stop_reason":"\(reason)","usage":{"input_tokens":10,"output_tokens":\(output),"cache_read_input_tokens":99999}}
            """, secondsAgo: secondsAgo)
        }
        // A system-started turn is not confirmed work (a background task's notification turn is; see AgentActivityClaudeBackgroundTests).
        try (record(#""type":"user","promptId":"notify","turnOrigin":"system","promptSource":"system""#, secondsAgo: 14)
            + assistant("unconfirmed", 9000, reason: "end_turn", secondsAgo: 13))
            .write(to: file, atomically: true, encoding: .utf8)
        #expect(!reader.readAgentActivity().isActive)
        #expect(reader.readAgentActivity().confirmedTokens == 0)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        func append(_ text: String) throws { try handle.write(contentsOf: Data(text.utf8)) }
        try append(record(#""type":"user","promptId":"work","turnOrigin":"human","promptSource":"typed""#, secondsAgo: 11))
        #expect(reader.readAgentActivity().isActive)
        try append(assistant("tool", 100, reason: "tool_use", secondsAgo: 10)
            + record(#""type":"user","promptId":"work","toolUseResult":{}"#, secondsAgo: 9))
        #expect(reader.readAgentActivity().confirmedTokens == 100)
        #expect(reader.readAgentActivity().isActive)
        try append(assistant("final", 200, reason: "end_turn", secondsAgo: 4))
        #expect(!reader.readAgentActivity().isActive)
        try append(assistant("final", 250, reason: "end_turn", secondsAgo: 3)
            + assistant("final", 250, reason: "end_turn", secondsAgo: 2))
        #expect(!reader.readAgentActivity().isActive)
        #expect(reader.readAgentActivity().confirmedTokens == 350)
    }

    @Test func claudeTurnInProgressAtLaunchAnimatesWithoutEarning() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "claude.jsonl")
        let now = Date()
        func record(_ fields: String, secondsAgo: TimeInterval) -> String {
            "{\"timestamp\":\"\(ISO8601DateFormatter().string(from: now.addingTimeInterval(-secondsAgo)))\",\(fields)}\n"
        }
        func assistant(_ id: String, reason: String, secondsAgo: TimeInterval) -> String {
            record(#""type":"assistant","message":{"id":"\#(id)","stop_reason":"\#(reason)","usage":{"input_tokens":10,"output_tokens":20}}"#, secondsAgo: secondsAgo)
        }
        // The prompt was typed before launch; only the turn's later rows follow it.
        try (record(#""type":"user","promptId":"work","turnOrigin":"human","promptSource":"typed""#, secondsAgo: 50)
            + assistant("tool", reason: "tool_use", secondsAgo: 5))
            .write(to: file, atomically: true, encoding: .utf8)
        let reader = LocalTokenUsageReader(claudeRoot: root, codexRoot: root.appending(path: "none"),
            collectionStartedAt: now.addingTimeInterval(-10))
        let running = reader.readAgentActivity()
        #expect(running.isActive && running.confirmedTokens == 0)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(assistant("final", reason: "end_turn", secondsAgo: 1).utf8))
        let done = reader.readAgentActivity()
        #expect(!done.isActive && done.confirmedTokens == 0)
    }

    @Test func onlyCreditsConfirmedTurnUsageIncludingItsFinalRecord() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "session.jsonl")
        let now = Date()
        let reader = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: root,
            collectionStartedAt: now.addingTimeInterval(-40))
        func event(_ fields: String, secondsAgo: TimeInterval) -> String {
            let stamp = ISO8601DateFormatter().string(from: now.addingTimeInterval(-secondsAgo))
            return "{\"type\":\"event_msg\",\"timestamp\":\"\(stamp)\",\"payload\":{\(fields)}}\n"
        }
        func usage(_ total: Int, _ last: Int, secondsAgo: TimeInterval) -> String {
            event("""
            "type":"token_count","info":{"total_token_usage":{"input_tokens":\(total),"output_tokens":0},"last_token_usage":{"input_tokens":\(last),"output_tokens":0}}
            """, secondsAgo: secondsAgo)
        }
        // `last` is each call's whole prompt: 3,000 added per call, of which a third is earned.
        let log = usage(8_000, 8_000, secondsAgo: 16)
            + event(#""type":"task_started","turn_id":"turn""#, secondsAgo: 15)
            + usage(19_000, 11_000, secondsAgo: 14)
            + event(#""type":"task_complete","turn_id":"turn""#, secondsAgo: 12)
            + usage(33_000, 14_000, secondsAgo: 10)
            + usage(33_000, 14_000, secondsAgo: 9)
            + usage(51_000, 18_000, secondsAgo: 1)
        try log.write(to: file, atomically: true, encoding: .utf8)
        let observation = reader.readAgentActivity()
        #expect(!observation.isActive)
        #expect(observation.confirmedTokens == 2_000)
        #expect(reader.readAgentActivity().confirmedTokens == 2_000)
    }

    /// Codex earns its output plus a third of what each call added to the conversation, whatever the cache did:
    /// cache hits reported, a cache that expired mid-session, or a provider that reports no cache (spec 2026-12-15).
    @Test(arguments: [
        [#""cached_input_tokens":0,"#, #""cached_input_tokens":25000,"#, #""cached_input_tokens":31000,"#],
        [#""cached_input_tokens":0,"#, #""cached_input_tokens":25000,"#, #""cached_input_tokens":0,"#],
        ["", "", ""],
    ])
    func codexEarnsOutputAndAThirdOfConversationGrowthWhateverTheCache(cached: [String]) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let now = Date()
        let reader = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: root,
            collectionStartedAt: now.addingTimeInterval(-40))
        func event(_ fields: String, secondsAgo: TimeInterval) -> String {
            let stamp = ISO8601DateFormatter().string(from: now.addingTimeInterval(-secondsAgo))
            return "{\"type\":\"event_msg\",\"timestamp\":\"\(stamp)\",\"payload\":{\(fields)}}\n"
        }
        func usage(total: Int, totalOutput: Int, prompt: Int, cached: String, output: Int, secondsAgo: TimeInterval) -> String {
            event(#""type":"token_count","info":{"total_token_usage":{"input_tokens":\#(total),"output_tokens":\#(totalOutput)},"#
                + #""last_token_usage":{"input_tokens":\#(prompt),\#(cached)"output_tokens":\#(output)}}"#, secondsAgo: secondsAgo)
        }
        // Prompts of 25,000, 31,000 and 34,000: the first call has nothing before it, then 6,000 and 3,000 are added.
        try (event(#""type":"task_started","turn_id":"turn""#, secondsAgo: 15)
            + usage(total: 25_000, totalOutput: 150, prompt: 25_000, cached: cached[0], output: 150, secondsAgo: 14)
            + usage(total: 56_000, totalOutput: 250, prompt: 31_000, cached: cached[1], output: 100, secondsAgo: 13)
            + usage(total: 90_000, totalOutput: 310, prompt: 34_000, cached: cached[2], output: 60, secondsAgo: 12))
            .write(to: root.appending(path: "session.jsonl"), atomically: true, encoding: .utf8)

        #expect(reader.readAgentActivity().confirmedTokens == 3_310)  // 150 + (100 + 2,000) + (60 + 1,000)
    }

    /// Claude earns only its output: input moves between `input_tokens` and the cache fields with the cache setting.
    @Test(arguments: [
        #""input_tokens":2,"cache_creation_input_tokens":50000,"cache_read_input_tokens":0"#,
        #""input_tokens":50000"#,
    ])
    func claudeEarnsOnlyOutputWithOrWithoutItsCache(input: String) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let now = Date()
        let reader = LocalTokenUsageReader(claudeRoot: root, codexRoot: root.appending(path: "none"),
            collectionStartedAt: now.addingTimeInterval(-40))
        func record(_ fields: String, secondsAgo: TimeInterval) -> String {
            "{\"timestamp\":\"\(ISO8601DateFormatter().string(from: now.addingTimeInterval(-secondsAgo)))\",\(fields)}\n"
        }
        try (record(#""type":"user","promptId":"work","turnOrigin":"human","promptSource":"typed""#, secondsAgo: 15)
            + record(#""type":"assistant","message":{"id":"reply","stop_reason":"end_turn","usage":{\#(input),"output_tokens":300}}"#, secondsAgo: 14))
            .write(to: root.appending(path: "session.jsonl"), atomically: true, encoding: .utf8)

        #expect(reader.readAgentActivity().confirmedTokens == 300)
    }

    /// Claude and Codex share 6,000 full tokens a minute; the rest of that minute counts half, by the rows' own minute.
    @Test func parallelWorkEarnsHalfPastSixThousandTokensAMinute() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let claude = root.appending(path: "claude"), codex = root.appending(path: "codex")
        try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: codex, withIntermediateDirectories: true)
        let now = Date()
        // The start of a whole minute two minutes ago, so both rows of the first minute share it.
        let minute = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.down) * 60 - 120)
        let reader = LocalTokenUsageReader(claudeRoot: claude, codexRoot: codex, collectionStartedAt: minute.addingTimeInterval(-60))
        func stamp(_ seconds: TimeInterval) -> String { ISO8601DateFormatter().string(from: minute.addingTimeInterval(seconds)) }
        func claudeRecord(_ fields: String, at seconds: TimeInterval) -> String { "{\"timestamp\":\"\(stamp(seconds))\",\(fields)}\n" }
        try (claudeRecord(#""type":"user","promptId":"one","turnOrigin":"human","promptSource":"typed""#, at: 1)
            + claudeRecord(#""type":"assistant","message":{"id":"a","stop_reason":"end_turn","usage":{"output_tokens":5000}}"#, at: 5)
            + claudeRecord(#""type":"user","promptId":"two","turnOrigin":"human","promptSource":"typed""#, at: 62)
            + claudeRecord(#""type":"assistant","message":{"id":"b","stop_reason":"end_turn","usage":{"output_tokens":3000}}"#, at: 65))
            .write(to: claude.appending(path: "session.jsonl"), atomically: true, encoding: .utf8)
        func codexEvent(_ fields: String, at seconds: TimeInterval) -> String {
            "{\"type\":\"event_msg\",\"timestamp\":\"\(stamp(seconds))\",\"payload\":{\(fields)}}\n"
        }
        try (codexEvent(#""type":"task_started","turn_id":"turn""#, at: 2)
            + codexEvent(#""type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"output_tokens":5000},"#
                + #""last_token_usage":{"input_tokens":1000,"output_tokens":5000}}"#, at: 6))
            .write(to: codex.appending(path: "session.jsonl"), atomically: true, encoding: .utf8)

        // First minute: 10,000 between the two tools → 6,000 + 4,000 / 2. The next minute's 3,000 counts in full.
        #expect(reader.readAgentActivity().confirmedTokens == 11_000)
    }

    @Test func activeTurnIsReadFromRecentTailBeforeAnyUsageScan() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let reader = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: root)
        let file = root.appending(path: "session.jsonl")
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let timestamp = formatter.string(from: Date())
        let start = "{\"type\":\"event_msg\",\"timestamp\":\"\(timestamp)\",\"payload\":{\"type\":\"task_started\",\"turn_id\":\"fresh\"}}"
        try (String(repeating: "x", count: 2_000_000) + "\n" + start).write(to: file, atomically: true, encoding: .utf8)
        #expect(!reader.readAgentActivity().isActive)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("\n".utf8))
        #expect(reader.readAgentActivity().isActive)
        #expect(reader.bytesRead == 0)
    }

    @Test func codexTurnTrackingIgnoresOldOrCompletedWorkAndKeepsParallelTurns() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let now = Date()
        let reader = LocalTokenUsageReader(claudeRoot: root.appending(path: "none"), codexRoot: root,
            collectionStartedAt: now.addingTimeInterval(-120))
        func event(_ kind: String, _ id: String, _ date: Date = Date()) -> String {
            let stamp = ISO8601DateFormatter().string(from: date)
            return "{\"type\":\"event_msg\",\"timestamp\":\"\(stamp)\",\"payload\":{\"type\":\"\(kind)\",\"turn_id\":\"\(id)\"}}\n"
        }
        let first = root.appending(path: "first.jsonl")
        let second = root.appending(path: "second.jsonl")
        try (event("task_started", "historic", now.addingTimeInterval(-130))
            + event("task_started", "stale", now.addingTimeInterval(-90))
            + event("task_started", "done") + event("task_complete", "done"))
            .write(to: first, atomically: true, encoding: .utf8)
        try #"{"type":"token_usage_record","payload":{"usage":{"total_tokens":250}}}"#
            .write(to: second, atomically: true, encoding: .utf8)
        let idle = reader.readObservation()
        #expect(!reader.readAgentActivity().isActive)
        #expect(idle.snapshot.codexTokens == 250)
        func append(_ line: String, to file: URL) throws {
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(line.utf8))
        }
        try append(event("task_started", "one"), to: first)
        try append("\n" + event("task_started", "two"), to: second)
        #expect(reader.readAgentActivity().isActive)
        try append(event("task_complete", "one"), to: first)
        #expect(reader.readAgentActivity().isActive)
        try append(event("turn_aborted", "two"), to: second)
        #expect(!reader.readAgentActivity().isActive)
    }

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

extension LocalTokenUsageReaderTests {
    /// 2026-11-28: with `~/.claude/projects` a symbolic link (dotfiles, or a QA home linked to the real one), the pet
    /// never saw any work. `FileManager.enumerator` does not descend into a root that is itself a link.
    @Test func transcriptsUnderALinkedRootAreRead() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let real = base.appending(path: "real"), link = base.appending(path: "projects")
        try FileManager.default.createDirectory(at: real.appending(path: "-Users-me-app"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let stamp = ISO8601DateFormatter().string(from: Date())
        let prompt = "{\"type\":\"user\",\"timestamp\":\"\(stamp)\",\"promptId\":\"p\",\"turnOrigin\":\"sdk\"}\n"
        let reply = "{\"type\":\"assistant\",\"timestamp\":\"\(stamp)\",\"message\":{\"id\":\"reply\",\"stop_reason\":\"tool_use\",\"usage\":{\"input_tokens\":10,\"output_tokens\":20}}}\n"
        try (prompt + reply).write(to: real.appending(path: "-Users-me-app/session.jsonl"), atomically: true, encoding: .utf8)
        let reader = LocalTokenUsageReader(claudeRoot: link, codexRoot: base.appending(path: "none"),
            collectionStartedAt: Date().addingTimeInterval(-2))
        #expect(reader.readAgentActivity().isActive)
        #expect(reader.readSnapshot().claudeTokens == 30)
    }
}
