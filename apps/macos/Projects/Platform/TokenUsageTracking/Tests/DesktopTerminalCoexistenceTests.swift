import Foundation
import PetDomain
import Testing
@testable import TokenUsageTracking

struct DesktopTerminalCoexistenceTests {
    @Test func desktopAndNestedTerminalSessionsKeepAllCliCreditsWithoutDoubleCompanionTime() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let claudeRoot = root.appending(path: "claude")
        let codexRoot = root.appending(path: "codex")
        let parent = claudeRoot.appending(path: "orca/project/session.jsonl")
        let agent = claudeRoot.appending(path: "orca/project/subagents/agent.jsonl")
        let codexFile = codexRoot.appending(path: "tmux/parallel/session.jsonl")
        for file in [parent, agent, codexFile] {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        func claude(_ id: String, _ tokens: Int) -> String {
            "{\"type\":\"assistant\",\"sessionId\":\"\(id)\",\"message\":{\"id\":\"\(id)-message\",\"usage\":{\"input_tokens\":\(tokens),\"output_tokens\":0}}}\n"
        }
        func codex(_ tokens: Int) -> String {
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":\(tokens),\"cached_input_tokens\":0,\"output_tokens\":0}}}}\n"
        }
        func append(_ text: String, to file: URL) throws {
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd(); try handle.write(contentsOf: Data(text.utf8))
        }
        try claude("parent", 0).write(to: parent, atomically: true, encoding: .utf8)
        try claude("subagent", 0).write(to: agent, atomically: true, encoding: .utf8)
        try ("{\"type\":\"session_meta\",\"payload\":{\"id\":\"tmux-session\"}}\n" + codex(0))
            .write(to: codexFile, atomically: true, encoding: .utf8)
        let reader = LocalTokenUsageReader(claudeRoot: claudeRoot, codexRoot: codexRoot)
        let outboxURL = root.appending(path: "outbox.json")
        let outbox = try ActivityOutbox(fileURL: outboxURL)
        let owner = UUID()
        try outbox.observe(accountId: owner, sources: reader.readObservation().activitySources, epochId: nil)
        var desktop = DesktopActivityTracker()
        let now = Date(timeIntervalSince1970: 1000)
        for second in [0.0, 2.0, 4.0] {
            desktop.observe(bundleID: "com.anthropic.claudefordesktop", idleSeconds: 0,
                sessionActive: true, cliObserved: false, now: now.addingTimeInterval(second))
        }
        try append(claude("parent", 1000), to: parent)
        try append(claude("subagent", 500), to: agent)
        try append(codex(2000), to: codexFile)
        let observation = reader.readObservation()
        #expect(observation.newlyObservedTokens == 3500)
        #expect(observation.activitySources.count == 3)
        desktop.observe(bundleID: "com.openai.chat", idleSeconds: 0, sessionActive: true,
            cliObserved: observation.newlyObservedTokens > 0, now: now.addingTimeInterval(6))
        #expect(desktop.isActive)
        let companionSeconds = desktop.consumeSeconds()
        #expect(companionSeconds == 0)
        let credits = try outbox.observe(accountId: owner, sources: observation.activitySources, epochId: nil)
        #expect(credits == 35)
        let repeated = reader.readObservation()
        #expect(repeated.newlyObservedTokens == 0)
        #expect(try outbox.observe(accountId: owner, sources: repeated.activitySources, epochId: nil) == 0)
        let restarted = try ActivityOutbox(fileURL: outboxURL)
        #expect(restarted.pendingBatches(accountId: owner) == outbox.pendingBatches(accountId: owner))
        #expect(try restarted.observe(accountId: owner, sources: repeated.activitySources, epochId: nil) == 0)
    }
}
