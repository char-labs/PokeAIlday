import Foundation
import Testing
@testable import TokenUsageTracking

/// Spec 2026-12-02-agent-home-discovery: report — Codex run through an alias and agents run from Orca were not
/// tracked. Codex writes `$CODEX_HOME/sessions` and Claude Code `$CLAUDE_CONFIG_DIR/projects`; the app read fixed folders.
struct AgentHomeDiscoveryTests {
    private final class Homes: @unchecked Sendable { var value = AgentHomes() }

    private func processArguments(argc: Int32, executable: String, _ strings: [String]) -> [UInt8] {
        var buffer = withUnsafeBytes(of: argc) { Array($0) }
        buffer += Array(executable.utf8) + [0, 0, 0]
        for string in strings { buffer += Array(string.utf8) + [0] }
        return buffer + [0]
    }

    private func codexEvent(_ payload: String, secondsAgo: TimeInterval = 0) -> String {
        let stamp = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-secondsAgo))
        return "{\"type\":\"event_msg\",\"timestamp\":\"\(stamp)\",\"payload\":{\(payload)}}\n"
    }

    private func codexUsage(_ total: Int) -> String {
        codexEvent(#""type":"token_count","info":{"total_token_usage":{"input_tokens":\#(total),"cached_input_tokens":0,"output_tokens":0}}"#)
    }

    private func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
    }

    private func append(_ text: String, to file: URL) throws {
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd(); try handle.write(contentsOf: Data(text.utf8))
    }

    @Test func onlyTheHomeVariablesOfAgentProcessesAreKept() throws {
        let environment = ["PATH=/usr/bin", "OPENAI_API_KEY=secret", "CLAUDE_CONFIG_DIR=/Users/me/.claude-work",
                           "CODEX_HOME=/Users/me/.codex-work", "COPILOT_HOME=/Users/me/.copilot-work"]
        // An npm install runs Claude Code as `node /usr/local/bin/claude` through the bin link's shebang.
        let node = processArguments(argc: 2, executable: "/usr/local/bin/node", ["node", "/usr/local/bin/claude"] + environment)
        let parsed = try #require(AgentHomes.parse(node))
        #expect(parsed.arguments == ["node", "/usr/local/bin/claude"])
        #expect(parsed.environment == ["CLAUDE_CONFIG_DIR": "/Users/me/.claude-work", "CODEX_HOME": "/Users/me/.codex-work",
                                       "COPILOT_HOME": "/Users/me/.copilot-work"])
        #expect(AgentHomes.homes(name: "node", processArguments: node)
            == AgentHomes(claude: [URL(fileURLWithPath: "/Users/me/.claude-work", isDirectory: true)]))

        // The native install runs as `claude` from a file named for its version, which is also its kernel name.
        let native = processArguments(argc: 2, executable: "/Users/me/.local/share/claude/versions/2.1.322", ["claude", "--resume"] + environment)
        #expect(AgentHomes.isCandidate("2.1.322") && !AgentHomes.isCandidate("zsh"))
        #expect(AgentHomes.homes(name: "2.1.322", processArguments: native)
            == AgentHomes(claude: [URL(fileURLWithPath: "/Users/me/.claude-work", isDirectory: true)]))

        let codex = processArguments(argc: 1, executable: "/opt/homebrew/bin/codex",
                                     ["/usr/local/lib/node_modules/@openai/codex/vendor/aarch64-apple-darwin/codex/codex"] + environment)
        #expect(AgentHomes.homes(name: "codex", processArguments: codex)
            == AgentHomes(codex: [URL(fileURLWithPath: "/Users/me/.codex-work", isDirectory: true)]))
        let copilotHome = AgentHomes(copilot: [URL(fileURLWithPath: "/Users/me/.copilot-work", isDirectory: true)])
        let copilot = processArguments(argc: 1, executable: "/opt/homebrew/bin/copilot", ["copilot"] + environment)
        #expect(AgentHomes.isCandidate("copilot") && AgentHomes.homes(name: "copilot", processArguments: copilot) == copilotHome)
        let npm = processArguments(argc: 2, executable: "/usr/local/bin/node",
                                   ["node", "/usr/local/lib/node_modules/@github/copilot/npm-loader.js"] + environment)
        #expect(AgentHomes.homes(name: "node", processArguments: npm) == copilotHome)
        // Another program carrying the variables (a dev server, a test) names no agent home.
        let server = processArguments(argc: 2, executable: "/usr/local/bin/node", ["node", "/srv/server.js"] + environment)
        #expect(AgentHomes.homes(name: "node", processArguments: server) == AgentHomes())
        let relative = processArguments(argc: 1, executable: "/opt/homebrew/bin/codex", ["codex", "CODEX_HOME=work"])
        #expect(AgentHomes.homes(name: "codex", processArguments: relative) == AgentHomes())
    }

    @Test func aSettledProcessIsReadOnceButANewOrReplacedOneIsReadAgain() {
        let now = Date()
        func agent(_ pid: pid_t, age: TimeInterval, name: String = "codex") -> AgentHomes.Candidate {
            .init(pid: pid, startedAt: now.timeIntervalSince1970 - age, name: name)
        }
        var known: [AgentHomes.Candidate: AgentHomes] = [:]
        var reads: [pid_t] = []
        func look(_ candidates: [AgentHomes.Candidate], home: String = "/a") -> AgentHomes {
            reads = []
            return AgentHomes.running(known: &known, now: now, candidates: { candidates }) { pid in
                reads.append(pid)
                return processArguments(argc: 1, executable: "/bin/codex", ["codex", "CODEX_HOME=\(home)"])
            }
        }
        let a = AgentHomes(codex: [URL(fileURLWithPath: "/a", isDirectory: true)])
        let b = AgentHomes(codex: [URL(fileURLWithPath: "/b", isDirectory: true)])
        let settled = agent(1, age: 60), young = agent(2, age: 1)
        #expect(look([settled, young]) == a)
        #expect(reads == [1, 2])
        #expect(look([settled, young]) == a)
        #expect(reads == [2])
        // A reused pid, and a process that became another program.
        #expect(look([agent(1, age: 30)], home: "/b") == b)
        #expect(look([agent(1, age: 30, name: "node")]) == AgentHomes())
        #expect(reads == [1])
        // A process that ended is forgotten.
        #expect(look([]) == AgentHomes())
        #expect(known.isEmpty)
    }

    /// 2026-12-02 real-app check: `codex exec` in a new alias home finished in 3 seconds, between two looks at the
    /// process list. A folder seen once is kept across launches, so the next short run is read from the first scan.
    @Test func aFolderSeenOnceIsReadAfterARelaunchWithoutItsProcess() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "AgentHomeDiscoveryTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let alias = root.appending(path: "codex-work", directoryHint: .isDirectory)
        let removed = root.appending(path: "claude-gone", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: alias, withIntermediateDirectories: true)
        let seen = AgentHomes(codex: [alias], claude: [removed], copilot: [alias])
        #expect(AgentHomeDiscovery(interval: 0, defaults: defaults) { seen }.homes() == seen)

        // Relaunched with no agent running: the folder that still exists is known before any process is seen.
        let relaunched = AgentHomeDiscovery(interval: 0, defaults: defaults) { AgentHomes() }
        #expect(relaunched.homes() == AgentHomes(codex: [alias], copilot: [alias]))
        let rollout = alias.appending(path: "sessions/2026/12/02/rollout-short.jsonl")
        try write("{\"type\":\"session_meta\",\"payload\":{\"id\":\"short\"}}\n" + codexUsage(1_000), to: rollout)
        let reader = LocalTokenUsageReader(claudeRoot: root.appending(path: "claude"), codexRoot: root.appending(path: "codex"),
            collectionStartedAt: Date(), homeDiscovery: relaunched)
        #expect(reader.readObservation().snapshot.codexTokens == 1_000)
        try append(codexUsage(4_000), to: rollout)
        #expect(reader.readObservation().newlyObservedTokens == 3_000)
    }

    @Test func aCodexTurnInAnAliasHomeMakesThePetWork() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let alias = root.appending(path: "codex-work", directoryHint: .isDirectory)
        try write(codexEvent(#""type":"task_started","turn_id":"turn""#), to: alias.appending(path: "sessions/2026/12/02/rollout-a.jsonl"))
        func reader(_ homes: AgentHomes) -> LocalTokenUsageReader {
            LocalTokenUsageReader(claudeRoot: root.appending(path: "claude"), codexRoot: root.appending(path: "codex/sessions"),
                collectionStartedAt: Date().addingTimeInterval(-60), homeDiscovery: AgentHomeDiscovery(interval: 0) { homes })
        }
        #expect(!reader(AgentHomes()).readAgentActivity().isActive)
        #expect(reader(AgentHomes(codex: [alias])).readAgentActivity().isActive)
    }

    @Test func aClaudeProfileWithItsOwnProjectsFolderIsReadWithItsStatusFiles() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let profile = root.appending(path: "orca/claude-profiles/a/home", directoryHint: .isDirectory)
        func row(_ fields: String, secondsAgo: TimeInterval) -> String {
            "{\"timestamp\":\"\(ISO8601DateFormatter().string(from: Date().addingTimeInterval(-secondsAgo)))\",\(fields)}\n"
        }
        // A prompt followed by a running tool call, as in AgentActivityToolWaitTests.
        try write(row(#""type":"user","promptId":"work","turnOrigin":"human","promptSource":"typed""#, secondsAgo: 3)
            + row(#""type":"assistant","message":{"id":"call","stop_reason":"tool_use","content":[{"type":"tool_use","id":"bash"}],"usage":{"input_tokens":10,"output_tokens":20}}"#, secondsAgo: 2),
                  to: profile.appending(path: "projects/-work/s.jsonl"))
        let reader = LocalTokenUsageReader(claudeRoot: root.appending(path: "claude/projects"), codexRoot: root.appending(path: "codex"),
            collectionStartedAt: Date().addingTimeInterval(-60),
            homeDiscovery: AgentHomeDiscovery(interval: 0) { AgentHomes(claude: [profile]) })
        #expect(reader.readAgentActivity().isActive)
        // The profile's status file shows a permission prompt: the pet rests.
        try write("{\"pid\":\(getpid()),\"sessionId\":\"s\",\"status\":\"waiting\"}", to: profile.appending(path: "sessions/\(getpid()).json"))
        #expect(!reader.readAgentActivity().isActive)
    }

    @Test func aHomeFoundLaterBringsItsHistoryAsABaseline() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let alias = root.appending(path: "codex-work", directoryHint: .isDirectory)
        let rollout = alias.appending(path: "sessions/2026/12/01/rollout-old.jsonl")
        try write("{\"type\":\"session_meta\",\"payload\":{\"id\":\"old\"}}\n" + codexUsage(5_000), to: rollout)
        let homes = Homes()
        let reader = LocalTokenUsageReader(claudeRoot: root.appending(path: "claude"), codexRoot: root.appending(path: "codex"),
            collectionStartedAt: Date(), homeDiscovery: AgentHomeDiscovery(interval: 0) { homes.value })
        #expect(reader.readObservation().snapshot.codexTokens == 0)
        homes.value.codex = [alias]
        let found = reader.readObservation()
        #expect(found.snapshot.codexTokens == 0 && found.newlyObservedTokens == 0)
        try append(codexUsage(7_000), to: rollout)
        let grown = reader.readObservation()
        #expect(grown.snapshot.codexTokens == 2_000 && grown.newlyObservedTokens == 2_000)
    }

    @Test func aHardlinkedRolloutInTwoHomesIsCountedOnce() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let rollout = root.appending(path: "codex/sessions/2026/12/02/rollout-a.jsonl")
        try write("{\"type\":\"session_meta\",\"payload\":{\"id\":\"a\"}}\n", to: rollout)
        // Orca mirrors `~/.codex/sessions` into its runtime home with hardlinks.
        let mirror = root.appending(path: "orca/codex-runtime-home/home", directoryHint: .isDirectory)
        let mirrored = mirror.appending(path: "sessions/2026/12/02/rollout-a.jsonl")
        try FileManager.default.createDirectory(at: mirrored.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.linkItem(at: rollout, to: mirrored)
        let started = Date().addingTimeInterval(-40)
        func reader(_ homes: AgentHomes) -> LocalTokenUsageReader {
            LocalTokenUsageReader(claudeRoot: root.appending(path: "claude"), codexRoot: root.appending(path: "codex/sessions"),
                collectionStartedAt: started, homeDiscovery: AgentHomeDiscovery(interval: 0) { homes })
        }
        let single = reader(AgentHomes()), linked = reader(AgentHomes(codex: [mirror]))
        _ = single.readObservation(); _ = linked.readObservation()
        try append(codexEvent(#""type":"task_started","turn_id":"turn""#, secondsAgo: 15)
            + codexEvent(#""type":"token_count","info":{"total_token_usage":{"input_tokens":3000,"output_tokens":300},"last_token_usage":{"input_tokens":3000,"output_tokens":300}}"#, secondsAgo: 14)
            + codexEvent(#""type":"task_complete","turn_id":"turn""#, secondsAgo: 12), to: rollout)
        #expect(linked.readObservation().snapshot.codexTokens == 3_300)
        #expect(single.readObservation().snapshot.codexTokens == 3_300)
        let confirmed = linked.readAgentActivity().confirmedTokens
        #expect(confirmed > 0 && confirmed == single.readAgentActivity().confirmedTokens)
    }
}
