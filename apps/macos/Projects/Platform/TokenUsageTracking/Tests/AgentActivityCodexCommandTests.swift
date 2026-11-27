import Foundation
import Testing
@testable import TokenUsageTracking

/// Codex can start a command in the background and write nothing to the rollout until it finishes.
struct AgentActivityCodexCommandTests {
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

    private func reader(root: URL, children: ProcessList) -> AgentActivityReader {
        AgentActivityReader(provider: .codex, roots: [root], collectionStartedAt: start,
            childProcesses: { children.starts.map { ChildProcess(parentPID: 1, parentName: "codex", startedAt: start.addingTimeInterval($0)) } })
    }

    /// Live Codex child processes by start time, in seconds after `start`.
    final class ProcessList: @unchecked Sendable {
        var starts: [TimeInterval]
        init(_ starts: [TimeInterval]) { self.starts = starts }
    }

    private func execChunk(_ fields: String) -> String {
        // Code mode returns each exec result as a JSON text item after its own status line.
        let chunk = "{\\\"chunk_id\\\":\\\"c\\\",\\\"wall_time_seconds\\\":1.0,\(fields),\\\"output\\\":\\\"\\\"}"
        return #"[{"type":"input_text","text":"Script completed\nWall time 1.2 seconds\nOutput:\n"},{"type":"input_text","text":""# + chunk + #""}]"#
    }

