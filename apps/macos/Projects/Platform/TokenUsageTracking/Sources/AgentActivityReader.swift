import Foundation

public struct AgentActivityObservation: Sendable {
    public let isActive: Bool
    /// Eligible tokens observed since this reader was created.
    public let confirmedTokens: Int
}

/// Reads recent turn events independently of the potentially large usage scan.
final class AgentActivityReader {
    private static let silenceLimit: TimeInterval = 60
    /// Tool calls can go quiet until their result is written.
    private static let toolCallLimit: TimeInterval = 11 * 60
    private static let finalUsageGrace: TimeInterval = 5
    private static let maximumRead = 512 * 1024
    /// Walking every transcript folder is the poll's main cost; between walks only already-recent transcripts are checked.
    static let folderRescanInterval: TimeInterval = 3
    private static let resumedTurn = "resumed"
    private static let foregroundTurn = "foreground"
    /// Calls that wait for the user's answer (a question or plan approval), not for work.
    private static let claudeUserWaitTools: Set<String> = ["AskUserQuestion", "ExitPlanMode"]
    private static let codexUserWaitTool = "request_user_input"
    enum Provider { case codex, claude }

    private let provider: Provider
    private let roots: [URL]
    /// Claude Code's per-process status files (`~/.claude/sessions/<pid>.json`).
    private let sessionStatusRoot: URL?
    private let claudeWorkRoot: URL?
    private let collectionStartedAt: Date
    private let lock = NSLock()
    private var confirmedTokens = 0
    private var claudeUsage: [URL: [String: Int]] = [:]
    private var cumulativeUsage: [URL: Int] = [:]
    private var files: [URL: Session] = [:]
    private var sessionStatuses: [URL: SessionStatus] = [:]
    private var lastFolderRescan = Date.distantPast
    private var nextFolderRescan = Date.distantPast
    private let preciseTimestamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private let timestamp = ISO8601DateFormatter()

    private struct StatusVersion: Equatable {
        let size: Int?
        let modifiedAt: Date?
    }

    private struct SessionStatus {
        let version: StatusVersion
        let waiting: (id: String, pid: Int)?
    }

    private struct Session {
        let fileNumber: UInt64
        let size: Int
        let modifiedAt: Date
        var offset: Int
        var discardingLine = false
        var hasUnreadBytes = false
        var turns: [String: Date] = [:]
        var completed: [String: Date] = [:]
        /// A prompt row was read after launch, so this transcript's turns are fully known.
        var sawPrompt = false
        /// Claude tool calls of a live turn still waiting for their result, by tool_use id.
        var pendingTools: [String: Date] = [:]
        var computerUseCalls: [String: (turn: String, date: Date)] = [:]
        /// Calls of a live turn waiting for the user's answer: the turn is kept but is not working.
        var awaitingUser: [String: Date] = [:]

        private func recentComputerUse(at now: Date) -> Bool {
            awaitingUser.isEmpty && computerUseCalls.values.contains {
                $0.date > now.addingTimeInterval(-AgentActivityReader.toolCallLimit)
            }
        }

        func isActive(at now: Date) -> Bool {
            guard !turns.isEmpty else { return false }
            return (awaitingUser.isEmpty && turns.values.contains { $0 > now.addingTimeInterval(-AgentActivityReader.silenceLimit) })
                || pendingTools.values.contains { $0 > now.addingTimeInterval(-AgentActivityReader.toolCallLimit) }
                || recentComputerUse(at: now)
        }
    }

    init(provider: Provider, roots: [URL], collectionStartedAt: Date, sessionStatusRoot: URL? = nil,
         claudeWorkRoot: URL? = nil) {
        self.provider = provider
        self.roots = roots
        self.sessionStatusRoot = sessionStatusRoot
        self.claudeWorkRoot = claudeWorkRoot
        self.collectionStartedAt = collectionStartedAt
    }

