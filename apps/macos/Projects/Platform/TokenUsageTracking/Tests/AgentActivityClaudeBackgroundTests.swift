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
    private func backgroundCommand(call: TimeInterval = 2) -> String {
        row(#""type":"user","promptId":"p1","turnOrigin":"human","promptSource":"typed""#, at: call - 1)
            + row(#""type":"assistant","message":{"id":"m1","stop_reason":"tool_use","content":[{"type":"tool_use","id":"bg","name":"Bash","input":{"command":"make","run_in_background":true}}],"usage":{"input_tokens":10,"output_tokens":20}}"#, at: call)
            + row(#""type":"user","promptId":"p1","toolUseResult":{"stdout":"","backgroundTaskId":"bstarx8uy"},"sourceToolAssistantUUID":"u","message":{"content":[{"type":"tool_result","tool_use_id":"bg","content":"Command running in background with ID: bstarx8uy."}]}"#, at: call + 0.2)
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
        #expect(working.confirmedTokens - before.confirmedTokens == 300)

        try write(row(#""type":"assistant","message":{"id":"m4","stop_reason":"end_turn","content":[{"type":"text","text":"x"}],"usage":{"input_tokens":1,"output_tokens":1}}"#, at: 610),
            to: file, modifiedAt: 610)
        // The command was reported finished, so its still-listed process no longer counts.
        #expect(!reader.read(now: start.addingTimeInterval(620)).isActive)
    }

    @Test func onlyAProcessStartedDuringTheCallCounts() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try write(backgroundCommand(), to: root.appending(path: "s.jsonl"), modifiedAt: 5)

        // Helpers already running, and the shells of later foreground calls.
        #expect(!reader(root: root, children: ProcessList([-86_400, 0, 30])).read(now: start.addingTimeInterval(120)).isActive)
        #expect(reader(root: root, children: ProcessList([-86_400, 0, 30, 2])).read(now: start.addingTimeInterval(120)).isActive)
    }

    @Test func aForegroundCallStartsNoBackgroundCommand() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let foreground = backgroundCommand().replacingOccurrences(of: #","run_in_background":true"#, with: "")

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
        try shell.run()
        defer { if shell.isRunning { shell.terminate(); shell.waitUntilExit() } }
        Thread.sleep(forTimeInterval: 0.3)
        let transcripts = root.appending(path: "projects")
        try FileManager.default.createDirectory(at: transcripts, withIntermediateDirectories: true)
        try write(backgroundCommand(call: launch), to: transcripts.appending(path: "s.jsonl"), modifiedAt: launch + 3)
        let reader = AgentActivityReader(provider: .claude, roots: [transcripts], collectionStartedAt: start,
            childProcesses: {
                AgentActivityReader.runningChildProcesses().filter { $0.parentName == parentName }
                    .map { ChildProcess(parentPID: $0.parentPID, parentName: "claude", startedAt: $0.startedAt) }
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