    /// A turn whose call started a command at 11 s and returned at 12 s while it kept running.
    private func runningCommand(in root: URL) throws -> URL {
        let file = root.appending(path: "rollout.jsonl")
        try write(row(#""type":"event_msg","payload":{"type":"task_started","turn_id":"turn"}"#, at: 10)
            + row(#""type":"response_item","payload":{"type":"custom_tool_call","name":"exec","call_id":"c1","input":""}"#, at: 11)
            + row(#""type":"response_item","payload":{"type":"custom_tool_call_output","call_id":"c1","output":"# + execChunk(#"\"session_id\":45744"#) + "}", at: 12)
            + row(#""type":"event_msg","payload":{"type":"token_count","turn_id":"turn"}"#, at: 12),
            to: file, modifiedAt: 12)
        return file
    }

    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @Test func aRunningCommandKeepsThePetDancingUntilItsProcessEnds() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try runningCommand(in: root)
        let children = ProcessList([-86_400, 11])
        let reader = reader(root: root, children: children)

        #expect(reader.read(now: start.addingTimeInterval(120)).isActive)
        // Past the 11-minute limit of the other quiet-turn rules, and after a folder rescan that skips old files.
        #expect(reader.read(now: start.addingTimeInterval(30 * 60)).isActive)
        children.starts = [-86_400]
        #expect(!reader.read(now: start.addingTimeInterval(30 * 60 + 1)).isActive)
    }

    /// A dev server is not work, and polling it later does not make it one; a build started by the same call still is
    /// (2026-11-27 decision). Each command process is judged by its own command line.
    @Test func aBackgroundDevServerDoesNotKeepThePetDancingButABuildBesideItDoes() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try runningCommand(in: root)
        let lines = [7: "/bin/zsh -lc pnpm run dev", 8: "/bin/zsh -lc xcodebuild test"]
        let live = ProcessList([11])
        var pids = [7]
        let reader = AgentActivityReader(provider: .codex, roots: [root], collectionStartedAt: start,
            childProcesses: { pids.map { ChildProcess(parentPID: 1, parentName: "codex", startedAt: start.addingTimeInterval(live.starts[0]), pid: $0) } },
            hasOpenFile: { _, _ in nil },
            serviceProbe: ServiceProcessProbe(arguments: { lines[$0] }, isListening: { _ in false }, cpuSeconds: { _ in 0 }))
        #expect(!reader.read(now: start.addingTimeInterval(30 * 60)).isActive)
        try write(row(#""type":"response_item","payload":{"type":"custom_tool_call","name":"exec","call_id":"c2","input":"text(await tools.write_stdin({session_id:45744}))"}"#, at: 1_801)
            + row(#""type":"response_item","payload":{"type":"custom_tool_call_output","call_id":"c2","output":"# + execChunk(#"\"session_id\":45744"#) + "}", at: 1_802),
            to: file, modifiedAt: 1_802)
        #expect(!reader.read(now: start.addingTimeInterval(1_922)).isActive) // Past the 60 s the poll itself keeps the turn alive.

        let second = root.appending(path: "second")
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        _ = try runningCommand(in: second)
        pids = [7, 8]
        let both = AgentActivityReader(provider: .codex, roots: [second], collectionStartedAt: start,
            childProcesses: { pids.map { ChildProcess(parentPID: 1, parentName: "codex", startedAt: start.addingTimeInterval(11), pid: $0) } },
            hasOpenFile: { _, _ in nil },
            serviceProbe: ServiceProcessProbe(arguments: { lines[$0] }, isListening: { _ in false }, cpuSeconds: { _ in 0 }))
        #expect(both.read(now: start.addingTimeInterval(30 * 60)).isActive)
    }

    @Test func codexReportingTheCommandFinishedStopsTheDance() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try runningCommand(in: root)
        let reader = reader(root: root, children: ProcessList([11]))
        #expect(reader.read(now: start.addingTimeInterval(120)).isActive)

        try write(row(#""type":"event_msg","payload":{"type":"item_completed","turn_id":"turn","item":{"type":"CommandExecution","process_id":"45744","exit_code":0}}"#, at: 130),
            to: file, modifiedAt: 130)
        #expect(!reader.read(now: start.addingTimeInterval(200)).isActive)
    }

    @Test func aPollThatSeesTheExitCodeStopsTheDance() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try runningCommand(in: root)
        let reader = reader(root: root, children: ProcessList([11]))
        #expect(reader.read(now: start.addingTimeInterval(120)).isActive)

        try write(row(#""type":"response_item","payload":{"type":"custom_tool_call","name":"exec","call_id":"c2","input":""}"#, at: 130)
            + row(#""type":"response_item","payload":{"type":"custom_tool_call_output","call_id":"c2","output":"# + execChunk(#"\"session_id\":45744,\"exit_code\":0"#) + "}", at: 131),
            to: file, modifiedAt: 131)
        #expect(!reader.read(now: start.addingTimeInterval(200)).isActive)
    }

    @Test func aPlainExecCallReportsItsRunningCommandAsText() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try write(row(#""type":"event_msg","payload":{"type":"task_started","turn_id":"turn"}"#, at: 10)
            + row(#""type":"response_item","payload":{"type":"function_call","name":"exec_command","call_id":"c1"}"#, at: 11)
            + row(#""type":"response_item","payload":{"type":"function_call_output","call_id":"c1","output":"Chunk ID: c\nProcess running with session ID 7\nOutput:\n"}"#, at: 12),
            to: root.appending(path: "rollout.jsonl"), modifiedAt: 12)

        #expect(reader(root: root, children: ProcessList([11])).read(now: start.addingTimeInterval(120)).isActive)
    }

    @Test func onlyAProcessStartedDuringTheCallCounts() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try runningCommand(in: root)

        // Helpers that were already running, and processes started later by other work.
        #expect(!reader(root: root, children: ProcessList([-86_400, 5, 60])).read(now: start.addingTimeInterval(120)).isActive)
        #expect(reader(root: root, children: ProcessList([-86_400, 5, 60, 11])).read(now: start.addingTimeInterval(120)).isActive)
    }

    @Test func aTurnWithoutARunningCommandIgnoresNewProcesses() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try write(row(#""type":"event_msg","payload":{"type":"task_started","turn_id":"turn"}"#, at: 10)
            + row(#""type":"response_item","payload":{"type":"custom_tool_call","name":"exec","call_id":"c1","input":""}"#, at: 11)
            + row(#""type":"response_item","payload":{"type":"custom_tool_call_output","call_id":"c1","output":"# + execChunk(#"\"exit_code\":0"#) + "}", at: 12),
            to: root.appending(path: "rollout.jsonl"), modifiedAt: 12)

        // An MCP server or another session's command started by the same Codex process.
        #expect(!reader(root: root, children: ProcessList([11, 30])).read(now: start.addingTimeInterval(120)).isActive)
    }

    @Test func aCompletedTurnRestsWhileItsCommandStillRuns() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try runningCommand(in: root)
        let reader = reader(root: root, children: ProcessList([11]))
        #expect(reader.read(now: start.addingTimeInterval(120)).isActive)

        try write(row(#""type":"event_msg","payload":{"type":"task_complete","turn_id":"turn"}"#, at: 130),
            to: file, modifiedAt: 130)
        #expect(!reader.read(now: start.addingTimeInterval(131)).isActive)
    }

    @Test func aTurnWaitingForTheUserRestsEvenWithACommandRunning() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try runningCommand(in: root)
        let reader = reader(root: root, children: ProcessList([11]))
        #expect(reader.read(now: start.addingTimeInterval(120)).isActive)

        try write(row(#""type":"response_item","payload":{"type":"function_call","name":"request_user_input","call_id":"ask"}"#, at: 121),
            to: file, modifiedAt: 121)
        #expect(!reader.read(now: start.addingTimeInterval(180)).isActive)
    }

    @Test func aCommandStillRunningIntoTheNextTurnKeepsThatTurnDancing() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try runningCommand(in: root)
        let reader = reader(root: root, children: ProcessList([11]))
        try write(row(#""type":"event_msg","payload":{"type":"task_complete","turn_id":"turn"}"#, at: 130),
            to: file, modifiedAt: 130)
        #expect(!reader.read(now: start.addingTimeInterval(131)).isActive)

        try write(row(#""type":"event_msg","payload":{"type":"task_started","turn_id":"next"}"#, at: 200),
            to: file, modifiedAt: 200)
        #expect(reader.read(now: start.addingTimeInterval(400)).isActive)
    }

    @Test func aCommandStartedBeforeLaunchDancesWithoutEarning() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try runningCommand(in: root)
        let reader = AgentActivityReader(provider: .codex, roots: [root], collectionStartedAt: start.addingTimeInterval(100),
            childProcesses: { [ChildProcess(parentPID: 1, parentName: "codex", startedAt: start.addingTimeInterval(11))] })

        let observed = reader.read(now: start.addingTimeInterval(30 * 60))
        #expect(observed.isActive)
        #expect(observed.confirmedTokens == 0)
    }

    /// The pet was relaunched while Codex kept working (2026-11-27): the turn started before launch and only
    /// tool calls follow. Like Claude's resumed turn (922c420), it dances without earning and stops when it ends.
    @Test func aTurnStartedBeforeLaunchDancesWhileItWorksWithoutEarning() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "rollout.jsonl")
        let usage = #"{"total_token_usage":{"input_tokens":900,"output_tokens":100},"last_token_usage":{"input_tokens":90,"output_tokens":10}}"#
        try write(row(#""type":"event_msg","payload":{"type":"task_started","turn_id":"turn"}"#, at: 10), to: file, modifiedAt: 10)
        let reader = AgentActivityReader(provider: .codex, roots: [root], collectionStartedAt: start.addingTimeInterval(100),
            childProcesses: { [] })
        #expect(!reader.read(now: start.addingTimeInterval(105)).isActive)
        try write(row(#""type":"response_item","payload":{"type":"custom_tool_call","name":"exec","call_id":"c1","input":""}"#, at: 110)
            + row(#""type":"response_item","payload":{"type":"custom_tool_call_output","call_id":"c1","output":"done"}"#, at: 111)
            + row(#""type":"event_msg","payload":{"type":"item_completed","turn_id":"turn","item":{"type":"Reasoning"}}"#, at: 112)
            + row(#""type":"event_msg","payload":{"type":"token_count","turn_id":"turn","info":"# + usage + "}}", at: 112)
            + row(#""type":"event_msg","payload":{"type":"token_count","info":"# + usage + "}}", at: 113),
            to: file, modifiedAt: 113)
        let working = reader.read(now: start.addingTimeInterval(115))
        #expect(working.isActive)
        #expect(working.confirmedTokens == 0)
        try write(row(#""type":"event_msg","payload":{"type":"task_complete","turn_id":"turn"}"#, at: 120), to: file, modifiedAt: 120)
        #expect(!reader.read(now: start.addingTimeInterval(125)).isActive)
    }

    @Test func aTurnFinishedBeforeLaunchLeavesNoCommandBehind() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try runningCommand(in: root)
        try write(row(#""type":"event_msg","payload":{"type":"task_complete","turn_id":"turn"}"#, at: 20),
            to: file, modifiedAt: 20)
        let reader = AgentActivityReader(provider: .codex, roots: [root], collectionStartedAt: start.addingTimeInterval(100),
            childProcesses: { [ChildProcess(parentPID: 1, parentName: "codex", startedAt: start.addingTimeInterval(11))] })

        #expect(!reader.read(now: start.addingTimeInterval(300)).isActive)
    }

    /// Launches a real shell standing in for `codex` that runs a command, read with the real process list.
    /// Skipped when macOS refuses to run the copied shell.
    @Test func aRealCommandLaunchedByCodexKeepsThePetDancingUntilItEnds() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        // The kernel names a process after its executable file, so the shell is copied, not linked.
        // A copied system binary loses its platform signature and is killed until it is signed ad hoc.
        // A unique parent name keeps live codex sessions on this Mac from adding their own children.
        let parentName = "codext" + UUID().uuidString.prefix(8).lowercased()
        let codex = root.appending(path: parentName)
        try FileManager.default.copyItem(at: URL(filePath: "/bin/zsh"), to: codex)
        guard run("/usr/bin/codesign", ["--force", "--sign", "-", codex.path]) == 0,
              run(codex.path, ["-c", "exit 0"]) == 0 else { return }

        let launch = Date().timeIntervalSince(start)
        let shell = Process()
        shell.executableURL = codex
        shell.arguments = ["-c", "/bin/sleep 30; :"]
        try shell.run()
        defer { if shell.isRunning { shell.terminate(); shell.waitUntilExit() } }
        Thread.sleep(forTimeInterval: 0.3)
        let rollout = root.appending(path: "sessions/rollout.jsonl")
        try FileManager.default.createDirectory(at: rollout.deletingLastPathComponent(), withIntermediateDirectories: true)
        try write(row(#""type":"event_msg","payload":{"type":"task_started","turn_id":"turn"}"#, at: launch - 1)
            + row(#""type":"response_item","payload":{"type":"custom_tool_call","name":"exec","call_id":"c1","input":""}"#, at: launch - 0.5)
            + row(#""type":"response_item","payload":{"type":"custom_tool_call_output","call_id":"c1","output":"# + execChunk(#"\"session_id\":1"#) + "}", at: launch + 0.5),
            to: rollout, modifiedAt: launch + 0.5)
        let reader = AgentActivityReader(provider: .codex, roots: [rollout.deletingLastPathComponent()], collectionStartedAt: start,
            childProcesses: {
                AgentActivityReader.runningChildProcesses().filter { $0.parentName == parentName }
                    .map { ChildProcess(parentPID: $0.parentPID, parentName: "codex", startedAt: $0.startedAt) }
            })

        // Read as if the rollout had been quiet for two minutes; the sleep is still running.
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