    func read(now: Date = Date()) -> AgentActivityObservation {
        lock.withLock {
            let cutoff = max(collectionStartedAt, now.addingTimeInterval(-Self.toolCallLimit))
            let candidates: [URL]
            if now >= nextFolderRescan || now < lastFolderRescan {
                candidates = recentTranscripts(since: cutoff)
                lastFolderRescan = now
                nextFolderRescan = now.addingTimeInterval(Self.folderRescanInterval)
            } else {
                candidates = files.keys.filter {
                    Self.fileValues($0)?.contentModificationDate.map { $0 >= cutoff } == true
                }
            }
            var recent: [URL: Session] = [:]
            for url in candidates { recent[url] = readSession(url, now: now) }
            files = recent
            let waiting = sessionsWaitingForUser()
            let isActive = recent.contains {
                !waiting.contains($0.key.deletingPathExtension().lastPathComponent) && $0.value.isActive(at: now)
            }
            return AgentActivityObservation(isActive: isActive, confirmedTokens: confirmedTokens)
        }
    }

    private func recentTranscripts(since cutoff: Date) -> [URL] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey]
        var urls: [URL] = []
        for root in roots + workTranscriptRoots() {
            guard let entries = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in entries where url.pathExtension == "jsonl" {
                guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true,
                      let modifiedAt = values.contentModificationDate, modifiedAt >= cutoff else { continue }
                urls.append(url)
            }
        }
        return urls
    }

    private func workTranscriptRoots() -> [URL] {
        guard let claudeWorkRoot else { return [] }
        func directories(in folder: URL) -> [URL] {
            let key = URLResourceKey.isDirectoryKey
            let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [key],
                                                                        options: [.skipsHiddenFiles])
            return (entries ?? []).filter { (try? $0.resourceValues(forKeys: [key]).isDirectory) == true }
        }
        // Work stores one hidden Claude project directory per local session under account/workspace.
        return directories(in: claudeWorkRoot).flatMap(directories(in:)).flatMap(directories(in:))
            .filter { $0.lastPathComponent.hasPrefix("local_") }
            .map { $0.appending(path: ".claude/projects") }
    }

    /// Session ids whose Claude Code process reports that it is blocked on the user (a permission
    /// prompt, a question or another dialog). The transcript shows such a wait only as a running tool call.
    private func sessionsWaitingForUser() -> Set<String> {
        guard let sessionStatusRoot,
              let files = try? FileManager.default.contentsOfDirectory(at: sessionStatusRoot,
                  includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) else { return [] }
        var waiting: Set<String> = []
        var statuses: [URL: SessionStatus] = [:]
        for file in files where file.pathExtension == "json" {
            guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else { continue }
            let version = StatusVersion(size: values.fileSize, modifiedAt: values.contentModificationDate)
            // Status files change only when a session changes state; re-parsing them every poll was a large part of its cost.
            let status = sessionStatuses[file].flatMap { $0.version == version ? $0 : nil }
                ?? SessionStatus(version: version, waiting: Self.waitingSession(in: file))
            statuses[file] = status
            // A crashed process leaves its file behind; a resumed session must not stay muted by it.
            guard let session = status.waiting, kill(pid_t(session.pid), 0) == 0 || errno == EPERM else { continue }
            waiting.insert(session.id)
        }
        sessionStatuses = statuses
        return waiting
    }

    private static func waitingSession(in file: URL) -> (id: String, pid: Int)? {
        guard let data = try? Data(contentsOf: file),
              let status = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              status["status"] as? String == "waiting", let id = status["sessionId"] as? String,
              let pid = status["pid"] as? Int else { return nil }
        return (id, pid)
    }

    /// Fresh values without extended attributes, which `attributesOfItem` reads and made each poll costly.
    private static func fileValues(_ url: URL) -> URLResourceValues? {
        var url = url
        url.removeAllCachedResourceValues()
        return try? url.resourceValues(forKeys: [.fileIdentifierKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey])
    }

    private func readSession(_ url: URL, now: Date) -> Session? {
        guard let values = Self.fileValues(url), let number = values.fileIdentifier, let size = values.fileSize,
              let modifiedAt = values.contentModificationDate else { return nil }
        let cached = files[url]
        if let cached, cached.fileNumber == number, cached.size == size, cached.modifiedAt == modifiedAt,
           !cached.hasUnreadBytes {
            return cached
        }
        let previous = cached.flatMap { $0.fileNumber == number && size >= $0.size
            && (size > $0.size || modifiedAt == $0.modifiedAt) ? $0 : nil }
        let createdAt = values.creationDate
        let recentFile = provider == .claude && createdAt.map { $0 >= collectionStartedAt } == true
        let initialTail = provider == .claude ? 4 * Self.maximumRead : Self.maximumRead
        let offset = previous?.offset ?? (recentFile ? 0 : max(0, size - initialTail))
        var session = Session(fileNumber: number, size: size, modifiedAt: modifiedAt, offset: offset)
        guard size > offset, let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let count = min(size - offset, Self.maximumRead)
        session.hasUnreadBytes = offset + count < size
        guard (try? handle.seek(toOffset: UInt64(offset))) != nil,
              let data = try? handle.read(upToCount: count), data.count == count else { return nil }

        var start = data.startIndex
        session.turns = previous?.turns ?? [:]
        session.completed = previous?.completed ?? [:]
        session.sawPrompt = previous?.sawPrompt ?? false
        session.pendingTools = previous?.pendingTools ?? [:]
        session.computerUseCalls = previous?.computerUseCalls ?? [:]
        session.awaitingUser = previous?.awaitingUser ?? [:]
        if previous?.discardingLine == true || (previous == nil && offset > 0) {
            guard let newline = data.firstIndex(of: 10) else {
                session.offset += data.count
                session.discardingLine = true
                return session
            }
            start = data.index(after: newline)
        }
        while let newline = data[start...].firstIndex(of: 10) {
            let line = data[start..<newline]
            autoreleasepool {
                switch provider {
                case .codex:
                    if line.range(of: Data("\"event_msg\"".utf8)) != nil {
                        recordCodex(line, at: url, now: now, session: &session)
                    } else if line.range(of: Data("\"function_call".utf8)) != nil {
                        recordCodexFunctionCall(line, now: now, session: &session)
                    }
                case .claude:
                    if Self.claudeRowMarkers.contains(where: { line.range(of: $0) != nil }) {
                        recordClaude(line, at: url, now: now, session: &session)
                    }
                }
            }
            start = data.index(after: newline)
        }
        session.completed = session.completed.filter { now.timeIntervalSince($0.value) <= Self.finalUsageGrace }
        session.pendingTools = session.pendingTools.filter { now.timeIntervalSince($0.value) < Self.toolCallLimit }
        session.awaitingUser = session.awaitingUser.filter { now.timeIntervalSince($0.value) < Self.toolCallLimit }
        session.computerUseCalls = session.computerUseCalls.filter { now.timeIntervalSince($0.value.date) < Self.toolCallLimit }
        // Keep a quiet turn available for attribution without treating it as active.
        session.turns = session.turns.filter {
            now.timeIntervalSince($0.value) < (provider == .codex ? Self.toolCallLimit : Self.silenceLimit)
                || !session.pendingTools.isEmpty || !session.awaitingUser.isEmpty
                || (provider == .claude && $0.key == Self.foregroundTurn)
        }
        if start == data.startIndex, count == Self.maximumRead {
            // Skip an oversized JSONL row in chunks without losing the preceding turn.
            session.offset += count
            session.discardingLine = true
        } else {
            session.offset += start
        }
        return session
    }

    private func recordCodex(_ line: Data, at url: URL, now: Date, session: inout Session) {
        guard let row = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              row["type"] as? String == "event_msg",
              let payload = row["payload"] as? [String: Any], let kind = payload["type"] as? String else { return }
        let id = (payload["turn_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let date = (row["timestamp"] as? String).flatMap {
            preciseTimestamp.date(from: $0) ?? timestamp.date(from: $0)
        }
        let completed = kind == "task_complete" || kind == "turn_complete"
        if completed || kind == "turn_aborted" {
            session.awaitingUser.removeAll()
            session.computerUseCalls = session.computerUseCalls.filter { $0.value.turn != id }
            if let id, let last = session.turns.removeValue(forKey: id), completed,
               let date, date >= last, date.timeIntervalSince(last) < Self.toolCallLimit {
                session.completed[id] = date
            }
            return
        }

        if kind == "token_count", let info = payload["info"] as? [String: Any],
           let total = effectiveTokens(info["total_token_usage"]) {
            let previous = cumulativeUsage[url]
            cumulativeUsage[url] = max(previous ?? 0, total)
            if let date, date >= collectionStartedAt, date.timeIntervalSince(now) <= 2,
               isEligibleUsage(at: date, turnID: id, session: session) {
                // If the previous cumulative count is outside the bounded tail, only the
                // reported last increment can belong to this turn.
                let delta = previous.map { max(0, total - $0) } ?? 0
                let last = effectiveTokens(info["last_token_usage"])
                let earned = previous == nil ? min(last ?? 0, total) : min(delta, last ?? delta)
                confirmedTokens += min(earned, Int.max - confirmedTokens)
            }
        }

        guard let date, date >= collectionStartedAt, date.timeIntervalSince(now) <= 2 else { return }
        if (kind == "task_started" || kind == "turn_started"), let id {
            // A rollout represents one thread. Parallel threads have separate rollouts.
            if session.turns[id] == nil {
                session.computerUseCalls.removeAll()
                session.awaitingUser.removeAll()
            }
            session.turns = [id: date]
        } else if let turnID = id ?? (session.turns.count == 1 ? session.turns.keys.first : nil),
                  let last = session.turns[turnID], date >= last, date.timeIntervalSince(last) < Self.toolCallLimit {
            session.turns[turnID] = date
        }
    }

    private func recordCodexFunctionCall(_ line: Data, now: Date, session: inout Session) {
        guard let row = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              row["type"] as? String == "response_item",
              let payload = row["payload"] as? [String: Any], let kind = payload["type"] as? String,
              let id = payload["call_id"] as? String,
              let date = (row["timestamp"] as? String).flatMap({ preciseTimestamp.date(from: $0) ?? timestamp.date(from: $0) }),
              date >= collectionStartedAt, date.timeIntervalSince(now) <= 2 else { return }
        if kind == "function_call" {
            let name = payload["name"] as? String
            if name == Self.codexUserWaitTool, !session.turns.isEmpty {
                session.awaitingUser[id] = date
            } else if name == "js", payload["namespace"] as? String == "mcp__cua_repl",
                      session.turns.count == 1, let (turn, last) = session.turns.first,
                      date >= last, date.timeIntervalSince(last) < Self.toolCallLimit {
                session.computerUseCalls[id] = (turn, date)
                session.turns[turn] = date
            }
        } else if kind == "function_call_output" {
            if let call = session.computerUseCalls.removeValue(forKey: id),
               date.timeIntervalSince(call.date) < Self.toolCallLimit,
               let last = session.turns[call.turn], date >= last {
                session.turns[call.turn] = date
            }
            if session.awaitingUser.removeValue(forKey: id) != nil {
                for (key, last) in session.turns where date >= last { session.turns[key] = date }
            }
        }
    }

    private func isEligibleUsage(at date: Date, turnID: String?, session: Session) -> Bool {
        let usageWindow = provider == .codex ? Self.toolCallLimit : Self.silenceLimit
        if let turnID {
            if let started = session.turns[turnID], date >= started, date.timeIntervalSince(started) < usageWindow { return true }
            if let completed = session.completed[turnID], date >= completed {
                return date.timeIntervalSince(completed) <= Self.finalUsageGrace
            }
            return false
        }
        let active = session.turns.values.filter { date >= $0 && date.timeIntervalSince($0) < usageWindow }
        if !active.isEmpty { return active.count == 1 }
        return session.completed.values.filter { date >= $0 && date.timeIntervalSince($0) <= Self.finalUsageGrace }.count == 1
    }

    private static let claudeRowMarkers = ["user", "assistant", "system", "api-request"].map {
        Data(("\"" + $0 + "\"").utf8)
    }

    private func recordClaude(_ line: Data, at url: URL, now: Date, session: inout Session) {
        guard let row = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let kind = row["type"] as? String,
              let text = row["timestamp"] as? String,
              let date = preciseTimestamp.date(from: text) ?? timestamp.date(from: text),
              date >= collectionStartedAt, date.timeIntervalSince(now) <= 2 else { return }

        // A Claude transcript has one foreground turn. Tool results are also
        // written as user rows, so require explicit prompt-origin metadata.
        let turn = Self.foregroundTurn
        // A background subagent (its own sidechain transcript) and the turn its report starts are
        // delegated work: they dance and earn like the prompt that delegated them.
        let delegated = row["isSidechain"] as? Bool == true
            || (row["origin"] as? [String: Any])?["handback"] as? Bool == true
        if kind == "user", row["isMeta"] as? Bool != true || delegated,
           row["toolUseResult"] == nil, row["sourceToolAssistantUUID"] == nil,
           let promptID = row["promptId"] as? String, !promptID.isEmpty {
            session.sawPrompt = true
            session.pendingTools.removeAll()
            session.awaitingUser.removeAll()
            session.turns.removeValue(forKey: Self.resumedTurn)
            let origin = row["turnOrigin"] as? String
            let source = row["promptSource"] as? String
            if delegated || (source != "system" && (origin == "human" || origin == "sdk" || source == "typed" || source == "sdk")) {
                session.turns[turn] = date
                session.completed.removeValue(forKey: turn)
            }
            return
        }

        if kind == "user" {
            // A returned tool call is the turn's next sign of life after a silent run.
            let returned = Self.contentIDs(row, type: "tool_result", key: "tool_use_id")
                .filter { (session.pendingTools.removeValue(forKey: $0) != nil) || (session.awaitingUser.removeValue(forKey: $0) != nil) }
            if !returned.isEmpty {
                for (key, last) in session.turns where date >= last { session.turns[key] = date }
            }
            return
        }

        if kind == "system", let subtype = row["subtype"] as? String,
           subtype == "turn_duration" || (subtype == "stop_hook_summary" && row["preventedContinuation"] as? Bool != true) {
            completeClaudeTurn(at: date, session: &session)
            return
        }

        guard kind == "assistant" || kind == "api-request" else { return }
        if kind == "assistant", row["isApiErrorMessage"] as? Bool == true {
            session.turns.removeValue(forKey: turn)
            session.pendingTools.removeAll()
            session.awaitingUser.removeAll()
            return
        }

        if let message = row["message"] as? [String: Any], let id = message["id"] as? String,
           !id.isEmpty, let usage = message["usage"] as? [String: Any] {
            let input = max(0, usage["input_tokens"] as? Int ?? 0)
            let output = max(0, usage["output_tokens"] as? Int ?? 0)
            let total = input + min(output, Int.max - input)
            let previous = claudeUsage[url]?[id] ?? 0
            claudeUsage[url, default: [:]][id] = max(previous, total)
            if isEligibleUsage(at: date, turnID: turn, session: session) {
                let earned = max(0, total - previous)
                confirmedTokens += min(earned, Int.max - confirmedTokens)
            }
            if let reason = message["stop_reason"] as? String,
               ["end_turn", "stop_sequence", "max_tokens", "refusal"].contains(reason) {
                completeClaudeTurn(at: date, session: &session)
                return
            }
        }

        if let last = session.turns[turn], date >= last {
            session.turns[turn] = date
        } else if kind == "assistant", !session.sawPrompt, session.turns[turn] == nil {
            // Launched mid-turn: the prompt predates this reader, so the turn only animates and never
            // earns (isEligibleUsage looks at the foreground key alone).
            session.turns[Self.resumedTurn] = date
        }
        // Only a call made by a live turn may hold it open while the tool runs.
        if kind == "assistant", session.turns.values.contains(date) {
            for block in Self.contentBlocks(row) where block["type"] as? String == "tool_use" {
                guard let id = block["id"] as? String else { continue }
                if Self.claudeUserWaitTools.contains(block["name"] as? String ?? "") {
                    session.awaitingUser[id] = date
                } else {
                    session.pendingTools[id] = date
                }
            }
        }
    }

    private static func contentIDs(_ row: [String: Any], type: String, key: String) -> [String] {
        contentBlocks(row).compactMap { $0["type"] as? String == type ? $0[key] as? String : nil }
    }

    private static func contentBlocks(_ row: [String: Any]) -> [[String: Any]] {
        (row["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
    }

    private func completeClaudeTurn(at date: Date, session: inout Session) {
        let turn = Self.foregroundTurn
        session.pendingTools.removeAll()
        session.awaitingUser.removeAll()
        session.turns.removeValue(forKey: Self.resumedTurn)
        if let last = session.turns[turn], date >= last {
            session.turns.removeValue(forKey: turn)
            if date.timeIntervalSince(last) < Self.silenceLimit { session.completed[turn] = date }
        }
    }

    private func effectiveTokens(_ value: Any?) -> Int? {
        guard let usage = value as? [String: Any],
              let input = usage["input_tokens"] as? Int, input >= 0,
              let output = usage["output_tokens"] as? Int, output >= 0 else { return nil }
        let cached = max(0, usage["cached_input_tokens"] as? Int ?? 0)
        let uncached = max(0, input - cached)
        return uncached + min(output, Int.max - uncached)
    }
}
