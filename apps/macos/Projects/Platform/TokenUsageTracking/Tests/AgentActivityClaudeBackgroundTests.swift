import Foundation
import Testing
@testable import TokenUsageTracking

/// Claude Code returns a background Bash call at once, ends the turn, and starts a notification turn when the
/// command finishes. Rows mirror Claude Code 2.1 transcripts.
struct AgentActivityClaudeBackgroundTests {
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

    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// Live child processes of `claude` by start time, in seconds after `start`.
    final class ProcessList: @unchecked Sendable {
        var starts: [TimeInterval]
        init(_ starts: [TimeInterval]) { self.starts = starts }
    }

    private func reader(root: URL, children: ProcessList) -> AgentActivityReader {
        AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start,
            childProcesses: { children.starts.map { ChildProcess(parentPID: 1, parentName: "claude", startedAt: start.addingTimeInterval($0)) } })
    }

    /// A prompt whose Bash call at `call` s started task `bstarx8uy` in the background, then the turn ended.
    private func backgroundCommand(call: TimeInterval = 2, output: String = "/private/tmp/claude-501/p/tasks/bstarx8uy.output",
                                   command: String = "make") -> String {
        row(#""type":"user","promptId":"p1","turnOrigin":"human","promptSource":"typed""#, at: call - 1)
            + row(#""type":"assistant","message":{"id":"m1","stop_reason":"tool_use","content":[{"type":"tool_use","id":"bg","name":"Bash","input":{"command":"\#(command)","run_in_background":true}}],"usage":{"input_tokens":10,"output_tokens":20}}"#, at: call)
            + row(#""type":"user","promptId":"p1","toolUseResult":{"stdout":"","backgroundTaskId":"bstarx8uy"},"sourceToolAssistantUUID":"u","message":{"content":[{"type":"tool_result","tool_use_id":"bg","content":"Command running in background with ID: bstarx8uy. Output is being written to: \#(output). You will be notified when it completes."}]}"#, at: call + 0.2)
            + row(#""type":"assistant","message":{"id":"m2","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":1,"output_tokens":1}}"#, at: call + 3)
            + row(#""type":"system","subtype":"turn_duration""#, at: call + 3)
    }

    private let notification = #""type":"user","promptId":"p2","turnOrigin":"task_notification","promptSource":"system","origin":{"kind":"task-notification","producer":"session-task"},"message":{"role":"user","content":"<task-notification>\n<task-id>bstarx8uy</task-id>\n<status>completed</status>\n</task-notification>"}"#

    @Test func aBackgroundCommandKeepsThePetDancingAfterTheTurnEnds() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try write(backgroundCommand(), to: root.appending(path: "s.jsonl"), modifiedAt: 5)
        let children = ProcessList([-86_400, 2])
        let reader = reader(root: root, children: children)

        #expect(reader.read(now: start.addingTimeInterval(120)).isActive)
        #expect(reader.read(now: start.addingTimeInterval(30 * 60)).isActive)
        children.starts = [-86_400]
        #expect(!reader.read(now: start.addingTimeInterval(30 * 60 + 1)).isActive)
    }

    /// A dev server left running is not work: the pet rests once the turn is over (2026-11-27 decision).
    @Test func aBackgroundDevServerDoesNotKeepThePetDancing() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try write(backgroundCommand(command: "cd fe && pnpm dev:only --port 3002 --strictPort"), to: root.appending(path: "s.jsonl"), modifiedAt: 5)
        let reader = reader(root: root, children: ProcessList([2]))
        #expect(!reader.read(now: start.addingTimeInterval(120)).isActive)
        #expect(!reader.read(now: start.addingTimeInterval(30 * 60)).isActive)
    }

    @Test func theNotificationTurnEndsTheCommandAndDancesAndEarnsLikeAPrompt() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "s.jsonl")
        try write(backgroundCommand(), to: file, modifiedAt: 5)
        let reader = reader(root: root, children: ProcessList([2]))
        let before = reader.read(now: start.addingTimeInterval(120))
        #expect(before.isActive)

        try write(row(notification, at: 600)
            + row(#""type":"assistant","message":{"id":"m3","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t3","name":"Read"}],"usage":{"input_tokens":100,"output_tokens":200}}"#, at: 602),
            to: file, modifiedAt: 602)
        let working = reader.read(now: start.addingTimeInterval(605))
        #expect(working.isActive)
        #expect(working.confirmedTokens - before.confirmedTokens == 200)

        try write(row(#""type":"assistant","message":{"id":"m4","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":1,"output_tokens":1}}"#, at: 610),
            to: file, modifiedAt: 610)
        // The command was reported finished, so its still-listed process no longer counts.
        #expect(!reader.read(now: start.addingTimeInterval(620)).isActive)
    }

    /// `/loop`, scheduled wake-ups and a message from another session start a turn with a meta, system-sourced prompt
    /// (Claude Code 2.1.337 rows), after the user's own turn has ended.
    @Test(arguments: [
        #""turnOrigin":"scheduled","promptSource":"system","message":{"role":"user","content":"남은 거 계속 진행"}"#,
        #""turnOrigin":"peer","promptSource":"system","message":{"role":"user","content":"Another Claude session sent a message:\n<cross-session-message from=\"uds:/tmp/cc-socks/1.sock\">x</cross-session-message>"}"#,
    ])
    func aSystemStartedTurnDancesAndEarnsLikeAPrompt(prompt: String) throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "s.jsonl")
        try write(row(#""type":"user","promptId":"p1","turnOrigin":"human","promptSource":"typed""#, at: 1)
            + row(#""type":"assistant","message":{"id":"m1","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":1,"output_tokens":1}}"#, at: 3),
            to: file, modifiedAt: 3)
        let reader = reader(root: root, children: ProcessList([]))
        let before = reader.read(now: start.addingTimeInterval(5))
        #expect(!before.isActive)

        try write(row(#""type":"user","isMeta":true,"promptId":"p3","# + prompt, at: 10)
            + row(#""type":"assistant","message":{"id":"m5","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t5","name":"Bash"}],"usage":{"input_tokens":100,"output_tokens":200}}"#, at: 12),
            to: file, modifiedAt: 12)
        let working = reader.read(now: start.addingTimeInterval(15))
        #expect(working.isActive)
        #expect(working.confirmedTokens - before.confirmedTokens == 200)

        try write(row(#""type":"assistant","message":{"id":"m6","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":1,"output_tokens":1}}"#, at: 20),
            to: file, modifiedAt: 20)
        #expect(!reader.read(now: start.addingTimeInterval(25)).isActive)
    }

    @Test func onlyAProcessStartedDuringTheCallCounts() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try write(backgroundCommand(), to: root.appending(path: "s.jsonl"), modifiedAt: 5)

        // Helpers already running, and the shells of later foreground calls.
        #expect(!reader(root: root, children: ProcessList([-86_400, 0, 30])).read(now: start.addingTimeInterval(120)).isActive)
        #expect(reader(root: root, children: ProcessList([-86_400, 0, 30, 2])).read(now: start.addingTimeInterval(120)).isActive)
    }

    /// Claude Code 2.1.332 moves a foreground Bash call to the background when it outlives its timeout, or a
    /// subagent's 180 s cap: the call has no `run_in_background`, only its result names the task.
    /// Rows from a subagent transcript of 2026-11-29, trimmed; the subagent then waited silently for the notification.
    @Test(arguments: [
        #"Command was moved to the background (ID: bstarx8uy) after running for 180s. Output is being written to: /private/tmp/claude-501/p/tasks/bstarx8uy.output. You will be notified when it completes."#,
        #"Command did not complete within its 120s timeout and was moved to the background (ID: bstarx8uy). Output is being written to: /private/tmp/claude-501/p/tasks/bstarx8uy.output. You will be notified when it completes."#,
    ])
    func aCommandMovedToTheBackgroundKeepsThePetDancing(result: String) throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let subagents = root.appending(path: "s/subagents")
        try FileManager.default.createDirectory(at: subagents, withIntermediateDirectories: true)
        let rows = row(#""type":"user","isSidechain":true,"agentId":"a1","promptId":"p1","message":{"role":"user","content":"Run the tests"}"#, at: 1)
            + row(#""type":"assistant","isSidechain":true,"agentId":"a1","message":{"id":"m1","stop_reason":"tool_use","content":[{"type":"tool_use","id":"toolu_1","name":"Bash","input":{"command":"xcodebuild test -scheme TokenUsageTracking","description":"Run tests"}}],"usage":{"input_tokens":2,"output_tokens":132}}"#, at: 2)
            + row(#""type":"user","isSidechain":true,"agentId":"a1","promptId":"p1","message":{"role":"user","content":[{"tool_use_id":"toolu_1","type":"tool_result","content":"\#(result)","is_error":false}]},"toolUseResult":{"stdout":"","stderr":"","interrupted":false,"isImage":false,"noOutputExpected":false,"backgroundTaskId":"bstarx8uy","subagentCapApplied":true,"timedOutAfterMs":180000},"sourceToolAssistantUUID":"u1""#, at: 182)
            + row(#""type":"assistant","isSidechain":true,"agentId":"a1","message":{"id":"m2","stop_reason":"tool_use","content":[{"type":"text","text":"I'll wait for the completion notification."}],"usage":{"input_tokens":1,"output_tokens":9}}"#, at: 184)
        try write(rows, to: subagents.appending(path: "agent-a1.jsonl"), modifiedAt: 184)
        let children = ProcessList([-86_400, 2])
        let reader = reader(root: root, children: children)

        #expect(reader.read(now: start.addingTimeInterval(300)).isActive)
        #expect(reader.read(now: start.addingTimeInterval(30 * 60)).isActive)
        children.starts = [-86_400]
        #expect(!reader.read(now: start.addingTimeInterval(30 * 60 + 1)).isActive)
    }

    @Test func aForegroundCallStartsNoBackgroundCommand() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        // A call that finished in the foreground: its result names no background task.
        let foreground = backgroundCommand().replacingOccurrences(of: #","run_in_background":true"#, with: "")
            .replacingOccurrences(of: #","backgroundTaskId":"bstarx8uy""#, with: "")

        try write(foreground, to: root.appending(path: "s.jsonl"), modifiedAt: 5)
        #expect(!reader(root: root, children: ProcessList([2])).read(now: start.addingTimeInterval(120)).isActive)
    }

    /// `~/.claude/sessions/<pid>.json` for session `s`, run by this test process so it counts as live.
    private func statusRoot(in root: URL) throws -> URL {
        let folder = root.appending(path: "sessions")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pid = Int(getpid())
        try #"{"pid":\#(pid),"sessionId":"s","status":"idle"}"#.write(to: folder.appending(path: "\(pid).json"), atomically: true, encoding: .utf8)
        return folder
    }

    @Test func onlyTheSessionsOwnClaudeProcessCountsWhenItIsKnown() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let transcripts = root.appending(path: "projects")
        try FileManager.default.createDirectory(at: transcripts, withIntermediateDirectories: true)
        try write(backgroundCommand(), to: transcripts.appending(path: "s.jsonl"), modifiedAt: 5)
        let status = try statusRoot(in: root)
        func reader(parent: Int) -> AgentActivityReader {
            AgentActivityReader(provider: .claude, roots: [transcripts], collectionStartedAt: start, sessionStatusRoot: status,
                childProcesses: { [ChildProcess(parentPID: parent, parentName: "claude", startedAt: start.addingTimeInterval(2))] })
        }

        // Another Claude session's command started in the same second.
        #expect(!reader(parent: Int(getpid()) + 1).read(now: start.addingTimeInterval(120)).isActive)
        #expect(reader(parent: Int(getpid())).read(now: start.addingTimeInterval(120)).isActive)
    }

    @Test func aLiveSessionsCommandStartedBeforeLaunchDancesWithoutEarning() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let transcripts = root.appending(path: "projects")
        try FileManager.default.createDirectory(at: transcripts, withIntermediateDirectories: true)
        try write(backgroundCommand(), to: transcripts.appending(path: "s.jsonl"), modifiedAt: 5)
        let reader = AgentActivityReader(provider: .claude, roots: [transcripts], collectionStartedAt: start.addingTimeInterval(100),
            sessionStatusRoot: try statusRoot(in: root),
            childProcesses: { [ChildProcess(parentPID: Int(getpid()), parentName: "claude", startedAt: start.addingTimeInterval(2))] })

        // Launched long after the transcript was last written, while its command still runs.
        let observed = reader.read(now: start.addingTimeInterval(30 * 60))
        #expect(observed.isActive)
        #expect(observed.confirmedTokens == 0)
    }

    @Test func aProcessThatDoesNotHoldTheTaskOutputIsNotTheCommand() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try write(backgroundCommand(), to: root.appending(path: "s.jsonl"), modifiedAt: 5)
        func reader(openFile: Bool?) -> AgentActivityReader {
            AgentActivityReader(provider: .claude, roots: [root], collectionStartedAt: start,
                childProcesses: { [ChildProcess(parentPID: 1, parentName: "claude", startedAt: start.addingTimeInterval(2), pid: 42)] },
                hasOpenFile: { path, pid in
                    #expect(path == "/private/tmp/claude-501/p/tasks/bstarx8uy.output" && pid == 42)
                    return openFile
                })
        }

        // A sibling started in the same second, e.g. a foreground call's shell.
        #expect(!reader(openFile: false).read(now: start.addingTimeInterval(120)).isActive)
        #expect(reader(openFile: true).read(now: start.addingTimeInterval(120)).isActive)
        // Open files that cannot be listed leave the start-time match standing.
        #expect(reader(openFile: nil).read(now: start.addingTimeInterval(120)).isActive)
    }

    @Test func theOpenFileCheckSeesARealProcessOutput() throws {
        let folder = URL(fileURLWithPath: "/tmp").appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let output = folder.appending(path: "task.output")
        FileManager.default.createFile(atPath: output.path, contents: nil)
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sleep")
        process.arguments = ["10"]
        process.standardOutput = try FileHandle(forWritingTo: output)
        try process.run()
        defer { process.terminate(); process.waitUntilExit() }
        let pid = Int(process.processIdentifier)

        // Claude names `/private/tmp/…`; the kernel and Foundation may each drop or keep `/private`.
        #expect(AgentActivityReader.hasOpenFile("/private" + output.path, pid: pid) == true)
        #expect(AgentActivityReader.hasOpenFile(output.path, pid: pid) == true)
        #expect(AgentActivityReader.hasOpenFile(output.path + ".other", pid: pid) == false)
    }

    @Test func aClaudeWorkCommandDancesUntilItsNotificationForElevenMinutesAtMost() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let work = root.appending(path: "work")
        let projects = work.appending(path: "account/workspace/local_1/.claude/projects")
        try FileManager.default.createDirectory(at: projects.appending(path: "p"), withIntermediateDirectories: true)
        let file = projects.appending(path: "p/s.jsonl")
        try write(backgroundCommand(), to: file, modifiedAt: 5)
        // Work runs commands in a VM: no process on this Mac.
        let reader = AgentActivityReader(provider: .claude, roots: [root.appending(path: "none")], collectionStartedAt: start,
            claudeWorkRoot: work, childProcesses: { [] })

        #expect(reader.read(now: start.addingTimeInterval(120)).isActive)
        #expect(!reader.read(now: start.addingTimeInterval(2.2 + 11 * 60 + 1)).isActive)

        let notified = try makeRoot()
        defer { try? FileManager.default.removeItem(at: notified) }
        let notifiedProjects = notified.appending(path: "a/w/local_1/.claude/projects")
        try FileManager.default.createDirectory(at: notifiedProjects, withIntermediateDirectories: true)
        try write(backgroundCommand() + row(notification, at: 100)
            + row(#""type":"assistant","message":{"id":"m3","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":1,"output_tokens":1}}"#, at: 101),
            to: notifiedProjects.appending(path: "s.jsonl"), modifiedAt: 101)
        let finished = AgentActivityReader(provider: .claude, roots: [], collectionStartedAt: start, claudeWorkRoot: notified,
            childProcesses: { [] })
        #expect(!finished.read(now: start.addingTimeInterval(200)).isActive)
    }

    @Test func aLiveSessionIsReadDeeperThanTheUsualTailForACommandStartedBeforeLaunch() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let transcripts = root.appending(path: "projects")
        try FileManager.default.createDirectory(at: transcripts, withIntermediateDirectories: true)
        // 3 MB of later rows push the call beyond the 2 MB tail a transcript is normally read from, and 3 MB of
        // earlier rows keep it out of the first catch-up chunk.
        let filler = String(repeating: row(#""type":"progress","data":""# + String(repeating: "x", count: 1_000) + #"""#, at: 1), count: 3_000)
        try write(filler + backgroundCommand() + filler, to: transcripts.appending(path: "s.jsonl"), modifiedAt: 6)
        let reader = AgentActivityReader(provider: .claude, roots: [transcripts], collectionStartedAt: start.addingTimeInterval(100),
            sessionStatusRoot: try statusRoot(in: root),
            childProcesses: { [ChildProcess(parentPID: Int(getpid()), parentName: "claude", startedAt: start.addingTimeInterval(2))] })

        // Catching up reads a bounded chunk per poll.
        let observed = (0..<4).map { reader.read(now: start.addingTimeInterval(1_800 + Double($0))) }
        #expect(observed.last?.isActive == true)
        #expect(observed.last?.confirmedTokens == 0)
    }

    /// Launches a real shell standing in for `claude` that runs a command, read with the real process list.
    /// Skipped when macOS refuses to run the copied shell.
    @Test func aRealBackgroundCommandOfClaudeKeepsThePetDancingUntilItEnds() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        // The kernel names a process after its executable file, so the shell is copied and signed ad hoc.
        // A unique parent name keeps live claude sessions on this Mac from adding their own children.
        let parentName = "claudet" + UUID().uuidString.prefix(8).lowercased()
        let claude = root.appending(path: parentName)
        try FileManager.default.copyItem(at: URL(filePath: "/bin/zsh"), to: claude)
        guard run("/usr/bin/codesign", ["--force", "--sign", "-", claude.path]) == 0,
              run(claude.path, ["-c", "exit 0"]) == 0 else { return }

        let launch = Date().timeIntervalSince(start)
        let shell = Process()
        shell.executableURL = claude
        shell.arguments = ["-c", "/bin/sleep 30; :"]
        // Claude Code points the command's output at its task file, which identifies the command's process.
        let output = root.appending(path: "bstarx8uy.output")
        FileManager.default.createFile(atPath: output.path, contents: nil)
        shell.standardOutput = try FileHandle(forWritingTo: output)
        try shell.run()
        defer { if shell.isRunning { shell.terminate(); shell.waitUntilExit() } }
        Thread.sleep(forTimeInterval: 0.3)
        let transcripts = root.appending(path: "projects")
        try FileManager.default.createDirectory(at: transcripts, withIntermediateDirectories: true)
        try write(backgroundCommand(call: launch, output: output.path), to: transcripts.appending(path: "s.jsonl"), modifiedAt: launch + 3)
        let reader = AgentActivityReader(provider: .claude, roots: [transcripts], collectionStartedAt: start,
            childProcesses: {
                AgentActivityReader.runningChildProcesses().filter { $0.parentName == parentName }
                    .map { ChildProcess(parentPID: $0.parentPID, parentName: "claude", startedAt: $0.startedAt, pid: $0.pid) }
            })

        #expect(reader.read(now: start.addingTimeInterval(launch + 120)).isActive)
        shell.terminate()
        shell.waitUntilExit()
        #expect(!reader.read(now: start.addingTimeInterval(launch + 121)).isActive)
    }

    private func run(_ path: String, _ arguments: [String]) -> Int32? {
        let process = Process()
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        process.waitUntilExit()
        return process.terminationReason == .exit ? process.terminationStatus : nil
    }
}
